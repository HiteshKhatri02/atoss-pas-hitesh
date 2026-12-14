public without sharing class ProvisioningOpportunityGuard {
  /**
   * Blocks business-key changes after a provisioning request exists.
   *
   * @param updated Opportunities being updated.
   * @param previousById Previous Opportunity values keyed by record ID.
   */
  public static void preventBusinessKeyChanges(
    List<Opportunity> updated,
    Map<Id, Opportunity> previousById
  ) {
    Set<Id> changedIds = new Set<Id>();
    Map<Id, Opportunity> changedOpportunities = new Map<Id, Opportunity>();
    for (Opportunity opportunity : updated) {
      Opportunity previous = previousById.get(opportunity.Id);
      if (
        !String.isBlank(previous.Provisioning_Business_Key__c) &&
        previous.Provisioning_Business_Key__c !=
        opportunity.Provisioning_Business_Key__c
      ) {
        changedIds.add(opportunity.Id);
        changedOpportunities.put(opportunity.Id, opportunity);
      }
    }
    if (changedIds.isEmpty()) {
      return;
    }

    for (Provisioning_Request__c request : [
      SELECT Opportunity__c
      FROM Provisioning_Request__c
      WHERE Opportunity__c IN :changedIds
      WITH SYSTEM_MODE
    ]) {
      changedOpportunities.get(request.Opportunity__c)
        .addError(
          'The provisioning business key cannot change after a request has been created.'
        );
    }
  }
}
