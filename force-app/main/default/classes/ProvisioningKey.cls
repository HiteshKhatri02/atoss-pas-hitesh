public class ProvisioningKey {
  /**
   * Generates the stable SHA-256 idempotency key for an Opportunity version.
   *
   * @param opportunity Opportunity with a business key and commercial version.
   * @return Lowercase hexadecimal SHA-256 digest.
   */
  public static String forOpportunity(Opportunity opportunity) {
    if (
      opportunity == null ||
      String.isBlank(opportunity.Provisioning_Business_Key__c) ||
      opportunity.Commercial_Version__c == null
    ) {
      throw new AuraHandledException(
        'A business key and commercial version are required.'
      );
    }

    String source =
      opportunity.Provisioning_Business_Key__c.trim().toLowerCase() +
      '|v' +
      String.valueOf(opportunity.Commercial_Version__c.setScale(0));
    return EncodingUtil.convertToHex(
        Crypto.generateDigest('SHA-256', Blob.valueOf(source))
      )
      .toLowerCase();
  }
}
