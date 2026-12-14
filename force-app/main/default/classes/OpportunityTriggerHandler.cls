public class OpportunityTriggerHandler extends TriggerHandler {
  /**
   * Creates the Opportunity trigger handler.
   */
  public OpportunityTriggerHandler() {
    super('OpportunityTrigger');
  }

  /**
   * Prevents changes to business keys already used by provisioning requests.
   */
  protected override void beforeUpdate() {
    ProvisioningOpportunityGuard.preventBusinessKeyChanges(
      (List<Opportunity>) Trigger.new,
      (Map<Id, Opportunity>) Trigger.oldMap
    );
  }

  /**
   * Creates provisioning requests when Opportunities become Closed Won.
   */
  protected override void afterUpdate() {
    ProvisioningOpportunityService.onAfterUpdate(
      (List<Opportunity>) Trigger.new,
      (Map<Id, Opportunity>) Trigger.oldMap
    );
  }
}
