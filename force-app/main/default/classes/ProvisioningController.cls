public with sharing class ProvisioningController {
  /**
   * Returns provisioning status and retry eligibility for an Opportunity.
   *
   * @param opportunityId Opportunity to inspect.
   * @return Status and latest retry information visible to the caller.
   */
  @AuraEnabled(cacheable=true)
  public static StatusView getStatus(Id opportunityId) {
    requireOpportunityReadAccess();
    Opportunity opportunity = findOpportunity(opportunityId);

    StatusView view = new StatusView();
    view.status = 'Not Requested';
    view.attemptCount = 0;
    view.canRetry = false;
    if (
      String.isBlank(opportunity.Provisioning_Business_Key__c) ||
      opportunity.Commercial_Version__c == null
    ) {
      return view;
    }

    String idempotencyKey = ProvisioningKey.forOpportunity(opportunity);
    List<Provisioning_Request__c> requests = [
      SELECT
        Id,
        Status__c,
        External_Idempotency_Key__c,
        Attempt_Count__c,
        Last_Attempt_At__c,
        Next_Attempt_At__c,
        Latest_Error_Code__c,
        Latest_Error_Detail__c
      FROM Provisioning_Request__c
      WHERE External_Idempotency_Key__c = :idempotencyKey
      WITH USER_MODE
      LIMIT 1
    ];
    if (requests.isEmpty()) {
      return view;
    }

    Provisioning_Request__c request = requests[0];
    view.status = request.Status__c.replace('_', ' ');
    view.correlationKey = request.External_Idempotency_Key__c;
    view.attemptCount = request.Attempt_Count__c == null
      ? 0
      : request.Attempt_Count__c.intValue();
    view.lastAttempt = request.Last_Attempt_At__c;
    view.latestErrorCode = request.Latest_Error_Code__c;
    view.latestError = request.Latest_Error_Detail__c;
    ProvisioningSettings settings = ProvisioningSettings.load();
    view.canRetry =
      request.Status__c == 'Retryable_Failure' &&
      view.attemptCount < settings.maxAttempts &&
      FeatureManagement.checkPermission('Retry_Provisioning');
    return view;
  }

  /**
   * Queues an eligible retry for the Opportunity's current commercial version.
   *
   * @param opportunityId Opportunity whose request should be retried.
   * @throws AuraHandledException If access is denied or no eligible request exists.
   */
  @AuraEnabled
  public static void retryProvisioning(Id opportunityId) {
    if (!FeatureManagement.checkPermission('Retry_Provisioning')) {
      throw new AuraHandledException(
        'You are not authorized to retry provisioning.'
      );
    }
    requireOpportunityReadAccess();
    Opportunity opportunity = findOpportunity(opportunityId);
    if (
      String.isBlank(opportunity.Provisioning_Business_Key__c) ||
      opportunity.Commercial_Version__c == null
    ) {
      throw new AuraHandledException(
        'This Opportunity does not have a provisioning identity.'
      );
    }

    String idempotencyKey = ProvisioningKey.forOpportunity(opportunity);
    List<Provisioning_Request__c> requests = [
      SELECT
        Id,
        Status__c,
        Attempt_Count__c,
        Next_Attempt_At__c,
        External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE External_Idempotency_Key__c = :idempotencyKey
      WITH USER_MODE
      LIMIT 1
    ];
    if (requests.isEmpty()) {
      throw new AuraHandledException(
        'No provisioning request exists for this commercial version.'
      );
    }

    Provisioning_Request__c request = requests[0];
    ProvisioningSettings settings = ProvisioningSettings.load();
    Integer attemptCount = request.Attempt_Count__c == null
      ? 0
      : request.Attempt_Count__c.intValue();
    if (
      request.Status__c != 'Retryable_Failure' ||
      attemptCount >= settings.maxAttempts
    ) {
      throw new AuraHandledException(
        'This provisioning request is not eligible for retry.'
      );
    }

    request.Status__c = 'Queued';
    request.Next_Attempt_At__c = null;
    Database.update(request, true, AccessLevel.SYSTEM_MODE);
    ProvisioningEventPublisher.publishRequests(
      new List<Provisioning_Request__c>{ request }
    );
  }

  /**
   * Loads an Opportunity visible to the current user.
   *
   * @param opportunityId Opportunity record ID.
   * @return Opportunity identity fields required by the controller.
   * @throws AuraHandledException If the ID is null or the record is unavailable.
   */
  private static Opportunity findOpportunity(Id opportunityId) {
    if (opportunityId == null) {
      throw new AuraHandledException('An Opportunity record is required.');
    }
    List<Opportunity> opportunities = [
      SELECT Id, Provisioning_Business_Key__c, Commercial_Version__c
      FROM Opportunity
      WHERE Id = :opportunityId
      WITH USER_MODE
      LIMIT 1
    ];
    if (opportunities.isEmpty()) {
      throw new AuraHandledException('The Opportunity is unavailable.');
    }
    return opportunities[0];
  }

  /**
   * Ensures the caller can read the Opportunity fields used for provisioning.
   *
   * @throws AuraHandledException If object or field access is missing.
   */
  private static void requireOpportunityReadAccess() {
    if (
      !Schema.sObjectType.Opportunity.isAccessible() ||
      !Schema.sObjectType.Opportunity.fields.Provisioning_Business_Key__c.isAccessible() ||
      !Schema.sObjectType.Opportunity.fields.Commercial_Version__c.isAccessible()
    ) {
      throw new AuraHandledException(
        'You do not have access to provisioning details.'
      );
    }
  }

  public class StatusView {
    @AuraEnabled
    public String status { get; set; }
    @AuraEnabled
    public String correlationKey { get; set; }
    @AuraEnabled
    public Datetime lastAttempt { get; set; }
    @AuraEnabled
    public String latestErrorCode { get; set; }
    @AuraEnabled
    public String latestError { get; set; }
    @AuraEnabled
    public Integer attemptCount { get; set; }
    @AuraEnabled
    public Boolean canRetry { get; set; }
  }
}
