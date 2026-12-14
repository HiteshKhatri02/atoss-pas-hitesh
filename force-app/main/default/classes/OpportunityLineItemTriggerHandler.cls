public class OpportunityLineItemTriggerHandler extends TriggerHandler {
  /**
   * Creates the OpportunityLineItem trigger handler.
   */
  public OpportunityLineItemTriggerHandler() {
    super('OpportunityLineItemTrigger');
  }

  /**
   * Prevents adding products to Closed Won Opportunities.
   */
  protected override void beforeInsert() {
    ProvisioningLineItemGuard.preventClosedWonEdits(
      (List<OpportunityLineItem>) Trigger.new,
      null
    );
  }

  /**
   * Prevents edits to products on Closed Won Opportunities.
   */
  protected override void beforeUpdate() {
    ProvisioningLineItemGuard.preventClosedWonEdits(
      (List<OpportunityLineItem>) Trigger.new,
      (List<OpportunityLineItem>) Trigger.old
    );
  }

  /**
   * Prevents deleting products from Closed Won Opportunities.
   */
  protected override void beforeDelete() {
    ProvisioningLineItemGuard.preventClosedWonEdits(
      null,
      (List<OpportunityLineItem>) Trigger.old
    );
  }

  /**
   * Rechecks provisioning eligibility after products are added.
   */
  protected override void afterInsert() {
    ProvisioningOpportunityService.onLineItemsChanged(
      (List<OpportunityLineItem>) Trigger.new,
      null
    );
  }

  /**
   * Rechecks provisioning eligibility after products are updated.
   */
  protected override void afterUpdate() {
    ProvisioningOpportunityService.onLineItemsChanged(
      (List<OpportunityLineItem>) Trigger.new,
      (List<OpportunityLineItem>) Trigger.old
    );
  }

  /**
   * Rechecks provisioning eligibility after products are deleted.
   */
  protected override void afterDelete() {
    ProvisioningOpportunityService.onLineItemsChanged(
      null,
      (List<OpportunityLineItem>) Trigger.old
    );
  }
}
