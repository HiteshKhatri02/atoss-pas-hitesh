public without sharing class ProvisioningLineItemGuard {
  /**
   * Blocks product changes when either affected parent Opportunity is Closed Won.
   *
   * @param currentItems Current line items, or null for delete operations.
   * @param previousItems Previous line items, or null for insert operations.
   */
  public static void preventClosedWonEdits(
    List<OpportunityLineItem> currentItems,
    List<OpportunityLineItem> previousItems
  ) {
    Set<Id> opportunityIds = new Set<Id>();
    if (currentItems != null) {
      for (OpportunityLineItem item : currentItems) {
        if (item.OpportunityId != null) {
          opportunityIds.add(item.OpportunityId);
        }
      }
    }
    if (previousItems != null) {
      for (OpportunityLineItem item : previousItems) {
        if (item.OpportunityId != null) {
          opportunityIds.add(item.OpportunityId);
        }
      }
    }

    Set<Id> closedWonIds = new Set<Id>();
    for (Opportunity opportunity : [
      SELECT Id
      FROM Opportunity
      WHERE Id IN :opportunityIds AND StageName = 'Closed Won'
      WITH SYSTEM_MODE
    ]) {
      closedWonIds.add(opportunity.Id);
    }
    if (closedWonIds.isEmpty()) {
      return;
    }

    if (currentItems != null) {
      for (Integer index = 0; index < currentItems.size(); index++) {
        Boolean currentParentClosedWon = closedWonIds.contains(
          currentItems[index].OpportunityId
        );
        Boolean previousParentClosedWon =
          previousItems != null &&
          closedWonIds.contains(previousItems[index].OpportunityId);
        if (currentParentClosedWon || previousParentClosedWon) {
          currentItems[index]
            .addError('Reopen the Opportunity before changing its products.');
        }
      }
    } else if (previousItems != null) {
      for (OpportunityLineItem item : previousItems) {
        if (closedWonIds.contains(item.OpportunityId)) {
          item.addError('Reopen the Opportunity before changing its products.');
        }
      }
    }
  }
}
