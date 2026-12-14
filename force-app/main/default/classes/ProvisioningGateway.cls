public interface ProvisioningGateway {
  /**
   * Submits a provisioning payload and classifies the downstream response.
   *
   * @param payload Outbound tenant payload.
   * @param attemptNumber Current provisioning attempt number.
   * @return Classified gateway result.
   */
  ProvisioningGatewayResult submit(
    ProvisioningPayload payload,
    Integer attemptNumber
  );
}
