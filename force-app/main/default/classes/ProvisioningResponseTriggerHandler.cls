public class ProvisioningResponseTriggerHandler extends TriggerHandler {
  /**
   * Creates the provisioning response event trigger handler.
   */
  public ProvisioningResponseTriggerHandler() {
    super('ProvisioningResponseSubscriber');
  }

  /**
   * Applies newly published downstream response events.
   */
  protected override void afterInsert() {
    ProvisioningResponseEventHandler.handle(
      (List<Provisioning_Response__e>) Trigger.new
    );
  }
}
