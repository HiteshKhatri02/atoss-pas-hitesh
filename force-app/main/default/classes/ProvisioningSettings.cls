public class ProvisioningSettings {
  public Integer maxAttempts { get; private set; }
  public Integer retryDelaySeconds { get; private set; }
  public Integer dispatchReplayMinutes { get; private set; }
  public Integer processingTimeoutMinutes { get; private set; }

  /**
   * Loads and validates the default provisioning retry settings.
   *
   * @return Validated provisioning settings.
   * @throws ProvisioningConfigurationException If required settings are absent or invalid.
   */
  public static ProvisioningSettings load() {
    Provisioning_Settings__mdt setting = Provisioning_Settings__mdt.getInstance(
      'Default'
    );
    if (
      setting == null ||
      setting.Max_Attempts__c == null ||
      setting.Retry_Delay_Seconds__c == null ||
      setting.Dispatch_Replay_Minutes__c == null ||
      setting.Processing_Timeout_Minutes__c == null ||
      setting.Max_Attempts__c < 1 ||
      setting.Retry_Delay_Seconds__c < 0 ||
      setting.Dispatch_Replay_Minutes__c < 1 ||
      setting.Processing_Timeout_Minutes__c < 1
    ) {
      throw new ProvisioningConfigurationException(
        'Provisioning Default custom metadata is missing or invalid.'
      );
    }

    ProvisioningSettings result = new ProvisioningSettings();
    result.maxAttempts = setting.Max_Attempts__c.intValue();
    result.retryDelaySeconds = setting.Retry_Delay_Seconds__c.intValue();
    result.dispatchReplayMinutes = setting.Dispatch_Replay_Minutes__c.intValue();
    result.processingTimeoutMinutes = setting.Processing_Timeout_Minutes__c.intValue();
    return result;
  }

  public class ProvisioningConfigurationException extends Exception {
  }
}
