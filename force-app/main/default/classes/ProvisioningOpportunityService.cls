public without sharing class ProvisioningOpportunityService {
  /**
   * Creates requests for eligible Opportunities selected by a backfill process.
   *
   * @param opportunityIds Candidate Opportunity IDs.
   */
  public static void backfillEligible(Set<Id> opportunityIds) {
    ensureRequests(opportunityIds);
  }

  /**
   * Creates a request when an Opportunity first changes to Closed Won.
   *
   * @param updated Updated Opportunities.
   * @param previousById Previous Opportunity values keyed by record ID.
   */
  public static void onAfterUpdate(
    List<Opportunity> updated,
    Map<Id, Opportunity> previousById
  ) {
    Set<Id> candidates = new Set<Id>();
    for (Opportunity opportunity : updated) {
      Opportunity previous = previousById.get(opportunity.Id);
      if (
        previous.StageName != 'Closed Won' &&
        opportunity.StageName == 'Closed Won'
      ) {
        candidates.add(opportunity.Id);
      }
    }
    ensureRequests(candidates);
  }

  /**
   * Rechecks provisioning eligibility for Opportunities affected by line-item changes.
   *
   * @param currentItems Current line items, or null for delete operations.
   * @param previousItems Previous line items, or null for insert operations.
   */
  public static void onLineItemsChanged(
    List<OpportunityLineItem> currentItems,
    List<OpportunityLineItem> previousItems
  ) {
    Set<Id> opportunityIds = new Set<Id>();
    if (currentItems != null) {
      for (OpportunityLineItem item : currentItems) {
        opportunityIds.add(item.OpportunityId);
      }
    }
    if (previousItems != null) {
      for (OpportunityLineItem item : previousItems) {
        opportunityIds.add(item.OpportunityId);
      }
    }
    ensureRequests(opportunityIds);
  }

  /**
   * Creates and dispatches idempotent requests for eligible candidate Opportunities.
   *
   * @param candidateIds Opportunity IDs to evaluate.
   */
  private static void ensureRequests(Set<Id> candidateIds) {
    if (candidateIds.isEmpty()) {
      return;
    }

    Map<Id, Opportunity> candidates = new Map<Id, Opportunity>(
      [
        SELECT
          Id,
          AccountId,
          Account.Provisioning_Customer_Key__c,
          Provisioning_Business_Key__c,
          Commercial_Version__c
        FROM Opportunity
        WHERE Id IN :candidateIds AND StageName = 'Closed Won'
        WITH SYSTEM_MODE
      ]
    );
    if (candidates.isEmpty()) {
      return;
    }

    Set<Id> eligibleOpportunityIds = candidates.keySet();
    Map<Id, Integer> productCounts = new Map<Id, Integer>();
    for (AggregateResult result : [
      SELECT OpportunityId opportunityId, COUNT(Id) itemCount
      FROM OpportunityLineItem
      WHERE OpportunityId IN :eligibleOpportunityIds
      WITH SYSTEM_MODE
      GROUP BY OpportunityId
    ]) {
      productCounts.put(
        (Id) result.get('opportunityId'),
        (Integer) result.get('itemCount')
      );
    }

    Set<String> keys = new Set<String>();
    Map<Id, String> keyByOpportunity = new Map<Id, String>();
    for (Opportunity opportunity : candidates.values()) {
      if (
        opportunity.AccountId != null &&
        !String.isBlank(opportunity.Account.Provisioning_Customer_Key__c) &&
        !String.isBlank(opportunity.Provisioning_Business_Key__c) &&
        opportunity.Commercial_Version__c != null &&
        opportunity.Commercial_Version__c > 0 &&
        productCounts.containsKey(opportunity.Id) &&
        productCounts.get(opportunity.Id) > 0
      ) {
        String key = ProvisioningKey.forOpportunity(opportunity);
        keys.add(key);
        keyByOpportunity.put(opportunity.Id, key);
      }
    }
    if (keys.isEmpty()) {
      return;
    }

    Set<String> existingKeys = new Set<String>();
    for (Provisioning_Request__c existing : [
      SELECT External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE External_Idempotency_Key__c IN :keys
      WITH SYSTEM_MODE
    ]) {
      existingKeys.add(existing.External_Idempotency_Key__c);
    }

    List<Provisioning_Request__c> requests = new List<Provisioning_Request__c>();
    for (Id opportunityId : keyByOpportunity.keySet()) {
      String key = keyByOpportunity.get(opportunityId);
      if (!existingKeys.contains(key)) {
        requests.add(
          new Provisioning_Request__c(
            Opportunity__c = opportunityId,
            Commercial_Version__c = candidates.get(opportunityId)
              .Commercial_Version__c,
            External_Idempotency_Key__c = key,
            Status__c = 'Queued',
            Attempt_Count__c = 0
          )
        );
      }
    }
    if (requests.isEmpty()) {
      return;
    }

    Database.SaveResult[] insertResults = Database.insert(
      requests,
      false,
      AccessLevel.SYSTEM_MODE
    );
    List<Provisioning_Request__c> insertedRequests = new List<Provisioning_Request__c>();
    for (Integer index = 0; index < insertResults.size(); index++) {
      if (insertResults[index].isSuccess()) {
        requests[index].Id = insertResults[index].getId();
        insertedRequests.add(requests[index]);
        continue;
      }

      for (Database.Error error : insertResults[index].getErrors()) {
        if (error.getStatusCode() == StatusCode.DUPLICATE_VALUE) {
          continue;
        }
        throw new RequestCreationException(
          'Unable to create provisioning request: ' + error.getMessage()
        );
      }
    }
    ProvisioningEventPublisher.publishRequests(insertedRequests);
  }

  public class RequestCreationException extends Exception {
  }
}
