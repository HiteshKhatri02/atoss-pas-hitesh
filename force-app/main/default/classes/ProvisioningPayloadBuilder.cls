public without sharing class ProvisioningPayloadBuilder {
  /**
   * Builds the outbound payload from a request's Opportunity and products.
   *
   * @param request Provisioning request to serialize.
   * @return Validated payload for the downstream service.
   * @throws ProvisioningPayloadException If required customer or product data is invalid.
   */
  public static ProvisioningPayload build(Provisioning_Request__c request) {
    Opportunity opportunity = [
      SELECT
        Id,
        Name,
        Provisioning_Business_Key__c,
        Commercial_Version__c,
        Account.Provisioning_Customer_Key__c
      FROM Opportunity
      WHERE Id = :request.Opportunity__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];

    if (String.isBlank(opportunity.Account.Provisioning_Customer_Key__c)) {
      throw new ProvisioningPayloadException(
        'Account provisioning customer key is required.'
      );
    }

    List<OpportunityLineItem> sourceItems = [
      SELECT Product2.ProductCode, Quantity
      FROM OpportunityLineItem
      WHERE OpportunityId = :opportunity.Id
      WITH SYSTEM_MODE
      ORDER BY SortOrder
    ];
    if (sourceItems.isEmpty()) {
      throw new ProvisioningPayloadException(
        'At least one Opportunity Product is required.'
      );
    }

    ProvisioningPayload payload = new ProvisioningPayload();
    payload.customerKey = opportunity.Account.Provisioning_Customer_Key__c;
    payload.businessKey = opportunity.Provisioning_Business_Key__c;
    payload.idempotencyKey = request.External_Idempotency_Key__c;
    payload.commercialVersion = opportunity.Commercial_Version__c.intValue();
    payload.products = new List<ProvisioningPayload.LineItem>();

    for (OpportunityLineItem item : sourceItems) {
      if (
        String.isBlank(item.Product2.ProductCode) ||
        item.Quantity == null ||
        item.Quantity <= 0
      ) {
        throw new ProvisioningPayloadException(
          'Every Opportunity Product must have a product code and a positive quantity.'
        );
      }

      ProvisioningPayload.LineItem line = new ProvisioningPayload.LineItem();
      line.productCode = item.Product2.ProductCode;
      line.quantity = item.Quantity;
      payload.products.add(line);
    }
    return payload;
  }

  public class ProvisioningPayloadException extends Exception {
  }
}
