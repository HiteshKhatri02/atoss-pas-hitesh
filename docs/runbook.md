# Deployment and operations runbook

## Deployable components

The deployable Salesforce source is under `force-app/main/default` and is the source of truth for the provisioning feature. It contains:

- **Apex:** provisioning services, payload and idempotency-key builders, request/response subscribers, callout batch, reconciliation scheduler/backfill, trigger handlers, controller, and Apex tests (`classes/`).
- **Triggers and events:** Account, Opportunity, and Opportunity Product triggers plus the request-dispatch and response Platform Events (`triggers/`, `objects/*__e/`).
- **Data model and configuration:** Account/Opportunity provisioning fields; request and attempt objects; Custom Metadata types and default records; the retry custom permission (`objects/`, `customMetadata/`, `customPermissions/`).
- **Access and UI:** `Provisioning_Integration` and `Provisioning_Customer_Success` permission sets, the `opportunityProvisioning` Lightning Web Component, page/layout metadata, and tabs (`permissionsets/`, `lwc/`, `flexipages/`, `layouts/`, `tabs/`).
- **Subscriber run-as metadata:** `platformEventSubscriberConfigs/ProvisioningRequestSubscriberRunAs.platformEventSubscriberConfig-meta.xml`. Its `<user>` value is org-specific; replace it with the intended active runtime username for the target org before deploying. The current source points to Automated Process in the development org.

Deploy the complete source tree when the target org should receive all metadata in `force-app/main/default`:

```sh
sf project deploy start --source-dir force-app/main/default --target-org <org-alias>
```

`manifest/package.xml` is a selective manifest, not a complete inventory of deployable source. In particular, it does not currently include Layout, FlexiPage, PlatformEventSubscriberConfig, or Tab metadata. If deploying by manifest, add the required component types/members or deploy those source directories separately. The wildcard Apex entries should also be reviewed against the target org before use.

The destructive manifest removes legacy triggers and Queueables. Apply it only after the replacement source deploy succeeds:

```sh
sf project deploy start --manifest manifest/package.xml --post-destructive-changes manifest/destructiveChangesPost.xml --target-org <org-alias>
```

Review the deployment preview/result and confirm the target org before applying destructive changes. Keep credentials and environment-specific endpoints out of source metadata.

### Runtime data prerequisites

The product catalog and price books are Salesforce data, not deployable source metadata. For a product to appear in Opportunity **Add Products**, verify that the Product is active, it has an active `PricebookEntry` in the selected active price book, and the Opportunity uses that same price book. An active product and active entry are not sufficient if the price book itself is inactive. The NorthStar demo product currently has an active entry at 1,200, but the development org's Standard Price Book is inactive; activate it before expecting the product to appear in that picker's results.

## Deployment order

1. Deploy fields, request/attempt objects, and both Platform Events.
2. Deploy Custom Metadata defaults, trigger-control records, Custom Permission, and Permission Set.
3. Deploy Apex classes and the consolidated triggers, then apply `manifest/destructiveChangesPost.xml` to remove the superseded Account, Opportunity, and OpportunityLineItem triggers and the replaced provisioning Queueables.
4. Configure the `Provisioning_Service` Named Credential and linked External Credential with the environment-specific service base URL. Store the Authorization token/API key once in the External Credential principal's protected authentication parameter, then configure the credential to emit it using the scheme required by the service. The Named Credential supplies it to each callout; never place a literal secret in Apex, Custom Metadata, exported metadata, or package source. This repository currently has the Apex reference but no Named/External Credential metadata definitions; a distributable package must include non-secret definitions and have the installer enter the endpoint and secret after installation.
5. Provision the required users and assign permissions as described below. Add the provisioning identity fields and request related list to the Account/Opportunity layouts; add the Attempts related list to the request layout. Place the LWC on the Opportunity page and schedule reconciliation with `scripts/apex/schedule-provisioning-reconciliation.apex`.
6. Run a smoke test with a non-sensitive test Account, one product, one successful mock/endpoint response, and verify request and attempt records.

Each trigger-control record is enabled by default. To pause automation for one object, set its `Provisioning_Trigger_Control__mdt.Enabled__c` value to `false`; restore it to `true` after the maintenance window. A missing control record leaves the handler enabled.

For code that must temporarily skip one handler within the current transaction, use `TriggerHandler.bypass('<TriggerControlDeveloperName>')` and always pair it with `clearBypass` (or `clearAllBypasses`) after the operation. Use `setMaxLoopCount` only when a specific transaction path needs a recursion ceiling; clear it with `clearMaxLoopCount` when the work is complete.

Provision these least-privilege identities:

- **Runtime subscriber user:** a dedicated active Salesforce user selected in `PlatformEventSubscriberConfig` for `ProvisioningRequestSubscriber`. Grant External Credential Principal Access for the principal referenced by `Provisioning_Service`. `Provisioning_Integration` alone does not grant callout credential access.
- **Callback publisher user:** a separate API-enabled integration user, assigned `Provisioning_Integration` (API Enabled plus create/read on `Provisioning_Response__e`) and the org-approved OAuth/connected-app access used by the external publisher. It publishes the request idempotency key, attempt number, unique external response ID, outcome (`Succeeded`, `Retryable_Failure`, or `Permanent_Failure`), and safe error fields. A 202 response should include a correlation identifier, followed by that event. This permission set does not grant access to the outbound Named Credential principal.
- **Customer Success users:** assign `Provisioning_Customer_Success` and ensure record access to the relevant Opportunities. The committed permission set is missing read FLS for `Provisioning_Request__c.Status__c` and `External_Idempotency_Key__c`, both queried by the UI controller; grant those fields through an updated permission set or profile.

## Migration and rollback

Before enabling automation, export/backup won Opportunities, populate unique Account customer keys, Opportunity business keys, and commercial versions, then run `ProvisioningBackfillBatch` in batches of 200. It only creates requests for eligible won deals and is safe to rerun because the external idempotency key is unique. Review counts before and after the backfill.

To pause processing, unschedule the reconciler and remove/disable the external integration publisher. Preserve request and attempt data for audit. Roll back the LWC/permission assignment separately from Apex. Do not delete requests or change a key to force a retry; use the retry action or correct data and create an approved new commercial version.

## Monitoring and support

- Review queued requests older than the configured dispatch replay interval, Processing requests older than the configured timeout, retryable failures, permanent failures, and retry exhaustion.
- Use request and attempt reports for correlation key, status, timestamps, attempt numbers, response IDs, and structured error codes. Avoid copying payloads or customer-sensitive data into logs.
- Investigate repeated `DATA_QUALITY`, `PROCESSING_TIMEOUT`, and HTTP failures with the service owner. Confirm the remote idempotency ledger before manually changing state.
- Reconciliation runs every minute. It republishes requests after the configured dispatch replay interval, dispatches due retries, and recovers Processing requests after the configured timeout. Platform Event delivery errors and Apex job failures should be reviewed in Setup alongside request status.
- Monitor Apex async limits, Platform Event delivery, callout latency, and the downstream service’s idempotency behavior after deployment.

## Verification and evidence

Run all Apex tests with code coverage and save the CLI result for the assessment submission. Run `npm run test:unit` for the LWC suite. Capture screenshots of the Platform Events, Custom Metadata, Named Credential (redact secrets), permission setup, and Opportunity component in the authorized org. Record the success, duplicate/replay, and transient failure/retry flow; do not use real customer data.
