# Deployment and operations runbook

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
