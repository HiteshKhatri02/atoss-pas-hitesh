# AI usage notes

## Tool and role

Copilot SDK in VS Code was used as an assistive development and documentation tool throughout this Salesforce provisioning project. It supported analysis, implementation, troubleshooting, test work, and preparation of project evidence. It did not replace developer decisions or sign-off.

## Areas where AI assisted

- **Codebase and architecture:** Reviewed the existing Apex, LWC, triggers, platform events, Custom Metadata, permission sets, and Named Credential usage to explain and document the provisioning flow and its transaction/failure boundaries.
- **Implementation and troubleshooting:** Assisted with Apex and LWC changes, including request creation and idempotency, asynchronous dispatch and callbacks, retry/failure handling, status telemetry, manual retry behavior, and masking/revealing the correlation key. It also helped investigate Salesforce debug logs and why an external API call was or was not initiated.
- **Tests and results:** Assisted with Apex and LWC Jest test development and interpretation of test output. The recorded automated run passed 24 Apex tests (80% org-wide coverage) and 2 LWC Jest tests.
- **Documentation and submission materials:** Assisted in drafting and refining setup/configuration guidance, architecture documentation, runbook material, API response explanations, provisioning requirements, the positive/negative business test matrix, manual test status, and this disclosure.
- **Salesforce evidence:** Assisted with sandbox navigation and capture of screenshots for platform events and subscribers, Named Credential and Custom Metadata configuration, permission sets, and the LWC status display.

## Verification and limits

Automated Apex tests used mocks/fixtures for controlled service responses. The observed browser success-flow check used the confirmed sandbox/mock endpoint, not a production endpoint. Manual evidence is limited to the cases identified as observed in the test-status report; other cases are marked automated-only, partial, blocked, or gaps. In particular, a UI success state did not independently establish whether the service returned HTTP 200 or 201, and the initial Queued state was not observed for the fresh close-Won test.

Screenshots are point-in-time evidence, not recordings. Correlation keys remain masked, and no authentication secret is reproduced in the submitted evidence.

AI-generated suggestions and documentation can be incomplete or incorrect. The project author remains responsible for reviewing the code, configuration, test claims, security, and final suitability for deployment or submission.
