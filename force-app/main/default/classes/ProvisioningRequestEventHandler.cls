public without sharing class ProvisioningRequestEventHandler {
  /**
   * Starts one-record batch scopes for the distinct event request IDs.
   *
   * @param events Provisioning dispatch events to handle.
   */
  public static void handle(List<Provisioning_Request_Dispatch__e> events) {
    Set<Id> requestIds = collectRequestIds(events);
    if (!requestIds.isEmpty()) {
      Database.executeBatch(new ProvisioningBatch(requestIds), 1);
    }
  }

  /**
   * Parses valid request IDs and removes duplicates from dispatch events.
   *
   * @param events Provisioning dispatch events to parse.
   * @return Distinct valid request IDs.
   */
  @TestVisible
  private static Set<Id> collectRequestIds(
    List<Provisioning_Request_Dispatch__e> events
  ) {
    Set<Id> requestIds = new Set<Id>();
    for (Provisioning_Request_Dispatch__e eventRecord : events) {
      if (String.isBlank(eventRecord.Request_Record_Id__c)) {
        continue;
      }
      try {
        requestIds.add(Id.valueOf(eventRecord.Request_Record_Id__c));
      } catch (TypeException caughtError) {
        System.debug(
          LoggingLevel.ERROR,
          'Provisioning request event contained an invalid request reference.'
        );
      }
    }
    return requestIds;
  }
}
