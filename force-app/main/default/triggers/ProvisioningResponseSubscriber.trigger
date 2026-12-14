trigger ProvisioningResponseSubscriber on Provisioning_Response__e(
  after insert
) {
  new ProvisioningResponseTriggerHandler().run();
}
