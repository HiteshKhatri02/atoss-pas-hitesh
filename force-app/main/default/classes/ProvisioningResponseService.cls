public without sharing class ProvisioningResponseService {
  /**
   * Applies one response using the bulk response-processing path.
   *
   * @param envelope Downstream response to apply.
   */
  public static void apply(ProvisioningResponseEnvelope envelope) {
    apply(new List<ProvisioningResponseEnvelope>{ envelope });
  }

  /**
   * Correlates and applies downstream responses in bulk.
   *
   * @param envelopes Responses to apply.
   */
  public static void apply(List<ProvisioningResponseEnvelope> envelopes) {
    Set<String> keys = new Set<String>();
    Set<Integer> attemptNumbers = new Set<Integer>();
    for (ProvisioningResponseEnvelope envelope : envelopes) {
      if (
        envelope != null &&
        !String.isBlank(envelope.idempotencyKey) &&
        envelope.attemptNumber != null
      ) {
        keys.add(envelope.idempotencyKey);
        attemptNumbers.add(envelope.attemptNumber);
      }
    }
    if (keys.isEmpty()) {
      return;
    }

    Map<String, Provisioning_Request__c> requestsByKey = new Map<String, Provisioning_Request__c>();
    for (Provisioning_Request__c request : [
      SELECT
        Id,
        External_Idempotency_Key__c,
        Status__c,
        Attempt_Count__c,
        Current_Attempt_Number__c,
        Next_Attempt_At__c
      FROM Provisioning_Request__c
      WHERE External_Idempotency_Key__c IN :keys
      WITH SYSTEM_MODE
      FOR UPDATE
    ]) {
      requestsByKey.put(request.External_Idempotency_Key__c, request);
    }

    Set<Id> requestIds = new Set<Id>();
    for (Provisioning_Request__c request : requestsByKey.values()) {
      requestIds.add(request.Id);
    }
    Map<String, Provisioning_Attempt__c> attemptsByKey = new Map<String, Provisioning_Attempt__c>();
    if (!requestIds.isEmpty()) {
      for (Provisioning_Attempt__c attempt : [
        SELECT
          Id,
          Provisioning_Request__c,
          Attempt_Number__c,
          Status__c,
          External_Response_Id__c,
          External_Correlation_Id__c
        FROM Provisioning_Attempt__c
        WHERE
          Provisioning_Request__c IN :requestIds
          AND Attempt_Number__c IN :attemptNumbers
        WITH SYSTEM_MODE
        FOR UPDATE
      ]) {
        attemptsByKey.put(
          attemptKey(
            attempt.Provisioning_Request__c,
            attempt.Attempt_Number__c
          ),
          attempt
        );
      }
    }

    Map<Id, Provisioning_Request__c> changedRequests = new Map<Id, Provisioning_Request__c>();
    Map<Id, Provisioning_Attempt__c> changedAttempts = new Map<Id, Provisioning_Attempt__c>();
    ProvisioningSettings settings = ProvisioningSettings.load();
    Datetime completedAt = System.now();

    for (ProvisioningResponseEnvelope envelope : envelopes) {
      if (
        envelope == null ||
        String.isBlank(envelope.idempotencyKey) ||
        envelope.attemptNumber == null ||
        (envelope.outcome != ProvisioningGatewayResult.ACCEPTED &&
        String.isBlank(envelope.externalResponseId))
      ) {
        System.debug(
          LoggingLevel.ERROR,
          'Ignoring an incomplete provisioning response event.'
        );
        continue;
      }

      Provisioning_Request__c request = requestsByKey.get(
        envelope.idempotencyKey
      );
      if (request == null) {
        System.debug(
          LoggingLevel.ERROR,
          'Provisioning response did not match a request key: ' +
          envelope.idempotencyKey
        );
        continue;
      }
      String key = attemptKey(request.Id, envelope.attemptNumber);
      Provisioning_Attempt__c attempt = attemptsByKey.get(key);
      if (attempt == null) {
        System.debug(
          LoggingLevel.ERROR,
          'Provisioning response did not match an attempt for request ' +
          envelope.idempotencyKey
        );
        continue;
      }
      if (
        envelope.outcome != ProvisioningGatewayResult.ACCEPTED &&
        !String.isBlank(envelope.externalResponseId) &&
        envelope.externalResponseId.length() > 100
      ) {
        continue;
      }
      if (!String.isBlank(attempt.External_Response_Id__c)) {
        continue;
      }

      if (envelope.outcome == ProvisioningGatewayResult.ACCEPTED) {
        if (String.isBlank(attempt.External_Correlation_Id__c)) {
          attempt.External_Correlation_Id__c = trimTo(
            envelope.externalCorrelationId,
            100
          );
        }
        changedAttempts.put(attempt.Id, attempt);
        continue;
      }
      if (
        envelope.outcome != ProvisioningGatewayResult.SUCCEEDED &&
        envelope.outcome != ProvisioningGatewayResult.RETRYABLE_FAILURE &&
        envelope.outcome != ProvisioningGatewayResult.PERMANENT_FAILURE
      ) {
        System.debug(
          LoggingLevel.ERROR,
          'Ignoring unsupported provisioning outcome: ' + envelope.outcome
        );
        continue;
      }

      attempt.External_Response_Id__c = envelope.externalResponseId;
      attempt.Completed_At__c = completedAt;
      attempt.Error_Code__c = trimTo(envelope.errorCode, 100);
      attempt.Error_Detail__c = trimTo(envelope.errorDetail, 1000);
      if (envelope.outcome == ProvisioningGatewayResult.SUCCEEDED) {
        attempt.Status__c = 'Succeeded';
      } else if (
        envelope.outcome == ProvisioningGatewayResult.RETRYABLE_FAILURE
      ) {
        attempt.Status__c = 'Retryable_Failure';
      } else {
        attempt.Status__c = 'Permanent_Failure';
      }
      changedAttempts.put(attempt.Id, attempt);

      if (isTerminal(request.Status__c)) {
        continue;
      }

      Boolean isCurrentAttempt =
        request.Current_Attempt_Number__c != null &&
        request.Current_Attempt_Number__c.intValue() == envelope.attemptNumber;
      if (envelope.outcome == ProvisioningGatewayResult.SUCCEEDED) {
        request.Status__c = 'Succeeded';
        request.Next_Attempt_At__c = null;
        request.Latest_Error_Code__c = null;
        request.Latest_Error_Detail__c = null;
        changedRequests.put(request.Id, request);
      } else if (isCurrentAttempt && request.Status__c == 'Processing') {
        request.Status__c = envelope.outcome;
        request.Latest_Error_Code__c = trimTo(envelope.errorCode, 100);
        request.Latest_Error_Detail__c = trimTo(envelope.errorDetail, 1000);
        if (
          envelope.outcome == ProvisioningGatewayResult.RETRYABLE_FAILURE &&
          request.Attempt_Count__c != null &&
          request.Attempt_Count__c.intValue() < settings.maxAttempts
        ) {
          request.Next_Attempt_At__c = completedAt.addSeconds(
            settings.retryDelaySeconds
          );
        } else {
          request.Next_Attempt_At__c = null;
        }
        changedRequests.put(request.Id, request);
      }
    }

    if (!changedAttempts.isEmpty()) {
      Database.update(changedAttempts.values(), true, AccessLevel.SYSTEM_MODE);
    }
    if (!changedRequests.isEmpty()) {
      Database.update(changedRequests.values(), true, AccessLevel.SYSTEM_MODE);
    }
  }

  /**
   * Identifies request states that cannot transition to another state.
   *
   * @param status Current request status.
   * @return True when the status is terminal.
   */
  private static Boolean isTerminal(String status) {
    return status == 'Succeeded' || status == 'Permanent_Failure';
  }

  /**
   * Builds a stable map key for a request attempt.
   *
   * @param requestId Provisioning request ID.
   * @param attemptNumber Attempt number.
   * @return Composite request-and-attempt key.
   */
  private static String attemptKey(Id requestId, Decimal attemptNumber) {
    return String.valueOf(requestId) +
      ':' +
      String.valueOf(attemptNumber.intValue());
  }

  /**
   * Truncates a value to the field's maximum supported length.
   *
   * @param value Source value.
   * @param maxLength Maximum output length.
   * @return Null or a value no longer than the requested length.
   */
  private static String trimTo(String value, Integer maxLength) {
    return value == null ? null : value.left(maxLength);
  }
}
