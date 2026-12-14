# Provisioning architecture

The diagrams are standalone SVG images so Markdown previews and print/PDF exports show rendered flowcharts rather than Mermaid source. Each Salesforce transaction is labelled; the external service is outside Salesforce.

![Sales transaction, event subscriber, and callout batch transaction boundaries with success, accepted, retryable, and permanent outcomes](./diagrams/provisioning-transactions.svg)

![Asynchronous response callback transaction, correlation, deduplication, and outcome paths](./diagrams/response-callback.svg)

![Scheduled reconciliation for stale dispatches, due retries, and Processing timeouts](./diagrams/reconciliation.svg)

![Opportunity status and manual retry flow through the LWC and authorized Apex controller](./diagrams/user-retry.svg)

## State and idempotency

`Not Requested` is derived when the current commercial version has no eligible request. An eligible request moves from `Queued` to `Processing`, then to `Succeeded`, `Retryable Failure`, or `Permanent Failure`. HTTP 202 leaves it `Processing` until a correlated callback arrives. The SHA-256 idempotency key is derived from the normalized business key and commercial version, not Salesforce IDs. A payload hash detects changes after an attempt; request and attempt records preserve the business outcome and history.

Responses are correlated by key and attempt number. Duplicate response IDs are ignored. A stale failure updates its own attempt but cannot overwrite a newer request status; terminal request states cannot regress. Every submission uses the same idempotency key, so the downstream service must deduplicate repeated calls.

## Transaction boundaries and governor limits

- **T1:** Opportunity and Opportunity Product triggers perform bulk eligibility checks, an aggregate product count, request DML, and after-commit event publication. They make no HTTP call. Missing required data means no request is created. Custom Metadata controls whether each trigger handler runs without adding a SOQL query.
- **T2:** The dispatch subscriber removes duplicate request IDs and starts the batch; it does not enqueue a Queueable.
- **T3:** Each batch execute handles one request, builds its payload (up to 500 products), and makes the callout before request/attempt DML. This isolates callouts and payload work from other requests. The Processing state is not committed before the callout, so interruption can lead to a replay; downstream idempotency is therefore required.
- **T4:** A response event is handled in its own transaction. The response service bulk-correlates and locks requests/attempts, then applies idempotent state changes.
- **T5:** Reconciliation runs on a schedule, processes bounded sets of records, and republishes only stale queued work or retries that are due and still within the configured attempt budget.

## Failure and recovery paths

- If event publication is rejected, the durable request remains queued with no successful dispatch timestamp, so the next reconciliation pass retries it. If an accepted event is missed, reconciliation republishes the stale queued request after the configured replay interval.
- A transient HTTP response or callout exception becomes a retryable failure. The scheduler dispatches it when `Next_Attempt_At__c` is due, up to the configured maximum (default three total attempts).
- A permanent service rejection, invalid payload, or changed payload is recorded as a permanent failure and is not automatically retried.
- If a request remains Processing beyond the configured timeout, reconciliation closes its current attempt with `PROCESSING_TIMEOUT` and retries only if budget remains.
- Duplicate callbacks are ignored, stale failures cannot regress a newer attempt, and terminal states are immutable.

## Security and operations

Triggers, event subscribers, Batch Apex, and reconciliation run in system context for narrow internal processing. Configure `ProvisioningRequestSubscriber` with a `PlatformEventSubscriberConfig` for the provisioning integration user and grant that user External Credential Principal Access. The Opportunity LWC controller uses `with sharing` and user-mode reads; retry requires the `Retry_Provisioning` custom permission and is checked again server-side. Request and attempt access follows Opportunity sharing. Keep Named Credential secrets and sensitive payload data out of source control and logs.
