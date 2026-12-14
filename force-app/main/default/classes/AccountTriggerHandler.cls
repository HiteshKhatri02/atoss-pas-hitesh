public class AccountTriggerHandler extends TriggerHandler {
  /**
   * Creates the Account trigger handler.
   */
  public AccountTriggerHandler() {
    super('AccountTrigger');
  }

  /**
   * Prevents changes to customer keys already used by provisioning requests.
   */
  protected override void beforeUpdate() {
    ProvisioningAccountKeyGuard.preventProvisioningKeyChanges(
      (List<Account>) Trigger.new,
      (Map<Id, Account>) Trigger.oldMap
    );
  }
}
