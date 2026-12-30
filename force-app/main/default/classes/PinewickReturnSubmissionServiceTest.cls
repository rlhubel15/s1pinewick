@IsTest
private class PinewickReturnSubmissionServiceTest {
    @TestSetup
    static void createPrototypeBuyer() {
        String username = testUsername();
        User buyer = new User(
            Alias = 'rtproto',
            Email = 'returnprototype@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Return Prototype Test',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = UserInfo.getProfileId(),
            TimeZoneSidKey = 'America/Boise',
            Username = username
        );
        insert buyer;

        PermissionSet prototypeAccess = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'Return_Prototype_User'
            LIMIT 1
        ];
        insert new PermissionSetAssignment(AssigneeId = buyer.Id, PermissionSetId = prototypeAccess.Id);
    }

    @IsTest
    static void savesSubmissionAndReturnsSameReferenceForRetry() {
        User buyer = prototypeBuyer();
        System.runAs(buyer) {
            List<PinewickReturnPolicyService.LineInput> lines = new List<PinewickReturnPolicyService.LineInput>{
                requestLine('test-oms-line-a', 1, 'Other')
            };

            Test.startTest();
            PinewickReturnSubmissionService.SubmissionResult first = PinewickReturnSubmissionService.persistSimulation(
                UserInfo.getUserId(), lines, verifiedLines(lines), 'test-key-retry-1'
            );
            PinewickReturnSubmissionService.SubmissionResult retry = PinewickReturnSubmissionService.persistSimulation(
                UserInfo.getUserId(), lines, verifiedLines(lines), 'test-key-retry-1'
            );
            Test.stopTest();

            System.assertEquals('Simulated', first.status, 'The request must be saved as a simulation.');
            System.assertEquals(false, first.duplicate, 'The first call creates the demo request.');
            System.assertEquals(true, retry.duplicate, 'The retry must resolve to the stored request.');
            System.assertEquals(first.simulatedReference, retry.simulatedReference, 'Retries must return the same reference.');
            System.assertEquals(1, [SELECT COUNT() FROM Return_Submission__c WHERE Submission_Key__c = 'test-key-retry-1'], 'Only one demo request is persisted for a retry key.');
        }
    }

    @IsTest
    static void rejectsChangedPayloadForPreviouslyUsedKey() {
        User buyer = prototypeBuyer();
        System.runAs(buyer) {
            List<PinewickReturnPolicyService.LineInput> lines = new List<PinewickReturnPolicyService.LineInput>{
                requestLine('test-oms-line-a', 1, 'Other')
            };
            PinewickReturnSubmissionService.persistSimulation(
                UserInfo.getUserId(), lines, verifiedLines(lines), 'test-key-conflict-1'
            );
            lines[0].requestedQuantity = 2;

            Test.startTest();
            try {
                PinewickReturnSubmissionService.persistSimulation(
                    UserInfo.getUserId(), lines, verifiedLines(lines), 'test-key-conflict-1'
                );
                System.assert(false, 'A key cannot be reused for a changed payload.');
            } catch (AuraHandledException expected) {
                System.assertEquals(1, [SELECT COUNT() FROM Return_Submission__c WHERE Submission_Key__c = 'test-key-conflict-1'], 'A conflicting retry must not create a second demo record.');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void rejectsUnverifiedOrIneligibleLineBeforePersisting() {
        User buyer = prototypeBuyer();
        System.runAs(buyer) {
            List<PinewickReturnPolicyService.LineInput> lines = new List<PinewickReturnPolicyService.LineInput>{
                requestLine('test-oms-line-blocked', 1, 'Other')
            };
            PinewickReturnPolicyService.LineView blocked = new PinewickReturnPolicyService.LineView();
            blocked.lineKey = 'test-oms-line-blocked';
            blocked.eligible = false;
            blocked.route = 'RETURN';
            blocked.requestedQuantity = 1;

            Test.startTest();
            try {
                PinewickReturnSubmissionService.persistSimulation(
                    UserInfo.getUserId(), lines, new List<PinewickReturnPolicyService.LineView>{ blocked }, 'test-key-blocked-1'
                );
                System.assert(false, 'An ineligible OMS line must not be saved as a demo request.');
            } catch (AuraHandledException expected) {
                System.assertEquals(0, [SELECT COUNT() FROM Return_Submission__c WHERE Submission_Key__c = 'test-key-blocked-1'], 'Rejected requests must not persist.');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void submitRequiresAnOrderAndLines() {
        User buyer = prototypeBuyer();
        System.runAs(buyer) {
            Test.startTest();
            try {
                PinewickReturnSubmissionService.submit(null, new List<PinewickReturnPolicyService.LineInput>(), 'test-key-empty-1');
                System.assert(false, 'A submission requires an OMS order and at least one line.');
            } catch (AuraHandledException expected) {
                System.assertEquals(0, [SELECT COUNT() FROM Return_Submission__c WHERE Submission_Key__c = 'test-key-empty-1'], 'Invalid submissions do not persist.');
            }
            Test.stopTest();
        }
    }

    private static User prototypeBuyer() {
        String username = testUsername();
        return [SELECT Id FROM User WHERE Username = :username LIMIT 1];
    }

    private static String testUsername() {
        return 'returnprototype.' + UserInfo.getUserId() + '@example.invalid';
    }

    private static PinewickReturnPolicyService.LineInput requestLine(String lineKey, Decimal quantity, String reason) {
        PinewickReturnPolicyService.LineInput line = new PinewickReturnPolicyService.LineInput();
        line.lineKey = lineKey;
        line.requestedQuantity = quantity;
        line.reasonCode = reason;
        line.defective = false;
        line.openedSafetyGear = false;
        line.usedPowerTool = false;
        return line;
    }

    private static List<PinewickReturnPolicyService.LineView> verifiedLines(
        List<PinewickReturnPolicyService.LineInput> requests
    ) {
        List<PinewickReturnPolicyService.LineView> result = new List<PinewickReturnPolicyService.LineView>();
        for (PinewickReturnPolicyService.LineInput request : requests) {
            PinewickReturnPolicyService.LineView view = new PinewickReturnPolicyService.LineView();
            view.lineKey = request.lineKey;
            view.eligible = true;
            view.route = 'RETURN';
            view.requestedQuantity = request.requestedQuantity;
            result.add(view);
        }
        return result;
    }
}