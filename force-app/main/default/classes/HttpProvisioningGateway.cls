public class HttpProvisioningGateway implements ProvisioningGateway {
  /**
   * Sends a tenant request through the configured Named Credential.
   *
   * @param payload Outbound tenant payload.
   * @param attemptNumber Current provisioning attempt number.
   * @return Classified gateway result.
   */
  public ProvisioningGatewayResult submit(
    ProvisioningPayload payload,
    Integer attemptNumber
  ) {
    HttpRequest request = new HttpRequest();
    request.setEndpoint('callout:Provisioning_Service/v1/tenants');
    request.setMethod('POST');
    request.setHeader('Content-Type', 'application/json');
    request.setHeader('Idempotency-Key', payload.idempotencyKey);
    request.setHeader('X-Provisioning-Attempt', String.valueOf(attemptNumber));
    request.setTimeout(120000);
    request.setBody(JSON.serialize(payload));

    HttpResponse response = new Http().send(request);
    Integer statusCode = response.getStatusCode();
    ProvisioningGatewayResult result = new ProvisioningGatewayResult();
    result.externalResponseId = response.getHeader('X-Response-Id');

    if (statusCode == 202) {
      result.outcome = ProvisioningGatewayResult.ACCEPTED;
      result.externalCorrelationId = response.getHeader('Location');
      return result;
    }

    if (statusCode < 200 || statusCode >= 300) {
      result.outcome = statusCode == 408 ||
        statusCode == 429 ||
        statusCode >= 500
        ? ProvisioningGatewayResult.RETRYABLE_FAILURE
        : ProvisioningGatewayResult.PERMANENT_FAILURE;
      result.errorCode = 'HTTP_' + String.valueOf(statusCode);
      result.errorDetail =
        'The provisioning service returned HTTP ' +
        String.valueOf(statusCode) +
        '.';
      return result;
    }

    Map<String, Object> responseBody;
    try {
      responseBody = (Map<String, Object>) JSON.deserializeUntyped(
        response.getBody()
      );
    } catch (JSONException caughtError) {
      result.outcome = ProvisioningGatewayResult.PERMANENT_FAILURE;
      result.errorCode = 'INVALID_RESPONSE';
      result.errorDetail = 'The provisioning service returned malformed JSON.';
      return result;
    }

    if (responseBody == null || !responseBody.containsKey('outcome')) {
      result.outcome = ProvisioningGatewayResult.PERMANENT_FAILURE;
      result.errorCode = 'INVALID_RESPONSE';
      result.errorDetail = 'The provisioning service response did not include an outcome.';
      return result;
    }

    String outcome = String.valueOf(responseBody.get('outcome')).toLowerCase();
    if (outcome == 'success') {
      result.outcome = ProvisioningGatewayResult.SUCCEEDED;
    } else if (outcome == 'temporary_failure') {
      result.outcome = ProvisioningGatewayResult.RETRYABLE_FAILURE;
    } else if (outcome == 'permanent_rejection') {
      result.outcome = ProvisioningGatewayResult.PERMANENT_FAILURE;
    } else {
      result.outcome = ProvisioningGatewayResult.PERMANENT_FAILURE;
      result.errorCode = 'INVALID_OUTCOME';
      result.errorDetail = 'The provisioning service returned an unsupported outcome.';
      return result;
    }

    if (responseBody.containsKey('responseId')) {
      result.externalResponseId = String.valueOf(
        responseBody.get('responseId')
      );
    }
    if (responseBody.containsKey('errorCode')) {
      result.errorCode = String.valueOf(responseBody.get('errorCode'));
    }
    if (responseBody.containsKey('errorDetail')) {
      result.errorDetail = String.valueOf(responseBody.get('errorDetail'));
    }
    return result;
  }
}
