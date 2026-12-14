trigger ProvisioningRequestSubscriber on Provisioning_Request_Dispatch__e(
  after insert
) {
  new ProvisioningRequestTriggerHandler().run();
}
