@IsTest
private class ProvisioningWorkflowTest {
  private static final String CUSTOMER_KEY = 'customer-101';
  private static final String PRODUCT_CODE = 'PLAN-BASE';

  /**
   * Creates shared Account, Product, and PricebookEntry fixtures.
   */
  @TestSetup
  static void setupData() {
    Database.insert(
      new Account(
        Name = 'Provisioning Test Customer',
        Provisioning_Customer_Key__c = CUSTOMER_KEY
      ),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Product2 product = new Product2(
      Name = 'Base Plan',
      ProductCode = PRODUCT_CODE,
      IsActive = true
    );
    Database.insert(product, true, AccessLevel.SYSTEM_MODE);
    Database.insert(
      new PricebookEntry(
        Pricebook2Id = Test.getStandardPricebookId(),
        Product2Id = product.Id,
        UnitPrice = 100,
        IsActive = true
      ),
      true,
      AccessLevel.SYSTEM_MODE
    );
  }

  /**
   * Verifies a Closed Won transition creates one stable-key request.
   */
  @IsTest
  static void closesWonOpportunityOnceAndUsesBusinessKey() {
    Opportunity opportunity = createOpportunity('deal-single', 1);
    Test.setMock(HttpCalloutMock.class, new ProvisioningSuccessMock());

    Test.startTest();
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Test.stopTest();

    Provisioning_Request__c request = [
      SELECT Id, Status__c, External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE Opportunity__c = :opportunity.Id
      WITH SYSTEM_MODE
    ];
    System.assertEquals('Queued', request.Status__c);
    System.assertEquals(64, request.External_Idempotency_Key__c.length());
    System.assertNotEquals(
      String.valueOf(opportunity.Id),
      request.External_Idempotency_Key__c
    );

    Database.update(
      new Opportunity(Id = opportunity.Id, Name = 'Updated deal title'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Provisioning_Request__c
        WHERE Opportunity__c = :opportunity.Id
        WITH SYSTEM_MODE
      ]
    );
  }

  /**
   * Verifies bulk Opportunity updates create one request per eligible record.
   */
  @IsTest
  static void bulkCloseCreatesOneRequestPerEligibleOpportunity() {
    List<Opportunity> opportunities = new List<Opportunity>();
    Id standardPricebookId = Test.getStandardPricebookId();
    Id accountId = [
      SELECT Id
      FROM Account
      WHERE Name = 'Provisioning Test Customer'
    ]
    .Id;
    Id pricebookEntryId = [
      SELECT Id
      FROM PricebookEntry
      WHERE
        Product2.ProductCode = :PRODUCT_CODE
        AND Pricebook2Id = :standardPricebookId
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .Id;
    for (Integer index = 0; index < 200; index++) {
      opportunities.add(
        new Opportunity(
          Name = 'Bulk Opportunity ' + index,
          AccountId = accountId,
          StageName = 'Prospecting',
          CloseDate = Date.today().addDays(30),
          Pricebook2Id = standardPricebookId,
          Provisioning_Business_Key__c = 'bulk-deal-' + index,
          Commercial_Version__c = 1
        )
      );
    }
    Database.insert(opportunities, true, AccessLevel.SYSTEM_MODE);

    List<OpportunityLineItem> products = new List<OpportunityLineItem>();
    for (Opportunity opportunity : opportunities) {
      products.add(
        new OpportunityLineItem(
          OpportunityId = opportunity.Id,
          PricebookEntryId = pricebookEntryId,
          Quantity = 1,
          UnitPrice = 100
        )
      );
    }
    Database.insert(products, true, AccessLevel.SYSTEM_MODE);

    for (Opportunity opportunity : opportunities) {
      opportunity.StageName = 'Closed Won';
    }
    Database.update(opportunities, true, AccessLevel.SYSTEM_MODE);

    System.assertEquals(
      200,
      [SELECT COUNT() FROM Provisioning_Request__c WITH SYSTEM_MODE]
    );
  }

  /**
   * Verifies payload construction supports the configured 500-line limit.
   */
  @IsTest
  static void supportsFiveHundredLineItems() {
    Opportunity opportunity = createOpportunity('deal-500-lines', 0);
    Id standardPricebookId = Test.getStandardPricebookId();
    Id pricebookEntryId = [
      SELECT Id
      FROM PricebookEntry
      WHERE
        Product2.ProductCode = :PRODUCT_CODE
        AND Pricebook2Id = :standardPricebookId
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .Id;
    List<OpportunityLineItem> products = new List<OpportunityLineItem>();
    for (Integer index = 0; index < 500; index++) {
      products.add(
        new OpportunityLineItem(
          OpportunityId = opportunity.Id,
          PricebookEntryId = pricebookEntryId,
          Quantity = 1,
          UnitPrice = 100
        )
      );
    }
    Database.insert(products, true, AccessLevel.SYSTEM_MODE);

    Test.setMock(HttpCalloutMock.class, new ProvisioningSuccessMock());
    Test.startTest();
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Test.stopTest();

    Provisioning_Request__c request = [
      SELECT Id, Opportunity__c, External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE Opportunity__c = :opportunity.Id
      WITH SYSTEM_MODE
    ];
    ProvisioningPayload payload = ProvisioningPayloadBuilder.build(request);
    System.assertEquals(500, payload.products.size());
  }

  /**
   * Verifies the batch records a successful callout.
   */
  @IsTest
  static void batchRecordsSuccessfulCallout() {
    Opportunity opportunity = createOpportunity('deal-worker', 1);
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Provisioning_Request__c request = [
      SELECT Id, External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE Opportunity__c = :opportunity.Id
      WITH SYSTEM_MODE
    ];
    Test.setMock(HttpCalloutMock.class, new ProvisioningSuccessMock());

    Test.startTest();
    new ProvisioningBatch(new Set<Id>{ request.Id })
      .execute(null, new List<Provisioning_Request__c>{ request });
    Test.stopTest();

    Provisioning_Request__c completed = [
      SELECT Status__c, Attempt_Count__c, Payload_Hash__c
      FROM Provisioning_Request__c
      WHERE Id = :request.Id
      WITH SYSTEM_MODE
    ];
    System.assertEquals('Succeeded', completed.Status__c);
    System.assertEquals(1, completed.Attempt_Count__c);
    System.assertEquals(64, completed.Payload_Hash__c.length());
    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Provisioning_Attempt__c
        WHERE Provisioning_Request__c = :request.Id AND Status__c = 'Succeeded'
        WITH SYSTEM_MODE
      ]
    );
  }

  /**
   * Verifies callout exceptions become retryable attempts in the batch.
   */
  @IsTest
  static void batchRecordsCalloutExceptionAsRetryableFailure() {
    Opportunity opportunity = createOpportunity('deal-callout-exception', 1);
    Provisioning_Request__c request = new Provisioning_Request__c(
      Opportunity__c = opportunity.Id,
      Commercial_Version__c = 1,
      External_Idempotency_Key__c = ProvisioningKey.forOpportunity(opportunity),
      Status__c = 'Queued',
      Attempt_Count__c = 0
    );
    Database.insert(request, true, AccessLevel.SYSTEM_MODE);
    Test.setMock(HttpCalloutMock.class, new ProvisioningCalloutExceptionMock());

    new ProvisioningBatch(new Set<Id>{ request.Id })
      .execute(null, new List<Provisioning_Request__c>{ request });

    Provisioning_Request__c failed = [
      SELECT Status__c, Attempt_Count__c, Latest_Error_Code__c
      FROM Provisioning_Request__c
      WHERE Id = :request.Id
      WITH SYSTEM_MODE
    ];
    Provisioning_Attempt__c attempt = [
      SELECT Status__c, External_Response_Id__c, Error_Code__c
      FROM Provisioning_Attempt__c
      WHERE Provisioning_Request__c = :request.Id
      WITH SYSTEM_MODE
    ];
    System.assertEquals('Retryable_Failure', failed.Status__c);
    System.assertEquals(1, failed.Attempt_Count__c);
    System.assertEquals('CALLOUT_EXCEPTION', failed.Latest_Error_Code__c);
    System.assertEquals('Retryable_Failure', attempt.Status__c);
    System.assertEquals('callout-1', attempt.External_Response_Id__c);
    System.assertEquals('CALLOUT_EXCEPTION', attempt.Error_Code__c);
  }

  /**
   * Verifies duplicate dispatch events produce a distinct request-ID set.
   */
  @IsTest
  static void repeatedRequestEventsAreDeduplicated() {
    Opportunity opportunity = createOpportunity('deal-event', 1);
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Provisioning_Request__c request = [
      SELECT Id, External_Idempotency_Key__c
      FROM Provisioning_Request__c
      WHERE Opportunity__c = :opportunity.Id
      WITH SYSTEM_MODE
    ];
    Provisioning_Request_Dispatch__e eventRecord = new Provisioning_Request_Dispatch__e(
      Request_Record_Id__c = String.valueOf(request.Id),
      External_Idempotency_Key__c = request.External_Idempotency_Key__c
    );

    Set<Id> collected = ProvisioningRequestEventHandler.collectRequestIds(
      new List<Provisioning_Request_Dispatch__e>{ eventRecord, eventRecord }
    );
    System.assertEquals(1, collected.size());
    System.assert(collected.contains(request.Id));
  }

  /**
   * Verifies the dispatch subscriber starts the callout-capable batch directly.
   */
  @IsTest
  static void dispatchEventStartsCalloutBatch() {
    Opportunity opportunity = createOpportunity('deal-dispatch', 1);
    Provisioning_Request__c request = new Provisioning_Request__c(
      Opportunity__c = opportunity.Id,
      Commercial_Version__c = 1,
      External_Idempotency_Key__c = ProvisioningKey.forOpportunity(opportunity),
      Status__c = 'Queued',
      Attempt_Count__c = 0
    );
    Database.insert(request, true, AccessLevel.SYSTEM_MODE);
    Test.setMock(HttpCalloutMock.class, new ProvisioningSuccessMock());

    Test.startTest();
    Database.SaveResult publishResult = EventBus.publish(
      new Provisioning_Request_Dispatch__e(
        Request_Record_Id__c = String.valueOf(request.Id),
        External_Idempotency_Key__c = request.External_Idempotency_Key__c
      )
    );
    Test.getEventBus().deliver();
    Test.stopTest();

    System.assert(publishResult.isSuccess());
    System.assertEquals(
      'Succeeded',
      [
        SELECT Status__c
        FROM Provisioning_Request__c
        WHERE Id = :request.Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Provisioning_Attempt__c
        WHERE Provisioning_Request__c = :request.Id AND Status__c = 'Succeeded'
        WITH SYSTEM_MODE
      ]
    );
  }

  /**
   * Verifies a published response event is applied by its platform-event trigger.
   */
  @IsTest
  static void responsePlatformEventInvokesSubscriber() {
    Provisioning_Request__c request = createProcessingRequest(1);
    Test.startTest();
    Database.SaveResult publishResult = EventBus.publish(
      new Provisioning_Response__e(
        External_Idempotency_Key__c = request.External_Idempotency_Key__c,
        Attempt_Number__c = 1,
        External_Response_Id__c = 'response-event-success',
        Outcome__c = ProvisioningGatewayResult.SUCCEEDED
      )
    );
    Test.getEventBus().deliver();
    Test.stopTest();

    System.assert(publishResult.isSuccess());
    System.assertEquals(
      'Succeeded',
      [
        SELECT Status__c
        FROM Provisioning_Request__c
        WHERE Id = :request.Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
  }

  /**
   * Verifies duplicate and stale responses cannot regress request state.
   */
  @IsTest
  static void oldDuplicateAndOutOfOrderResponsesDoNotRegressState() {
    Provisioning_Request__c request = createProcessingRequest(2);
    List<Provisioning_Attempt__c> attempts = [
      SELECT Id, Attempt_Number__c
      FROM Provisioning_Attempt__c
      WHERE Provisioning_Request__c = :request.Id
      WITH SYSTEM_MODE
      ORDER BY Attempt_Number__c
    ];

    ProvisioningResponseEnvelope oldFailure = response(
      request.External_Idempotency_Key__c,
      1,
      'response-old',
      ProvisioningGatewayResult.RETRYABLE_FAILURE
    );
    ProvisioningResponseService.apply(oldFailure);
    System.assertEquals(
      'Processing',
      [
        SELECT Status__c
        FROM Provisioning_Request__c
        WHERE Id = :request.Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );

    ProvisioningResponseEnvelope success = response(
      request.External_Idempotency_Key__c,
      2,
      'response-success',
      ProvisioningGatewayResult.SUCCEEDED
    );
    ProvisioningResponseService.apply(success);
    ProvisioningResponseService.apply(
      response(
        request.External_Idempotency_Key__c,
        1,
        'response-late-failure',
        ProvisioningGatewayResult.PERMANENT_FAILURE
      )
    );
    ProvisioningResponseService.apply(success);

    System.assertEquals(
      'Succeeded',
      [
        SELECT Status__c
        FROM Provisioning_Request__c
        WHERE Id = :request.Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
    System.assertEquals(
      'Succeeded',
      [
        SELECT Status__c
        FROM Provisioning_Attempt__c
        WHERE Id = :attempts[1].Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
  }

  /**
   * Verifies retryable and permanent service outcomes update request state.
   */
  @IsTest
  static void classifiesRetryableAndPermanentResponses() {
    Provisioning_Request__c retryableRequest = createProcessingRequest(1);
    ProvisioningResponseService.apply(
      response(
        retryableRequest.External_Idempotency_Key__c,
        1,
        'temporary-1',
        ProvisioningGatewayResult.RETRYABLE_FAILURE
      )
    );
    Provisioning_Request__c retryable = [
      SELECT Status__c, Next_Attempt_At__c
      FROM Provisioning_Request__c
      WHERE Id = :retryableRequest.Id
      WITH SYSTEM_MODE
    ];
    System.assertEquals('Retryable_Failure', retryable.Status__c);
    System.assertNotEquals(null, retryable.Next_Attempt_At__c);

    Provisioning_Request__c permanentRequest = createProcessingRequest(1);
    ProvisioningResponseService.apply(
      response(
        permanentRequest.External_Idempotency_Key__c,
        1,
        'reject-1',
        ProvisioningGatewayResult.PERMANENT_FAILURE
      )
    );
    System.assertEquals(
      'Permanent_Failure',
      [
        SELECT Status__c
        FROM Provisioning_Request__c
        WHERE Id = :permanentRequest.Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
  }

  /**
   * Verifies retry is denied without the required custom permission.
   */
  @IsTest
  static void unauthorizedUserCannotRetry() {
    User user = createStandardUser();
    System.runAs(user) {
      Boolean wasDenied = false;
      try {
        ProvisioningController.retryProvisioning(null);
      } catch (AuraHandledException caughtError) {
        wasDenied = true;
      }
      System.assert(wasDenied, 'Retry should require the custom permission.');
    }
  }

  /**
   * Verifies status lookup reports an Opportunity without a provisioning request.
   */
  @IsTest
  static void statusViewReportsNotRequested() {
    Opportunity opportunity = createOpportunity('deal-status', 0);

    ProvisioningController.StatusView view = ProvisioningController.getStatus(
      opportunity.Id
    );

    System.assertEquals('Not Requested', view.status);
    System.assertEquals(0, view.attemptCount);
    System.assertEquals(false, view.canRetry);
  }

  /**
   * Verifies stale processing work is marked retryable by the scheduler.
   */
  @IsTest
  static void schedulerRecoversStaleProcessingRequest() {
    Provisioning_Request__c request = createProcessingRequest(1);
    request.Last_Attempt_At__c = System.now().addHours(-1);
    Database.update(request, true, AccessLevel.SYSTEM_MODE);

    Test.startTest();
    new ProvisioningRetryScheduler().execute(null);
    Test.stopTest();

    Provisioning_Request__c recovered = [
      SELECT Status__c, Next_Attempt_At__c, Latest_Error_Code__c
      FROM Provisioning_Request__c
      WHERE Id = :request.Id
      WITH SYSTEM_MODE
    ];
    System.assertEquals('Retryable_Failure', recovered.Status__c);
    System.assertNotEquals(null, recovered.Next_Attempt_At__c);
    System.assertEquals('PROCESSING_TIMEOUT', recovered.Latest_Error_Code__c);
  }

  /**
   * Verifies invalid product data becomes a permanent data-quality failure.
   */
  @IsTest
  static void batchRejectsRequestWithoutProducts() {
    Opportunity opportunity = createOpportunity('deal-no-products', 0);
    Provisioning_Request__c request = new Provisioning_Request__c(
      Opportunity__c = opportunity.Id,
      Commercial_Version__c = 1,
      External_Idempotency_Key__c = ProvisioningKey.forOpportunity(opportunity),
      Status__c = 'Queued',
      Attempt_Count__c = 0
    );
    Database.insert(request, true, AccessLevel.SYSTEM_MODE);

    Test.startTest();
    new ProvisioningBatch(new Set<Id>{ request.Id })
      .execute(null, new List<Provisioning_Request__c>{ request });
    Test.stopTest();

    Provisioning_Request__c failedRequest = [
      SELECT Status__c, Latest_Error_Code__c
      FROM Provisioning_Request__c
      WHERE Id = :request.Id
      WITH SYSTEM_MODE
    ];
    System.assertEquals('Permanent_Failure', failedRequest.Status__c);
    System.assertEquals('DATA_QUALITY', failedRequest.Latest_Error_Code__c);
  }

  /**
   * Verifies the backfill batch sends eligible Opportunities through the service.
   */
  @IsTest
  static void backfillBatchProcessesClosedWonOpportunity() {
    Opportunity opportunity = createOpportunity('deal-backfill', 1);
    Test.setMock(HttpCalloutMock.class, new ProvisioningSuccessMock());
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    ProvisioningBackfillBatch batch = new ProvisioningBackfillBatch();

    Test.startTest();
    batch.start(null);
    batch.execute(null, new List<Opportunity>{ opportunity });
    batch.finish(null);
    Test.stopTest();

    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Provisioning_Request__c
        WHERE Opportunity__c = :opportunity.Id
        WITH SYSTEM_MODE
      ]
    );
  }

  /**
   * Verifies products cannot change while their Opportunity is Closed Won.
   */
  @IsTest
  static void preventsProductChangesAfterCloseWon() {
    Opportunity opportunity = createOpportunity('deal-frozen', 1);
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Id standardPricebookId = Test.getStandardPricebookId();
    Id pricebookEntryId = [
      SELECT Id
      FROM PricebookEntry
      WHERE
        Product2.ProductCode = :PRODUCT_CODE
        AND Pricebook2Id = :standardPricebookId
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .Id;

    try {
      Database.insert(
        new OpportunityLineItem(
          OpportunityId = opportunity.Id,
          PricebookEntryId = pricebookEntryId,
          Quantity = 1,
          UnitPrice = 100
        ),
        true,
        AccessLevel.SYSTEM_MODE
      );
      System.assert(false, 'Closed Won product lines must be immutable.');
    } catch (DmlException caughtError) {
      System.assert(
        caughtError.getMessage().contains('Reopen the Opportunity')
      );
    }
  }

  /**
   * Verifies Account customer keys cannot change after provisioning begins.
   */
  @IsTest
  static void preventsCustomerKeyChangesAfterCloseWon() {
    Opportunity opportunity = createOpportunity('deal-account-key', 1);
    Database.update(
      new Opportunity(Id = opportunity.Id, StageName = 'Closed Won'),
      true,
      AccessLevel.SYSTEM_MODE
    );
    Account account = [
      SELECT Id
      FROM Account
      WHERE Name = 'Provisioning Test Customer'
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    account.Provisioning_Customer_Key__c = 'changed-customer-key';

    try {
      Database.update(account, true, AccessLevel.SYSTEM_MODE);
      System.assert(
        false,
        'The external customer key must remain stable after provisioning eligibility.'
      );
    } catch (DmlException caughtError) {
      System.assert(caughtError.getMessage().contains('cannot change'));
    }
  }

  /**
   * Creates an Opportunity and the requested number of test line items.
   *
   * @param businessKey Unique business key for the Opportunity.
   * @param lineCount Number of product lines to create.
   * @return Persisted test Opportunity.
   */
  private static Opportunity createOpportunity(
    String businessKey,
    Integer lineCount
  ) {
    Id standardPricebookId = Test.getStandardPricebookId();
    Account account = [
      SELECT Id
      FROM Account
      WHERE Name = 'Provisioning Test Customer'
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    Opportunity opportunity = new Opportunity(
      Name = businessKey,
      AccountId = account.Id,
      StageName = 'Prospecting',
      CloseDate = Date.today().addDays(30),
      Pricebook2Id = standardPricebookId,
      Provisioning_Business_Key__c = businessKey,
      Commercial_Version__c = 1
    );
    Database.insert(opportunity, true, AccessLevel.SYSTEM_MODE);
    if (lineCount > 0) {
      Id pricebookEntryId = [
        SELECT Id
        FROM PricebookEntry
        WHERE
          Product2.ProductCode = :PRODUCT_CODE
          AND Pricebook2Id = :standardPricebookId
        WITH SYSTEM_MODE
        LIMIT 1
      ]
      .Id;
      List<OpportunityLineItem> products = new List<OpportunityLineItem>();
      for (Integer index = 0; index < lineCount; index++) {
        products.add(
          new OpportunityLineItem(
            OpportunityId = opportunity.Id,
            PricebookEntryId = pricebookEntryId,
            Quantity = 1,
            UnitPrice = 100
          )
        );
      }
      Database.insert(products, true, AccessLevel.SYSTEM_MODE);
    }
    return opportunity;
  }

  /**
   * Creates a processing request and matching processing attempts.
   *
   * @param attemptCount Number of attempts to create.
   * @return Persisted processing request.
   */
  private static Provisioning_Request__c createProcessingRequest(
    Integer attemptCount
  ) {
    Opportunity opportunity = createOpportunity(
      'processing-' + String.valueOf(Crypto.getRandomInteger()),
      0
    );
    Provisioning_Request__c request = new Provisioning_Request__c(
      Opportunity__c = opportunity.Id,
      Commercial_Version__c = 1,
      External_Idempotency_Key__c = ProvisioningKey.forOpportunity(opportunity),
      Status__c = 'Processing',
      Attempt_Count__c = attemptCount,
      Current_Attempt_Number__c = attemptCount,
      Last_Attempt_At__c = System.now()
    );
    Database.insert(request, true, AccessLevel.SYSTEM_MODE);

    List<Provisioning_Attempt__c> attempts = new List<Provisioning_Attempt__c>();
    for (
      Integer attemptIndex = 1; attemptIndex <= attemptCount; attemptIndex++
    ) {
      attempts.add(
        new Provisioning_Attempt__c(
          Provisioning_Request__c = request.Id,
          Attempt_Number__c = attemptIndex,
          Status__c = 'Processing',
          Started_At__c = System.now()
        )
      );
    }
    Database.insert(attempts, true, AccessLevel.SYSTEM_MODE);
    return request;
  }

  /**
   * Builds a response envelope for response-service tests.
   *
   * @param key Request idempotency key.
   * @param attemptNumber Attempt number.
   * @param responseId External response ID.
   * @param outcome Gateway outcome.
   * @return Test response envelope.
   */
  private static ProvisioningResponseEnvelope response(
    String key,
    Integer attemptNumber,
    String responseId,
    String outcome
  ) {
    ProvisioningResponseEnvelope envelope = new ProvisioningResponseEnvelope();
    envelope.idempotencyKey = key;
    envelope.attemptNumber = attemptNumber;
    envelope.externalResponseId = responseId;
    envelope.outcome = outcome;
    envelope.errorCode = outcome == ProvisioningGatewayResult.SUCCEEDED
      ? null
      : 'TEST_ERROR';
    envelope.errorDetail = outcome == ProvisioningGatewayResult.SUCCEEDED
      ? null
      : 'Simulated response';
    return envelope;
  }

  /**
   * Creates an active standard user without the retry permission.
   *
   * @return Persisted test user.
   */
  private static User createStandardUser() {
    Profile profile = [
      SELECT Id
      FROM Profile
      WHERE UserType = 'Standard'
      LIMIT 1
    ];
    String uniqueSuffix = String.valueOf(Crypto.getRandomInteger());
    User user = new User(
      Alias = 'testusr',
      Email = 'provisioning-' + uniqueSuffix + '@example.test',
      EmailEncodingKey = 'UTF-8',
      LastName = 'Unauthorized',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      TimeZoneSidKey = 'America/Los_Angeles',
      ProfileId = profile.Id,
      Username = 'provisioning-' + uniqueSuffix + '@example.test'
    );
    Database.insert(user, true, AccessLevel.SYSTEM_MODE);
    return user;
  }

  private class ProvisioningSuccessMock implements HttpCalloutMock {
    /**
     * Returns the successful mock response used by worker tests.
     *
     * @param request Outbound request issued by the callout job.
     * @return Mock successful service response.
     */
    public HttpResponse respond(HttpRequest request) {
      HttpResponse response = new HttpResponse();
      response.setStatusCode(200);
      response.setBody('{"outcome":"success","responseId":"worker-response"}');
      return response;
    }
  }

  private class ProvisioningCalloutExceptionMock implements HttpCalloutMock {
    /**
     * Simulates a failure while Salesforce resolves callout authentication.
     *
     * @param request Outbound request issued by the batch.
     * @return Not reached.
     */
    public HttpResponse respond(HttpRequest request) {
      throw new CalloutException('Credential resolution failed.');
    }
  }
}
