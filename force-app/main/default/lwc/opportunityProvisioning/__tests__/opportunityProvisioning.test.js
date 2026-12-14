import { createElement } from "lwc";
import OpportunityProvisioning from "c/opportunityProvisioning";
import getStatus from "@salesforce/apex/ProvisioningController.getStatus";
import retryProvisioning from "@salesforce/apex/ProvisioningController.retryProvisioning";

jest.mock(
  "@salesforce/apex/ProvisioningController.getStatus",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/ProvisioningController.retryProvisioning",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

describe("c-opportunity-provisioning", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("renders the current status and attempt details", async () => {
    getStatus.mockResolvedValue({
      status: "Retryable Failure",
      correlationKey: "key-123",
      attemptCount: 2,
      lastAttempt: null,
      latestErrorCode: "TEMPORARY",
      latestError: "Service unavailable",
      canRetry: false
    });

    const element = createElement("c-opportunity-provisioning", {
      is: OpportunityProvisioning
    });
    element.recordId = "006000000000001AAA";
    document.body.appendChild(element);
    await Promise.resolve();
    await Promise.resolve();

    expect(element.shadowRoot.textContent).toContain("Retryable Failure");
    expect(element.shadowRoot.textContent).toContain("********");
    expect(element.shadowRoot.textContent).not.toContain("key-123");
    const correlationKeyToggle = element.shadowRoot.querySelector(
      "lightning-button-icon"
    );
    expect(correlationKeyToggle).not.toBeNull();
    correlationKeyToggle.click();
    await Promise.resolve();
    expect(element.shadowRoot.textContent).toContain("key-123");
    correlationKeyToggle.click();
    await Promise.resolve();
    expect(element.shadowRoot.textContent).not.toContain("key-123");
    expect(element.shadowRoot.textContent).toContain("Service unavailable");
    expect(element.shadowRoot.querySelector("lightning-button")).toBeNull();
  });

  it("shows retry when allowed and refreshes the status after the request", async () => {
    getStatus
      .mockResolvedValueOnce({
        status: "Retryable Failure",
        correlationKey: "key-456",
        attemptCount: 1,
        lastAttempt: null,
        canRetry: true
      })
      .mockResolvedValueOnce({
        status: "Queued",
        correlationKey: "key-456",
        attemptCount: 1,
        lastAttempt: null,
        canRetry: false
      });
    retryProvisioning.mockResolvedValue();

    const element = createElement("c-opportunity-provisioning", {
      is: OpportunityProvisioning
    });
    element.recordId = "006000000000002AAA";
    document.body.appendChild(element);
    await Promise.resolve();
    await Promise.resolve();

    const retryButton = element.shadowRoot.querySelector("lightning-button");
    expect(retryButton).not.toBeNull();
    retryButton.click();
    await Promise.resolve();
    await Promise.resolve();
    await Promise.resolve();

    expect(retryProvisioning).toHaveBeenCalledWith({
      opportunityId: "006000000000002AAA"
    });
    expect(getStatus).toHaveBeenCalledTimes(2);
    expect(element.shadowRoot.textContent).toContain("Queued");
  });
});
