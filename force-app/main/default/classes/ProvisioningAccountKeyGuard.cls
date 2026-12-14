public without sharing class ProvisioningAccountKeyGuard {
  /**
   * Blocks customer-key changes once an Account has a provisioning request.
   *
   * @param updated Accounts being updated.
   * @param previousById Previous Account values keyed by record ID.
   */
  public static void preventProvisioningKeyChanges(
    List<Account> updated,
    Map<Id, Account> previousById
  ) {
    Set<Id> changedAccountIds = new Set<Id>();
    Map<Id, Account> changedAccounts = new Map<Id, Account>();
    for (Account account : updated) {
      Account previous = previousById.get(account.Id);
      if (
        previous.Provisioning_Customer_Key__c !=
        account.Provisioning_Customer_Key__c
      ) {
        changedAccountIds.add(account.Id);
        changedAccounts.put(account.Id, account);
      }
    }
    if (changedAccountIds.isEmpty()) {
      return;
    }

    Set<Id> usedAccountIds = new Set<Id>();
    for (AggregateResult result : [
      SELECT Opportunity__r.AccountId accountId
      FROM Provisioning_Request__c
      WHERE Opportunity__r.AccountId IN :changedAccountIds
      WITH SYSTEM_MODE
      GROUP BY Opportunity__r.AccountId
    ]) {
      usedAccountIds.add((Id) result.get('accountId'));
    }
    for (Id accountId : usedAccountIds) {
      changedAccounts.get(accountId)
        .addError(
          'The provisioning customer key cannot change after a request has been created for the Account.'
        );
    }
  }
}
