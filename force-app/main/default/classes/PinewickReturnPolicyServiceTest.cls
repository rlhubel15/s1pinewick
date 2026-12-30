@IsTest
private class PinewickReturnPolicyServiceTest {
    @IsTest
    static void evaluatesStandardWindowBoundaryAndExpiry() {
        List<PinewickReturnPolicyService.PolicyLine> facts = new List<PinewickReturnPolicyService.PolicyLine>{
            policyLine('oms-line-a', 30, 'FST'),
            policyLine('oms-line-b', 31, 'FST')
        };

        List<PinewickReturnPolicyService.LineDecision> decisions = PinewickReturnPolicyService.evaluatePolicy(facts);

        System.assertEquals(2, decisions.size(), 'Each OMS line must receive its own decision.');
        System.assertEquals('oms-line-a', decisions[0].lineKey, 'OMS line identity must be preserved.');
        System.assertEquals(true, decisions[0].eligible, 'Day 30 remains inside the standard window.');
        System.assertEquals('WINDOW_EXPIRED', decisions[1].decisionCode, 'Day 31 is outside the standard window.');
    }

    @IsTest
    static void evaluatesBlanketReleaseWindowBoundary() {
        PinewickReturnPolicyService.PolicyLine inside = policyLine('blanket-90', 90, 'FST');
        inside.blanketRelease = true;
        inside.blanketCustomer = true;
        PinewickReturnPolicyService.PolicyLine outside = policyLine('blanket-91', 91, 'FST');
        outside.blanketRelease = true;
        outside.blanketCustomer = true;
        PinewickReturnPolicyService.PolicyLine nonBlanketCustomer = policyLine('standard-40', 40, 'FST');
        nonBlanketCustomer.blanketRelease = true;

        List<PinewickReturnPolicyService.LineDecision> decisions = PinewickReturnPolicyService.evaluatePolicy(
            new List<PinewickReturnPolicyService.PolicyLine>{ inside, outside, nonBlanketCustomer }
        );

        System.assertEquals(true, decisions[0].eligible, 'A qualifying blanket customer can return through day 90.');
        System.assertEquals('WINDOW_EXPIRED', decisions[1].decisionCode, 'Day 91 is outside the blanket-release window.');
        System.assertEquals('WINDOW_EXPIRED', decisions[2].decisionCode, 'A non-blanket customer stays within the 30-day standard window.');
    }

    @IsTest
    static void blocksCutLengthAndSpecialOrderAsSeparateOmsLines() {
        List<PinewickReturnPolicyService.LineDecision> decisions = PinewickReturnPolicyService.evaluatePolicy(
            new List<PinewickReturnPolicyService.PolicyLine>{
                policyLine('same-product-line-one', 2, 'CTL'),
                policyLine('same-product-line-two', 2, 'SPO')
            }
        );

        System.assertEquals(false, decisions[0].eligible, 'Cut-to-length must not be returnable.');
        System.assertEquals(false, decisions[1].eligible, 'Special-order goods must not be returnable.');
        System.assertNotEquals(decisions[0].lineKey, decisions[1].lineKey, 'Separate OMS lines remain independent.');
    }

    @IsTest
    static void routesBuyerReportedConditionsAndHazmat() {
        PinewickReturnPolicyService.PolicyLine defective = policyLine('defective-line', 4, 'PWR');
        defective.defective = true;
        PinewickReturnPolicyService.PolicyLine openedGear = policyLine('opened-gear-line', 4, 'SAF');
        openedGear.openedSafetyGear = true;
        PinewickReturnPolicyService.PolicyLine usedTool = policyLine('used-tool-line', 4, 'PWR');
        usedTool.usedPowerTool = true;
        PinewickReturnPolicyService.PolicyLine chemical = policyLine('hazmat-line', 4, 'CHM');
        chemical.hazmat = true;

        List<PinewickReturnPolicyService.LineDecision> decisions = PinewickReturnPolicyService.evaluatePolicy(
            new List<PinewickReturnPolicyService.PolicyLine>{ defective, openedGear, usedTool, chemical }
        );

        System.assertEquals('WARRANTY', decisions[0].route, 'Buyer-reported defects must use the warranty route.');
        System.assertEquals('WARRANTY', decisions[1].route, 'Buyer-reported opened safety gear must use the warranty route.');
        System.assertEquals('WARRANTY', decisions[2].route, 'Buyer-reported used power tools must use the warranty route.');
        System.assertEquals(true, decisions[3].eligible, 'Hazmat can still be return-eligible.');
        System.assertEquals(true, decisions[3].branchDropoffOnly, 'Hazmat must use branch drop-off.');
    }

    @IsTest
    static void mapsPersistedOmsFieldsAndKeepsBuyerFactsSeparate() {
        OrderItemSummary item = new OrderItemSummary(
            Ship_Date__c = Date.today().addDays(-30),
            ERP_Line_Number__c = 'ERP-001',
            Category_Code__c = 'FST'
        );
        PinewickReturnPolicyService.LineInput buyerInput = new PinewickReturnPolicyService.LineInput();
        buyerInput.requestedQuantity = 2;
        buyerInput.reasonCode = 'Other';
        buyerInput.defective = false;
        buyerInput.openedSafetyGear = false;
        buyerInput.usedPowerTool = false;

        PinewickReturnPolicyService.LineView view = PinewickReturnPolicyService.mapOmsLine(
            'oms-item-summary-id', item, 'Industrial fittings', false, true, true, buyerInput, Date.today(), 4
        );

        System.assertEquals('oms-item-summary-id', view.lineKey, 'The OrderItemSummary id, not SKU, is the line identity.');
        System.assertEquals('ERP-001', view.lineNumber, 'The ERP line number is retained for display and traceability.');
        System.assertEquals(2, view.requestedQuantity, 'Buyer-selected quantity is carried separately from policy facts.');
        System.assertEquals(true, view.eligible, 'Persisted shipment/category/account facts determine eligibility.');
        System.assertEquals(90, view.maxReturnDays, 'A qualifying blanket release uses the configured 90-day window.');
    }

    @IsTest
    static void handlesMissingShipmentDateAndInvalidQuantity() {
        PinewickReturnPolicyService.PolicyLine missingDate = policyLine('missing-date', 1, 'FST');
        missingDate.shipDate = null;
        PinewickReturnPolicyService.PolicyLine invalidQuantity = policyLine('bad-quantity', 1, 'FST');
        invalidQuantity.requestedQuantity = 6;
        invalidQuantity.quantityAvailable = 5;

        List<PinewickReturnPolicyService.LineDecision> decisions = PinewickReturnPolicyService.evaluatePolicy(
            new List<PinewickReturnPolicyService.PolicyLine>{ missingDate, invalidQuantity }
        );

        System.assertEquals('SHIPMENT_DATE_REQUIRED', decisions[0].decisionCode, 'Missing shipment dates fail closed.');
        System.assertEquals('QUANTITY_INVALID', decisions[1].decisionCode, 'Requested quantity cannot exceed OMS availability.');
    }

    @IsTest
    static void readsOrderOptionsAndReturnsEmptyForUnseededOmsOrders() {
        User buyer = createPrototypeBuyer();
        System.runAs(buyer) {
            Test.startTest();
            List<PinewickReturnPolicyService.OrderOption> orders = PinewickReturnPolicyService.getOrders();
            List<PinewickReturnPolicyService.LineView> nullOrderLines = PinewickReturnPolicyService.getOrderLines(null);
            List<PinewickReturnPolicyService.LineView> queriedLines = PinewickReturnPolicyService.getOrderLines(buyer.Id);

            PinewickReturnPolicyService.LineInput input = new PinewickReturnPolicyService.LineInput();
            input.lineKey = String.valueOf(buyer.Id);
            input.requestedQuantity = 1;
            input.reasonCode = 'Other';
            List<PinewickReturnPolicyService.LineView> recheckedLines =
                PinewickReturnPolicyService.recheckOrderLines(buyer.Id, new List<PinewickReturnPolicyService.LineInput>{ input });
            Test.stopTest();

            System.assertEquals(0, orders.size(), 'No OMS order summaries are seeded in this test.');
            System.assertEquals(0, nullOrderLines.size(), 'A missing order id returns an empty line list.');
            System.assertEquals(0, queriedLines.size(), 'An order without matching summary lines returns an empty list.');
            System.assertEquals(0, recheckedLines.size(), 'Rechecking an order without summary lines returns an empty list.');

            try {
                PinewickReturnPolicyService.recheckOrderLines(
                    buyer.Id,
                    new List<PinewickReturnPolicyService.LineInput>{ null }
                );
                System.assert(false, 'Null buyer line inputs must be rejected.');
            } catch (AuraHandledException expected) {
                System.assertNotEquals(null, expected, 'The invalid line input must be rejected.');
            }
        }
    }

    private static User createPrototypeBuyer() {
        User buyer = new User(
            Alias = 'rtpolicy',
            Email = 'returnpolicy@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Return Policy Test',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = UserInfo.getProfileId(),
            TimeZoneSidKey = 'America/Boise',
            Username = 'returnpolicy.' + UserInfo.getUserId() + '@example.invalid'
        );
        insert buyer;
        PermissionSet prototypeAccess = [
            SELECT Id FROM PermissionSet WHERE Name = 'Return_Prototype_User' LIMIT 1
        ];
        insert new PermissionSetAssignment(AssigneeId = buyer.Id, PermissionSetId = prototypeAccess.Id);
        return buyer;
    }

    private static PinewickReturnPolicyService.PolicyLine policyLine(String key, Integer daysAgo, String category) {
        PinewickReturnPolicyService.PolicyLine facts = new PinewickReturnPolicyService.PolicyLine();
        facts.lineKey = key;
        facts.shipDate = Date.today().addDays(-daysAgo);
        facts.categoryCode = category;
        facts.blanketRelease = false;
        facts.blanketCustomer = false;
        facts.hazmat = false;
        facts.defective = false;
        facts.openedSafetyGear = false;
        facts.usedPowerTool = false;
        facts.quantityAvailable = 4;
        facts.requestedQuantity = 1;
        facts.reasonCode = 'Other';
        return facts;
    }
}