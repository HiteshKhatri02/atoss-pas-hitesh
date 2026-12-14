public class ProvisioningGatewayResult {
  public String outcome { get; set; }
  public String externalResponseId { get; set; }
  public String externalCorrelationId { get; set; }
  public String errorCode { get; set; }
  public String errorDetail { get; set; }

  public static final String ACCEPTED = 'Accepted';
  public static final String SUCCEEDED = 'Succeeded';
  public static final String RETRYABLE_FAILURE = 'Retryable_Failure';
  public static final String PERMANENT_FAILURE = 'Permanent_Failure';
}
