public class ProvisioningResponseEnvelope {
  public String idempotencyKey { get; set; }
  public Integer attemptNumber { get; set; }
  public String externalResponseId { get; set; }
  public String externalCorrelationId { get; set; }
  public String outcome { get; set; }
  public String errorCode { get; set; }
  public String errorDetail { get; set; }
}
