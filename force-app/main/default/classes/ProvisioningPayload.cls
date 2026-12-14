public class ProvisioningPayload {
  public String customerKey { get; set; }
  public String businessKey { get; set; }
  public String idempotencyKey { get; set; }
  public Integer commercialVersion { get; set; }
  public List<LineItem> products { get; set; }

  public class LineItem {
    public String productCode { get; set; }
    public Decimal quantity { get; set; }
  }
}
