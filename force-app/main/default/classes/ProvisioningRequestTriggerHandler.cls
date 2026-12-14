public class ProvisioningRequestTriggerHandler extends TriggerHandler {
  /**
   * Creates the provisioning request event trigger handler.
   */
  public ProvisioningRequestTriggerHandler() {
    super('ProvisioningRequestSubscriber');
  }

  /**
   * Queues dispatch for newly published provisioning request events.
   */
  protected override void afterInsert() {
    ProvisioningRequestEventHandler.handle(
      (List<Provisioning_Request_Dispatch__e>) Trigger.new
    );
  }
}
