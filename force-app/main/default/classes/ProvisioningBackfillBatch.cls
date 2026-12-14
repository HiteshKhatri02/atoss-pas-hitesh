public without sharing class ProvisioningBackfillBatch implements Database.Batchable<SObject> {
  /**
   * Selects eligible won Opportunities for provisioning backfill.
   *
   * @param context Salesforce batch context.
   * @return Query locator for candidate Opportunities.
   */
  public Database.QueryLocator start(Database.BatchableContext context) {
    return Database.getQueryLocator(
      [
        SELECT Id
        FROM Opportunity
        WHERE
          StageName = 'Closed Won'
          AND AccountId != NULL
          AND Provisioning_Business_Key__c != NULL
          AND Commercial_Version__c != NULL
        WITH SYSTEM_MODE
      ]
    );
  }

  /**
   * Sends one batch scope of Opportunity IDs to the request service.
   *
   * @param context Salesforce batch context.
   * @param scope Opportunity records in this batch scope.
   */
  public void execute(Database.BatchableContext context, List<SObject> scope) {
    Set<Id> opportunityIds = new Set<Id>();
    for (SObject item : scope) {
      Opportunity opportunity = (Opportunity) item;
      opportunityIds.add(opportunity.Id);
    }
    ProvisioningOpportunityService.backfillEligible(opportunityIds);
  }

  /**
   * Completes the backfill batch.
   *
   * @param context Salesforce batch context.
   */
  public void finish(Database.BatchableContext context) {
  }
}
