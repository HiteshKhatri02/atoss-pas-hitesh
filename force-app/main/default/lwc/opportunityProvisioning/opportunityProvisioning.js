import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getStatus from "@salesforce/apex/ProvisioningController.getStatus";
import retryProvisioning from "@salesforce/apex/ProvisioningController.retryProvisioning";

export default class OpportunityProvisioning extends LightningElement {
  @api recordId;

  status;
  isLoading = true;
  isRetrying = false;
  isCorrelationKeyVisible = false;
  errorMessage;

  connectedCallback() {
    this.loadStatus();
  }

  get isNotRequested() {
    return this.status?.status === "Not Requested";
  }

  get hasCorrelationKey() {
    return Boolean(this.status?.correlationKey);
  }

  get displayCorrelationKey() {
    if (!this.hasCorrelationKey) {
      return "-";
    }
    return this.isCorrelationKeyVisible
      ? this.status.correlationKey
      : "********";
  }

  get correlationKeyIcon() {
    return this.isCorrelationKeyVisible ? "utility:hide" : "utility:preview";
  }

  get correlationKeyToggleLabel() {
    return this.isCorrelationKeyVisible
      ? "Hide correlation key"
      : "Show correlation key";
  }

  async loadStatus() {
    this.isLoading = true;
    this.errorMessage = undefined;
    this.isCorrelationKeyVisible = false;
    try {
      this.status = await getStatus({ opportunityId: this.recordId });
    } catch (error) {
      this.status = undefined;
      this.errorMessage =
        error?.body?.message || "Unable to load provisioning status.";
    } finally {
      this.isLoading = false;
    }
  }

  toggleCorrelationKey() {
    this.isCorrelationKeyVisible = !this.isCorrelationKeyVisible;
  }

  async handleRetry() {
    this.isRetrying = true;
    this.errorMessage = undefined;
    try {
      await retryProvisioning({ opportunityId: this.recordId });
      this.dispatchEvent(
        new ShowToastEvent({
          title: "Retry queued",
          message: "Provisioning has been queued for retry.",
          variant: "success"
        })
      );
      await this.loadStatus();
    } catch (error) {
      this.errorMessage =
        error?.body?.message || "Unable to retry provisioning.";
    } finally {
      this.isRetrying = false;
    }
  }
}
