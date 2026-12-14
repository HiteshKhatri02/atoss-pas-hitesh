public without sharing class ProvisioningRetryScheduler implements Schedulable {
  /**
   * Recovers stale processing requests and dispatches due requests and retries.
   *
   * @param context Salesforce scheduler context.
   */
  public void execute(SchedulableContext context) {
    ProvisioningSettings settings = ProvisioningSettings.load();
    Datetime nowValue = System.now();
    Datetime dispatchCutoff = nowValue.addMinutes(
      -settings.dispatchReplayMinutes
    );
    Datetime processingCutoff = nowValue.addMinutes(
      -settings.processingTimeoutMinutes
    );

    List<Provisioning_Request__c> staleProcessing = [
      SELECT
        Id,
        Status__c,
        Attempt_Count__c,
        Current_Attempt_Number__c,
        Next_Attempt_At__c,
        Last_Attempt_At__c,
        External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE Status__c = 'Processing' AND Last_Attempt_At__c <= :processingCutoff
      WITH SYSTEM_MODE
      LIMIT 200
      FOR UPDATE
    ];
    Set<Id> staleRequestIds = new Set<Id>();
    for (Provisioning_Request__c request : staleProcessing) {
      staleRequestIds.add(request.Id);
    }

    Map<String, Provisioning_Attempt__c> attemptsByKey = new Map<String, Provisioning_Attempt__c>();
    if (!staleRequestIds.isEmpty()) {
      for (Provisioning_Attempt__c attempt : [
        SELECT
          Id,
          Provisioning_Request__c,
          Attempt_Number__c,
          Status__c,
          Completed_At__c,
          Error_Code__c,
          Error_Detail__c
        FROM Provisioning_Attempt__c
        WHERE
          Provisioning_Request__c IN :staleRequestIds
          AND Status__c = 'Processing'
        WITH SYSTEM_MODE
      ]) {
        attemptsByKey.put(
          String.valueOf(attempt.Provisioning_Request__c) +
            ':' +
            String.valueOf(attempt.Attempt_Number__c.intValue()),
          attempt
        );
      }
    }

    List<Provisioning_Attempt__c> attemptsToUpdate = new List<Provisioning_Attempt__c>();
    List<Provisioning_Request__c> requestsToUpdate = new List<Provisioning_Request__c>();
    List<Provisioning_Request__c> toPublish = new List<Provisioning_Request__c>();
    for (Provisioning_Request__c request : staleProcessing) {
      Integer count = request.Attempt_Count__c == null
        ? 0
        : request.Attempt_Count__c.intValue();
      request.Status__c = 'Retryable_Failure';
      request.Latest_Error_Code__c = 'PROCESSING_TIMEOUT';
      request.Latest_Error_Detail__c =
        'The asynchronous attempt did not complete within ' +
        String.valueOf(settings.processingTimeoutMinutes) +
        ' minutes.';
      if (count < settings.maxAttempts) {
        request.Next_Attempt_At__c = nowValue;
        toPublish.add(request);
      } else {
        request.Next_Attempt_At__c = null;
      }
      requestsToUpdate.add(request);

      if (request.Current_Attempt_Number__c != null) {
        String attemptKey =
          String.valueOf(request.Id) +
          ':' +
          String.valueOf(request.Current_Attempt_Number__c.intValue());
        Provisioning_Attempt__c attempt = attemptsByKey.get(attemptKey);
        if (attempt != null) {
          attempt.Status__c = 'Retryable_Failure';
          attempt.Completed_At__c = nowValue;
          attempt.Error_Code__c = 'PROCESSING_TIMEOUT';
          attempt.Error_Detail__c = request.Latest_Error_Detail__c;
          attemptsToUpdate.add(attempt);
        }
      }
    }
    if (!attemptsToUpdate.isEmpty()) {
      Database.update(attemptsToUpdate, true, AccessLevel.SYSTEM_MODE);
    }
    if (!requestsToUpdate.isEmpty()) {
      Database.update(requestsToUpdate, true, AccessLevel.SYSTEM_MODE);
    }

    List<Provisioning_Request__c> staleQueued = [
      SELECT Id, External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE
        Status__c = 'Queued'
        AND (Last_Dispatched_At__c = NULL
        OR Last_Dispatched_At__c <= :dispatchCutoff)
      WITH SYSTEM_MODE
      ORDER BY CreatedDate
      LIMIT 200
    ];
    toPublish.addAll(staleQueued);

    List<Provisioning_Request__c> dueRetries = [
      SELECT Id, External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE
        Status__c = 'Retryable_Failure'
        AND Next_Attempt_At__c <= :nowValue
        AND Attempt_Count__c < :settings.maxAttempts
        AND (Last_Dispatched_At__c = NULL
        OR Last_Dispatched_At__c <= :dispatchCutoff)
        AND Id NOT IN :staleRequestIds
      WITH SYSTEM_MODE
      ORDER BY Next_Attempt_At__c
      LIMIT 200
    ];
    toPublish.addAll(dueRetries);
    ProvisioningEventPublisher.publishRequests(toPublish);
  }
}
