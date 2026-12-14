public without sharing class ProvisioningEventPublisher {
  /**
   * Publishes dispatch events and records successful dispatch timestamps.
   *
   * @param requests Persisted provisioning requests to dispatch.
   */
  public static void publishRequests(List<Provisioning_Request__c> requests) {
    if (requests.isEmpty()) {
      return;
    }
    List<Provisioning_Request_Dispatch__e> events = new List<Provisioning_Request_Dispatch__e>();
    for (Provisioning_Request__c request : requests) {
      events.add(
        new Provisioning_Request_Dispatch__e(
          Request_Record_Id__c = String.valueOf(request.Id),
          External_Idempotency_Key__c = request.External_Idempotency_Key__c
        )
      );
    }
    List<Database.SaveResult> results = EventBus.publish(events);
    List<Provisioning_Request__c> dispatched = new List<Provisioning_Request__c>();
    for (Integer index = 0; index < results.size(); index++) {
      if (results[index].isSuccess()) {
        dispatched.add(
          new Provisioning_Request__c(
            Id = requests[index].Id,
            Last_Dispatched_At__c = System.now()
          )
        );
      } else {
        for (Database.Error error : results[index].getErrors()) {
          System.debug(
            LoggingLevel.ERROR,
            'Provisioning request event publish failed for ' +
              requests[index].External_Idempotency_Key__c +
              ': ' +
              error.getMessage()
          );
        }
      }
    }
    if (!dispatched.isEmpty()) {
      Database.SaveResult[] updateResults = Database.update(
        dispatched,
        false,
        AccessLevel.SYSTEM_MODE
      );
      for (Integer index = 0; index < updateResults.size(); index++) {
        if (!updateResults[index].isSuccess()) {
          for (Database.Error error : updateResults[index].getErrors()) {
            System.debug(
              LoggingLevel.ERROR,
              'Unable to record provisioning dispatch time for ' +
                dispatched[index].Id +
                ': ' +
                error.getMessage()
            );
          }
        }
      }
    }
  }
}
