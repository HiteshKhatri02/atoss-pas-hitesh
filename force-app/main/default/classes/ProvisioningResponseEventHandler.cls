public without sharing class ProvisioningResponseEventHandler {
  /**
   * Converts response platform events into envelopes for bulk processing.
   *
   * @param events Salesforce response events to apply.
   */
  public static void handle(List<Provisioning_Response__e> events) {
    List<ProvisioningResponseEnvelope> envelopes = new List<ProvisioningResponseEnvelope>();
    for (Provisioning_Response__e responseEvent : events) {
      ProvisioningResponseEnvelope envelope = new ProvisioningResponseEnvelope();
      envelope.idempotencyKey = responseEvent.External_Idempotency_Key__c;
      envelope.attemptNumber = responseEvent.Attempt_Number__c == null
        ? null
        : responseEvent.Attempt_Number__c.intValue();
      envelope.externalResponseId = responseEvent.External_Response_Id__c;
      envelope.outcome = responseEvent.Outcome__c;
      envelope.errorCode = responseEvent.Error_Code__c;
      envelope.errorDetail = responseEvent.Error_Detail__c;
      envelopes.add(envelope);
    }
    ProvisioningResponseService.apply(envelopes);
  }
}
