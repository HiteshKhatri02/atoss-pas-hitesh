@IsTest
private class HttpProvisioningGatewayTest {
  /**
   * Verifies headers and classification of successful and failed responses.
   */
  @IsTest
  static void sendsIdempotencyKeyAndClassifiesServiceOutcomes() {
    Test.setMock(
      HttpCalloutMock.class,
      new ProvisioningHttpMock(
        200,
        '{"outcome":"success","responseId":"resp-1"}'
      )
    );
    ProvisioningPayload payload = samplePayload();
    Test.startTest();
    ProvisioningGatewayResult success = new HttpProvisioningGateway()
      .submit(payload, 1);
    Test.stopTest();
    System.assertEquals(ProvisioningGatewayResult.SUCCEEDED, success.outcome);
    System.assertEquals('resp-1', success.externalResponseId);

    Test.setMock(
      HttpCalloutMock.class,
      new ProvisioningHttpMock(503, 'unavailable')
    );
    ProvisioningGatewayResult retryable = new HttpProvisioningGateway()
      .submit(payload, 2);
    System.assertEquals(
      ProvisioningGatewayResult.RETRYABLE_FAILURE,
      retryable.outcome
    );

    Test.setMock(
      HttpCalloutMock.class,
      new ProvisioningHttpMock(422, 'rejected')
    );
    ProvisioningGatewayResult permanent = new HttpProvisioningGateway()
      .submit(payload, 3);
    System.assertEquals(
      ProvisioningGatewayResult.PERMANENT_FAILURE,
      permanent.outcome
    );
  }

  /**
   * Verifies that an accepted response is handed off for a later callback.
   */
  @IsTest
  static void acceptedResponseWaitsForCallback() {
    Test.setMock(HttpCalloutMock.class, new ProvisioningHttpMock(202, ''));
    ProvisioningGatewayResult result = new HttpProvisioningGateway()
      .submit(samplePayload(), 1);
    System.assertEquals(ProvisioningGatewayResult.ACCEPTED, result.outcome);
  }

  /**
   * Builds a representative provisioning payload for gateway tests.
   *
   * @return Minimal valid test payload.
   */
  private static ProvisioningPayload samplePayload() {
    ProvisioningPayload payload = new ProvisioningPayload();
    payload.customerKey = 'customer';
    payload.businessKey = 'deal';
    payload.idempotencyKey = 'stable-key';
    payload.commercialVersion = 1;
    payload.products = new List<ProvisioningPayload.LineItem>();
    ProvisioningPayload.LineItem item = new ProvisioningPayload.LineItem();
    item.productCode = 'PLAN';
    item.quantity = 1;
    payload.products.add(item);
    return payload;
  }

  private class ProvisioningHttpMock implements HttpCalloutMock {
    private Integer statusCode;
    private String body;

    /**
     * Creates a mock with the requested HTTP status and response body.
     *
     * @param responseStatus Mock HTTP status code.
     * @param responseBody Mock response body.
     */
    ProvisioningHttpMock(Integer responseStatus, String responseBody) {
      statusCode = responseStatus;
      body = responseBody;
    }

    /**
     * Validates the outbound request and returns the configured mock response.
     *
     * @param request Outbound request issued by the gateway.
     * @return Configured mock HTTP response.
     */
    public HttpResponse respond(HttpRequest request) {
      System.assertEquals('POST', request.getMethod());
      System.assertEquals('stable-key', request.getHeader('Idempotency-Key'));
      System.assertEquals(
        'callout:Provisioning_Service/v1/tenants',
        request.getEndpoint()
      );
      HttpResponse response = new HttpResponse();
      response.setStatusCode(statusCode);
      response.setBody(body);
      return response;
    }
  }
}
