# Resilient Customer Provisioning

## Assumptions

- Each Account has a stable `Provisioning_Customer_Key__c`; each Opportunity has a stable `Provisioning_Business_Key__c` and positive `Commercial_Version__c`. These are business identifiers, never Salesforce record IDs.
- A commercial version is submitted once. To amend a won deal, reopen it, update its products, increment the version, and close it again. Customer and business keys cannot change after a request exists; product edits are blocked while the Opportunity is Closed Won.
- An eligible deal is Closed Won and has both keys, a positive version, and at least one product. Each product needs a product code and positive quantity. Correct missing data by reopening, correcting it, and closing the Opportunity again.
- The service accepts product codes and quantities, not prices. A live external service is not supplied with the assessment; the gateway boundary is tested with mocks.
- Bulk updates may close 200 Opportunities in one transaction; each may contain up to 500 line items.

## Architecture and behavior

Opportunity and line-item triggers use the shared trigger framework. They create one durable `Provisioning_Request__c` per eligible business key and version, then publish `Provisioning_Request_Dispatch__e` after commit. They never make HTTP callouts.

The dispatch subscriber starts `ProvisioningBatch` directly with scope one; there is no Queueable callout hop. The batch validates the payload, calls the provisioning service through a Named Credential, and records the attempt and outcome. Synchronous success/failure is applied immediately; HTTP 202 leaves the request Processing for a correlated `Provisioning_Response__e` callback. The scheduled reconciler replays stale queued work, dispatches due retries, and recovers timed-out Processing work. Retries reuse a SHA-256 idempotency key and are bounded by `Provisioning_Settings__mdt` (default: three attempts).

The Opportunity LWC shows status, attempt count, last attempt, and latest error. It masks the correlation key by default, with an eye control to reveal it. Retry is offered only for retryable requests with remaining budget and is checked again by the Apex controller. See the [architecture diagrams](./docs/architecture.md) and [implementation/test-case detail](./docs/implemented-solution-and-business-test-cases.md).

## Components and API

| Layer                           | Components                                                                                                                                                                                                                                                                         | Responsibility                                                                                                                  |
| ------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Business data                   | `Provisioning_Request__c`, `Provisioning_Attempt__c`                                                                                                                                                                                                                               | Durable request state, idempotency/payload hashes, retry schedule, errors, and per-attempt history.                             |
| Salesforce triggers             | `AccountTrigger`, `OpportunityTrigger`, `OpportunityLineItemTrigger`, `ProvisioningRequestSubscriber`, `ProvisioningResponseSubscriber` and their trigger handlers                                                                                                                 | One trigger per object/event; delegate to handlers and services.                                                                |
| Trigger framework and guards    | `TriggerHandler`, `ProvisioningTriggerControl`, `Provisioning_Trigger_Control__mdt`, `ProvisioningAccountKeyGuard`, `ProvisioningOpportunityGuard`, `ProvisioningLineItemGuard`                                                                                                    | Context dispatch, bypass/loop controls, per-trigger enablement, and protection of provisioning identity/product data.           |
| Provisioning and async services | `ProvisioningOpportunityService`, `ProvisioningEventPublisher`, `ProvisioningRequestEventHandler`, `ProvisioningBatch`, `ProvisioningPayloadBuilder`, `ProvisioningResponseEventHandler`, `ProvisioningResponseService`, `ProvisioningRetryScheduler`, `ProvisioningBackfillBatch` | Eligibility/outbox creation, payload validation, event/batch dispatch, response application, retry/replay, and migration.       |
| Integration models              | `ProvisioningGateway`, `HttpProvisioningGateway`, `ProvisioningGatewayResult`, `ProvisioningPayload`, `ProvisioningResponseEnvelope`, `ProvisioningKey`                                                                                                                            | Outbound HTTP implementation, payload/result models, callback mapping, and stable idempotency key. Tests use `HttpCalloutMock`. |
| User interface                  | `opportunityProvisioning` LWC, `ProvisioningController`                                                                                                                                                                                                                            | Opportunity status display and permission-controlled manual retry.                                                              |
| Messaging/configuration         | `Provisioning_Request_Dispatch__e`, `Provisioning_Response__e`, `Provisioning_Settings__mdt`                                                                                                                                                                                       | After-commit dispatch, external response callback, and retry/replay/timeout settings.                                           |

### Outbound HTTP contract

The Apex code references the Named Credential API name `Provisioning_Service` and calls `callout:Provisioning_Service/v1/tenants`; the credential's base URL should be the service host/base path, without `/v1/tenants`. The method is `POST`, the timeout is 120 seconds, and the request includes `Content-Type: application/json`, `Idempotency-Key`, and `X-Provisioning-Attempt` headers.

**Credential/package note:** this repository currently contains the Apex reference, but no `NamedCredential` or `ExternalCredential` metadata definition. For a distributable package, include the non-secret credential definitions and configure the subscriber org's endpoint and authentication after installation. In Setup, open the `Provisioning_Service` Named Credential and its linked External Credential/principal. Store the Authorization token/API key once in that principal's protected authentication parameter, then configure the credential to emit it using the external service's required scheme (for example, Bearer versus a vendor-specific API-key header). The Named Credential then supplies authentication for each callout; Apex does not set an `Authorization` header. Never put a literal secret in Apex, Custom Metadata, package source, exported metadata, or this README. The live service's auth scheme is not defined by this assessment, so confirm it with the API owner before configuring the credential.

The JSON body contains `customerKey`, `businessKey`, `idempotencyKey`, `commercialVersion`, and `products` (each product has `productCode` and `quantity`). It intentionally excludes prices.

Example request:

```json
{
  "customerKey": "customer-101",
  "businessKey": "deal-2026-001",
  "idempotencyKey": "64-character-sha256-value",
  "commercialVersion": 1,
  "products": [{ "productCode": "PLAN-BASE", "quantity": 1 }]
}
```

| API response                              | Salesforce handling                                                                                                                                                                                                                                         |
| ----------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `202 Accepted`                            | Saves `Location` as the external correlation ID and waits for the response Platform Event. `X-Response-Id` is also captured when supplied.                                                                                                                  |
| Other 2xx                                 | Requires JSON `outcome`: `success` marks the request successful; `temporary_failure` schedules a retry if budget remains; `permanent_rejection` ends processing as a permanent failure. Optional `responseId`, `errorCode`, and `errorDetail` are recorded. |
| `408`, `429`, or `5xx`                    | Retryable HTTP failure, subject to the configured attempt limit. The request body is not used to classify these responses.                                                                                                                                  |
| Other non-2xx                             | Permanent HTTP failure.                                                                                                                                                                                                                                     |
| Malformed/missing/unsupported 2xx outcome | Permanent `INVALID_RESPONSE`/`INVALID_OUTCOME` failure.                                                                                                                                                                                                     |

For an asynchronous result, the external integration publishes `Provisioning_Response__e` with `External_Idempotency_Key__c`, `Attempt_Number__c`, `External_Response_Id__c`, `Outcome__c`, and optional `Error_Code__c`/`Error_Detail__c`. Allowed outcomes are `Succeeded`, `Retryable_Failure`, and `Permanent_Failure`. The project has no inbound Apex REST endpoint; the callback surface is this Platform Event.

## Configuration and setup

Prerequisites: Salesforce CLI, Node.js/npm, and an authorized Developer Edition org or Trailhead Playground. Authorize the org with `sf org login web --alias <alias>` and install test dependencies with `npm ci`.

1. Deploy the SFDX project in the order described in the [operations runbook](./docs/runbook.md).
2. Configure `Provisioning_Service` and its linked External Credential in the subscriber org. Set the environment endpoint and enter the service secret once in the protected External Credential principal/auth configuration; grant Principal Access to the runtime user. Use the service's agreed Authorization/API-key scheme. Do not commit credentials.
3. Provision a dedicated active Salesforce runtime user for `ProvisioningRequestSubscriber`; set it as the `PlatformEventSubscriberConfig` user and grant External Credential Principal Access. Provision a separate API-enabled callback-publisher user and assign `Provisioning_Integration` (currently grants API Enabled and create/read on `Provisioning_Response__e`). Configure that user's API OAuth/connected-app access according to org policy. Keep these identities separate where practical; the publisher permission set does not itself grant Named/External Credential access.
4. Assign `Provisioning_Customer_Success` to the human users who need Opportunity status/retry, and ensure their record access to the relevant Opportunities. Ensure read access to every field selected by `ProvisioningController.getStatus`, including `Provisioning_Request__c.Status__c` and `External_Idempotency_Key__c`. **The committed permission set does not currently grant those two field permissions; add them or grant them through another permission set/profile.** Add provisioning key/version fields to layouts, the request related list to the Opportunity, and `opportunityProvisioning` to the Opportunity record page.
5. Configure `Provisioning_Settings__mdt` record `Default`. The committed values are: maximum attempts `3`, retry delay `60` seconds, dispatch replay interval `1` minute, and Processing timeout `15` minutes. `Provisioning_Trigger_Control__mdt` records enable handlers by default; missing records also default to enabled. Set a record's `Enabled__c` to `false` to pause that handler.
6. Populate the Account customer key, Opportunity business key/version, and valid products before closing a deal as Won. For existing eligible won deals, backfill with `Database.executeBatch(new ProvisioningBackfillBatch(), 200);`.
7. Schedule reconciliation using `scripts/apex/schedule-provisioning-reconciliation.apex` (runs every minute). Run Apex tests with `sf apex run test --target-org <alias> --test-level RunLocalTests --code-coverage --result-format human --wait 30` and LWC tests with `npm run test:unit`.

## Trade-offs and known limitations

- Scope one isolates each callout and keeps a 500-line payload out of other request transactions, at the cost of more batch work for large volumes.
- Event delivery and callouts are at-least-once, not exactly-once. A transaction can fail after the service accepts a call but before Salesforce commits the attempt; the service must deduplicate with the stable idempotency key.
- The assessment org has no live provisioning service. End-to-end behavior depends on an environment-specific Named Credential and a service that follows the request/callback contract. The source does not contain credentials.
- Error details are capped and must contain safe, non-sensitive text. Production alert delivery must be configured by the org owner; monitor Platform Event delivery, Apex jobs, callout latency, and the downstream idempotency ledger. The [runbook](./docs/runbook.md) covers deployment order, migration, rollback, and monitoring.
