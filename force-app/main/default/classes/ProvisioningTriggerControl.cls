public class ProvisioningTriggerControl {
  /**
   * Returns whether the trigger identified by its Custom Metadata developer name is enabled.
   *
   * @param triggerKey Custom Metadata developer name for the trigger.
   * @return True when enabled or when no configuration exists.
   */
  public static Boolean isEnabled(String triggerKey) {
    Provisioning_Trigger_Control__mdt config = Provisioning_Trigger_Control__mdt.getInstance(
      triggerKey
    );
    return config == null || config.Enabled__c == null || config.Enabled__c;
  }
}
