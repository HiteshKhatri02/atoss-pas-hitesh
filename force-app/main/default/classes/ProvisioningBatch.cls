public without sharing class ProvisioningBatch implements Database.Batchable<SObject>, Database.AllowsCallouts {
  private Set<Id> requestIds;

  /**
   * Creates a batch that processes the supplied provisioning requests.
   *
   * @param ids Provisioning request IDs to process.
   */
  public ProvisioningBatch(Set<Id> ids) {
    requestIds = ids;
  }

  /**
   * Locates persisted requests eligible for this batch.
   *
   * @param context Salesforce batch context.
   * @return Query locator for requested provisioning records.
   */
  public Database.QueryLocator start(Database.BatchableContext context) {
    return Database.getQueryLocator(
      [
        SELECT Id
        FROM Provisioning_Request__c
        WHERE Id IN :requestIds
        WITH SYSTEM_MODE
      ]
    );
  }

  /**
   * Validates, sends, and records the outcome for one request.
   *
   * @param context Salesforce batch context.
   * @param scope Batch scope; configured to contain one request.
   */
  public void execute(Database.BatchableContext context, List<SObject> scope) {
    Provisioning_Request__c request = [
      SELECT
        Id,
        Opportunity__c,
        Status__c,
        Attempt_Count__c,
        Current_Attempt_Number__c,
        Next_Attempt_At__c,
        External_Idempotency_Key__c,
        Payload_Hash__c
      FROM Provisioning_Request__c
      WHERE Id = :scope[0].Id
      WITH SYSTEM_MODE
      FOR UPDATE
    ];

    if (
      request.Status__c != 'Queued' &&
      request.Status__c != 'Retryable_Failure'
    ) {
      return;
    }
    if (
      request.Next_Attempt_At__c != null &&
      request.Next_Attempt_At__c > System.now()
    ) {
      return;
    }

    ProvisioningSettings settings = ProvisioningSettings.load();
    Integer priorAttempts = request.Attempt_Count__c == null
      ? 0
      : request.Attempt_Count__c.intValue();
    if (priorAttempts >= settings.maxAttempts) {
      return;
    }

    Integer attemptNumber = priorAttempts + 1;
    Datetime startedAt = System.now();
    ProvisioningPayload payload;
    try {
      payload = ProvisioningPayloadBuilder.build(request);
    } catch (ProvisioningPayloadBuilder.ProvisioningPayloadException caughtError) {
      recordPermanentFailure(
        request,
        attemptNumber,
        startedAt,
        'DATA_QUALITY',
        caughtError.getMessage().left(1000)
      );
      return;
    }

    String payloadHash = EncodingUtil.convertToHex(
        Crypto.generateDigest('SHA-256', Blob.valueOf(JSON.serialize(payload)))
      )
      .toLowerCase();
    if (
      !String.isBlank(request.Payload_Hash__c) &&
      request.Payload_Hash__c != payloadHash
    ) {
      String errorDetail = 'The commercial payload changed after the first provisioning attempt.';
      recordPermanentFailure(
        request,
        attemptNumber,
        startedAt,
        'PAYLOAD_CHANGED',
        errorDetail
      );
      return;
    }

    ProvisioningGatewayResult result;
    try {
      result = new HttpProvisioningGateway().submit(payload, attemptNumber);
    } catch (CalloutException caughtError) {
      result = new ProvisioningGatewayResult();
      result.outcome = ProvisioningGatewayResult.RETRYABLE_FAILURE;
      result.externalResponseId = 'callout-' + String.valueOf(attemptNumber);
      result.errorCode = 'CALLOUT_EXCEPTION';
      result.errorDetail = caughtError.getMessage();
    }

    if (
      String.isBlank(result.externalResponseId) &&
      result.outcome != ProvisioningGatewayResult.ACCEPTED
    ) {
      result.externalResponseId = 'response-' + String.valueOf(attemptNumber);
    }

    request.Payload_Hash__c = payloadHash;
    request.Status__c = 'Processing';
    request.Attempt_Count__c = attemptNumber;
    request.Current_Attempt_Number__c = attemptNumber;
    request.Last_Attempt_At__c = startedAt;
    request.Next_Attempt_At__c = null;
    Database.insert(
      new Provisioning_Attempt__c(
        Provisioning_Request__c = request.Id,
        Attempt_Number__c = attemptNumber,
        Status__c = 'Processing',
        Started_At__c = startedAt
      ),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Database.update(request, true, AccessLevel.SYSTEM_MODE);

    ProvisioningResponseEnvelope envelope = new ProvisioningResponseEnvelope();
    envelope.idempotencyKey = request.External_Idempotency_Key__c;
    envelope.attemptNumber = attemptNumber;
    envelope.externalResponseId = result.externalResponseId;
    envelope.externalCorrelationId = result.externalCorrelationId;
    envelope.outcome = result.outcome;
    envelope.errorCode = result.errorCode;
    envelope.errorDetail = result.errorDetail;
    ProvisioningResponseService.apply(envelope);
  }

  /**
   * Records an attempt that failed before an outbound call was made.
   *
   * @param request Provisioning request being processed.
   * @param attemptNumber Attempt number being recorded.
   * @param startedAt Time the attempt began.
   * @param errorCode Stable failure code.
   * @param errorDetail Safe failure description.
   */
  private static void recordPermanentFailure(
    Provisioning_Request__c request,
    Integer attemptNumber,
    Datetime startedAt,
    String errorCode,
    String errorDetail
  ) {
    request.Status__c = 'Permanent_Failure';
    request.Attempt_Count__c = attemptNumber;
    request.Current_Attempt_Number__c = attemptNumber;
    request.Last_Attempt_At__c = startedAt;
    request.Next_Attempt_At__c = null;
    request.Latest_Error_Code__c = errorCode;
    request.Latest_Error_Detail__c = errorDetail;
    Database.insert(
      new Provisioning_Attempt__c(
        Provisioning_Request__c = request.Id,
        Attempt_Number__c = attemptNumber,
        Status__c = 'Permanent_Failure',
        Started_At__c = startedAt,
        Completed_At__c = startedAt,
        Error_Code__c = errorCode,
        Error_Detail__c = errorDetail
      ),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Database.update(request, true, AccessLevel.SYSTEM_MODE);
  }

  /**
   * Completes the provisioning batch.
   *
   * @param context Salesforce batch context.
   */
  public void finish(Database.BatchableContext context) {
  }
}
