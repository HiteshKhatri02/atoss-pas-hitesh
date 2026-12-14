@IsTest
private class ProvisioningTriggerControlTest {
  /**
   * Verifies enabled, disabled, and unconfigured trigger-control behavior.
   */
  @IsTest
  static void readsMetadataAndDefaultsMissingControlsToEnabled() {
    System.assertEquals(
      true,
      ProvisioningTriggerControl.isEnabled('OpportunityTrigger')
    );
    System.assertEquals(
      false,
      ProvisioningTriggerControl.isEnabled('DisabledTest')
    );
    System.assertEquals(
      true,
      ProvisioningTriggerControl.isEnabled('UnconfiguredTest')
    );
  }

  /**
   * Verifies the handler rejects invocations outside Salesforce trigger execution.
   */
  @IsTest
  static void rejectsRunOutsideTriggerContext() {
    Boolean wasRejected = false;
    try {
      new AccountTriggerHandler().run();
    } catch (TriggerHandler.TriggerHandlerException caughtError) {
      wasRejected = true;
    }

    System.assert(wasRejected);
  }

  /**
   * Verifies bypasses can be queried, cleared individually, and cleared together.
   */
  @IsTest
  static void managesHandlerBypasses() {
    TriggerHandler.bypass('OpportunityTrigger');
    System.assert(TriggerHandler.isBypassed('OpportunityTrigger'));

    TriggerHandler.clearBypass('OpportunityTrigger');
    System.assert(!TriggerHandler.isBypassed('OpportunityTrigger'));

    TriggerHandler.bypass('AccountTrigger');
    TriggerHandler.clearAllBypasses();
    System.assert(!TriggerHandler.isBypassed('AccountTrigger'));
  }

  /**
   * Verifies a configured loop count blocks an execution beyond its limit.
   */
  @IsTest
  static void enforcesMaximumLoopCount() {
    Account account = new Account(Name = 'Loop Count Test');
    insert account;

    AccountTriggerHandler handler = new AccountTriggerHandler();
    handler.setMaxLoopCount(0);
    Boolean wasBlocked = false;
    try {
      update new Account(Id = account.Id, Name = 'Loop Count Test Updated');
    } catch (DmlException caughtError) {
      wasBlocked = caughtError.getMessage()
        .contains('Maximum trigger execution count');
    }
    handler.clearMaxLoopCount();

    System.assert(wasBlocked);
  }
}
