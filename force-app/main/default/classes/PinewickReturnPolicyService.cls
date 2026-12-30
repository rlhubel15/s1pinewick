public with sharing class PinewickReturnPolicyService {
    public class OrderOption {
        @AuraEnabled public Id orderSummaryId { get; set; }
        @AuraEnabled public String orderNumber { get; set; }
    }

    public class LineInput {
        @AuraEnabled public String lineKey { get; set; }
        @AuraEnabled public Decimal requestedQuantity { get; set; }
        @AuraEnabled public String reasonCode { get; set; }
        @AuraEnabled public Boolean defective { get; set; }
        @AuraEnabled public Boolean openedSafetyGear { get; set; }
        @AuraEnabled public Boolean usedPowerTool { get; set; }
    }

    public class LineView {
        @AuraEnabled public String lineKey { get; set; }
        @AuraEnabled public String lineNumber { get; set; }
        @AuraEnabled public String productName { get; set; }
        @AuraEnabled public String categoryCode { get; set; }
        @AuraEnabled public Date shipDate { get; set; }
        @AuraEnabled public Decimal quantityAvailable { get; set; }
        @AuraEnabled public Decimal requestedQuantity { get; set; }
        @AuraEnabled public String reasonCode { get; set; }
        @AuraEnabled public Boolean defective { get; set; }
        @AuraEnabled public Boolean openedSafetyGear { get; set; }
        @AuraEnabled public Boolean usedPowerTool { get; set; }
        @AuraEnabled public Boolean eligible { get; set; }
        @AuraEnabled public String route { get; set; }
        @AuraEnabled public Boolean branchDropoffOnly { get; set; }
        @AuraEnabled public Integer maxReturnDays { get; set; }
        @AuraEnabled public String decisionCode { get; set; }
    }

    public class LineDecision {
        @AuraEnabled public String lineKey { get; set; }
        @AuraEnabled public Boolean eligible { get; set; }
        @AuraEnabled public String route { get; set; }
        @AuraEnabled public Boolean branchDropoffOnly { get; set; }
        @AuraEnabled public Integer maxReturnDays { get; set; }
        @AuraEnabled public String decisionCode { get; set; }
    }

    @TestVisible
    private class PolicyLine {
        public String lineKey;
        public Date shipDate;
        public String categoryCode;
        public Boolean blanketRelease;
        public Boolean blanketCustomer;
        public Boolean hazmat;
        public Boolean defective;
        public Boolean openedSafetyGear;
        public Boolean usedPowerTool;
        public Decimal quantityAvailable;
        public Decimal requestedQuantity;
        public String reasonCode;
    }

    @AuraEnabled(cacheable=true)
    public static List<OrderOption> getOrders() {
        List<OrderSummary> summaries;
        try {
            summaries = [
                SELECT Id, OrderNumber
                FROM OrderSummary
                WITH USER_MODE
                ORDER BY CreatedDate DESC
                LIMIT 100
            ];
        } catch (QueryException exceptionValue) {
            throw new AuraHandledException(System.Label.Return_Load_Error);
        }

        List<OrderOption> options = new List<OrderOption>();
        for (OrderSummary summary : summaries) {
            OrderOption option = new OrderOption();
            option.orderSummaryId = summary.Id;
            option.orderNumber = summary.OrderNumber;
            options.add(option);
        }
        return options;
    }

    @AuraEnabled(cacheable=true)
    public static List<LineView> getOrderLines(Id orderSummaryId) {
        return evaluateOrderLines(orderSummaryId, null);
    }

    @AuraEnabled
    public static List<LineView> recheckOrderLines(Id orderSummaryId, List<LineInput> buyerInputs) {
        return evaluateOrderLines(orderSummaryId, buyerInputs);
    }

    @TestVisible
    private static List<LineView> evaluateOrderLines(Id orderSummaryId, List<LineInput> buyerInputs) {
        List<LineView> views = new List<LineView>();
        if (orderSummaryId == null) {
            return views;
        }

        Map<String, LineInput> inputsByLineKey = new Map<String, LineInput>();
        if (buyerInputs != null) {
            if (buyerInputs.size() > 2000) {
                throw new AuraHandledException(System.Label.Return_Load_Error);
            }
            for (LineInput buyerInput : buyerInputs) {
                if (buyerInput == null || String.isBlank(buyerInput.lineKey)
                    || inputsByLineKey.containsKey(buyerInput.lineKey)) {
                    throw new AuraHandledException(System.Label.Return_Load_Error);
                }
                inputsByLineKey.put(buyerInput.lineKey, buyerInput);
            }
        }

        List<OrderItemSummary> omsLines;
        try {
            omsLines = [
                SELECT Id, Name, OrderSummaryId, QuantityAvailableToReturn,
                    Ship_Date__c, ERP_Line_Number__c, Category_Code__c,
                    Product2.Name, Product2.Hazmat__c,
                    OrderSummary.Blanket_Release__c,
                    OrderSummary.Account.Blanket_Order_Customer__c
                FROM OrderItemSummary
                WHERE OrderSummaryId = :orderSummaryId
                WITH USER_MODE
                ORDER BY Name
                LIMIT 2000
            ];
        } catch (QueryException exceptionValue) {
            throw new AuraHandledException(System.Label.Return_Load_Error);
        }

        List<PolicyLine> policyLines = new List<PolicyLine>();
        Map<String, OrderItemSummary> omsByLineKey = new Map<String, OrderItemSummary>();
        Map<String, LineInput> inputsByReturnedLineKey = new Map<String, LineInput>();
        for (OrderItemSummary omsLine : omsLines) {
            String lineKey = String.valueOf(omsLine.Id);
            LineInput buyerInput = inputsByLineKey.get(lineKey);
            PolicyLine facts = factsFromOmsLine(omsLine, buyerInput);
            policyLines.add(facts);
            omsByLineKey.put(lineKey, omsLine);
            inputsByReturnedLineKey.put(lineKey, buyerInput);
        }

        Map<String, LineDecision> decisionsByLineKey = new Map<String, LineDecision>();
        for (LineDecision decision : evaluatePolicy(policyLines)) {
            decisionsByLineKey.put(decision.lineKey, decision);
        }
        for (OrderItemSummary omsLine : omsLines) {
            String lineKey = String.valueOf(omsLine.Id);
            LineInput buyerInput = inputsByReturnedLineKey.get(lineKey);
            LineDecision decision = decisionsByLineKey.get(lineKey);
            views.add(toLineView(lineKey, omsLine, buyerInput, decision));
        }
        return views;
    }

    @TestVisible
    private static LineDecision evaluatePolicy(PolicyLine facts) {
        List<LineDecision> decisions = evaluatePolicy(new List<PolicyLine>{ facts });
        return decisions.isEmpty() ? null : decisions[0];
    }

    @TestVisible
    private static List<LineDecision> evaluatePolicy(List<PolicyLine> factsList) {
        return evaluatePolicy(factsList, Date.today());
    }

    @TestVisible
    private static List<LineDecision> evaluatePolicy(List<PolicyLine> factsList, Date asOfDate) {
        List<LineDecision> decisions = new List<LineDecision>();
        if (factsList == null || factsList.isEmpty()) {
            return decisions;
        }
        Date evaluationDate = asOfDate == null ? Date.today() : asOfDate;

        Map<String, Return_Policy__mdt> policiesByName = Return_Policy__mdt.getAll();
        Map<String, Return_Policy__mdt> policiesByCategory = new Map<String, Return_Policy__mdt>();
        for (Return_Policy__mdt policy : policiesByName.values()) {
            if (String.isNotBlank(policy.Category_Code__c)) {
                policiesByCategory.put(policy.Category_Code__c.trim().toUpperCase(), policy);
            }
        }
        Return_Policy__mdt defaultPolicy = policiesByName.get('Default');
        Return_Policy__mdt blanketPolicy = policiesByName.get('Blanket_Release');

        for (PolicyLine facts : factsList) {
            LineDecision decision = new LineDecision();
            decision.lineKey = facts == null ? null : facts.lineKey;
            decision.route = 'RETURN';
            decision.eligible = false;
            decision.branchDropoffOnly = false;
            decision.maxReturnDays = 30;

            if (facts == null) {
                decision.decisionCode = 'INVALID_LINE';
                decisions.add(decision);
                continue;
            }
            if (facts.defective == true || facts.openedSafetyGear == true || facts.usedPowerTool == true) {
                decision.route = 'WARRANTY';
                decision.decisionCode = 'WARRANTY_REQUIRED';
                decisions.add(decision);
                continue;
            }

            String categoryCode = String.isBlank(facts.categoryCode)
                ? 'DEFAULT' : facts.categoryCode.trim().toUpperCase();
            Return_Policy__mdt categoryPolicy = policiesByCategory.get(categoryCode);
            if (categoryPolicy == null) {
                categoryPolicy = defaultPolicy;
            }
            if (categoryPolicy != null && categoryPolicy.Return_Eligible__c == false) {
                decision.decisionCode = 'CATEGORY_RESTRICTED';
                decisions.add(decision);
                continue;
            }
            if (facts.shipDate == null || facts.shipDate > evaluationDate) {
                decision.decisionCode = 'SHIPMENT_DATE_REQUIRED';
                decisions.add(decision);
                continue;
            }
            if (facts.quantityAvailable == null || facts.requestedQuantity == null
                || facts.requestedQuantity < 1 || facts.requestedQuantity > facts.quantityAvailable) {
                decision.decisionCode = 'QUANTITY_INVALID';
                decisions.add(decision);
                continue;
            }

            Integer windowDays = categoryPolicy == null || categoryPolicy.Window_Days__c == null
                ? 30 : categoryPolicy.Window_Days__c.intValue();
            Boolean blanketEligible = facts.blanketRelease == true && facts.blanketCustomer == true;
            if (blanketEligible && blanketPolicy != null && blanketPolicy.Window_Days__c != null) {
                windowDays = blanketPolicy.Window_Days__c.intValue();
            }
            decision.maxReturnDays = windowDays;
            Integer daysSinceShipment = facts.shipDate.daysBetween(evaluationDate);
            if (daysSinceShipment > windowDays) {
                decision.decisionCode = 'WINDOW_EXPIRED';
                decisions.add(decision);
                continue;
            }

            decision.eligible = true;
            decision.branchDropoffOnly = facts.hazmat == true
                || (categoryPolicy != null && categoryPolicy.Hazmat_Dropoff_Only__c == true);
            decision.decisionCode = blanketEligible ? 'ELIGIBLE_BLANKET' : 'ELIGIBLE_STANDARD';
            decisions.add(decision);
        }
        return decisions;
    }

    @TestVisible
    private static LineView mapOmsLine(
        String lineKey,
        OrderItemSummary omsLine,
        String productName,
        Boolean hazmat,
        Boolean blanketRelease,
        Boolean blanketCustomer,
        LineInput buyerInput,
        Date asOfDate
    ) {
        Decimal availableQuantity = omsLine == null ? null : omsLine.QuantityAvailableToReturn;
        return mapOmsLine(
            lineKey, omsLine, productName, hazmat, blanketRelease, blanketCustomer,
            buyerInput, asOfDate, availableQuantity
        );
    }

    @TestVisible
    private static LineView mapOmsLine(
        String lineKey,
        OrderItemSummary omsLine,
        String productName,
        Boolean hazmat,
        Boolean blanketRelease,
        Boolean blanketCustomer,
        LineInput buyerInput,
        Date asOfDate,
        Decimal availableQuantity
    ) {
        PolicyLine facts = factsFromOmsLine(omsLine, buyerInput, lineKey, hazmat, blanketRelease, blanketCustomer);
        facts.quantityAvailable = availableQuantity;
        LineDecision decision = evaluatePolicy(facts, asOfDate);
        LineView view = toLineView(lineKey, omsLine, productName, buyerInput, decision);
        view.quantityAvailable = availableQuantity;
        return view;
    }

    private static PolicyLine factsFromOmsLine(OrderItemSummary omsLine, LineInput buyerInput) {
        Boolean blanketRelease = omsLine.OrderSummary != null
            && omsLine.OrderSummary.Blanket_Release__c == true;
        Boolean blanketCustomer = omsLine.OrderSummary != null
            && omsLine.OrderSummary.Account != null
            && omsLine.OrderSummary.Account.Blanket_Order_Customer__c == true;
        Boolean hazmat = omsLine.Product2 != null && omsLine.Product2.Hazmat__c == true;
        return factsFromOmsLine(omsLine, buyerInput, String.valueOf(omsLine.Id), hazmat, blanketRelease, blanketCustomer);
    }

    private static PolicyLine factsFromOmsLine(
        OrderItemSummary omsLine,
        LineInput buyerInput,
        String lineKey,
        Boolean hazmat,
        Boolean blanketRelease,
        Boolean blanketCustomer
    ) {
        PolicyLine facts = new PolicyLine();
        facts.lineKey = lineKey;
        facts.shipDate = omsLine.Ship_Date__c;
        facts.categoryCode = omsLine.Category_Code__c;
        facts.blanketRelease = blanketRelease;
        facts.blanketCustomer = blanketCustomer;
        facts.hazmat = hazmat;
        facts.defective = buyerInput != null && buyerInput.defective == true;
        facts.openedSafetyGear = buyerInput != null && buyerInput.openedSafetyGear == true;
        facts.usedPowerTool = buyerInput != null && buyerInput.usedPowerTool == true;
        facts.quantityAvailable = omsLine.QuantityAvailableToReturn;
        facts.requestedQuantity = buyerInput == null || buyerInput.requestedQuantity == null
            ? 1 : buyerInput.requestedQuantity;
        facts.reasonCode = buyerInput == null || String.isBlank(buyerInput.reasonCode)
            ? 'Other' : buyerInput.reasonCode;
        return facts;
    }

    private static LineDecision evaluatePolicy(PolicyLine facts, Date asOfDate) {
        List<LineDecision> decisions = evaluatePolicy(new List<PolicyLine>{ facts }, asOfDate);
        return decisions.isEmpty() ? null : decisions[0];
    }

    private static LineView toLineView(
        String lineKey,
        OrderItemSummary omsLine,
        LineInput buyerInput,
        LineDecision decision
    ) {
        String productName = omsLine.Product2 == null ? null : omsLine.Product2.Name;
        return toLineView(lineKey, omsLine, productName, buyerInput, decision);
    }

    private static LineView toLineView(
        String lineKey,
        OrderItemSummary omsLine,
        String productName,
        LineInput buyerInput,
        LineDecision decision
    ) {
        LineView view = new LineView();
        view.lineKey = lineKey;
        view.lineNumber = String.isBlank(omsLine.ERP_Line_Number__c) ? omsLine.Name : omsLine.ERP_Line_Number__c;
        view.productName = productName;
        view.categoryCode = omsLine.Category_Code__c;
        view.shipDate = omsLine.Ship_Date__c;
        view.quantityAvailable = omsLine.QuantityAvailableToReturn;
        view.requestedQuantity = buyerInput == null || buyerInput.requestedQuantity == null
            ? 1 : buyerInput.requestedQuantity;
        view.reasonCode = buyerInput == null || String.isBlank(buyerInput.reasonCode)
            ? 'Other' : buyerInput.reasonCode;
        view.defective = buyerInput != null && buyerInput.defective == true;
        view.openedSafetyGear = buyerInput != null && buyerInput.openedSafetyGear == true;
        view.usedPowerTool = buyerInput != null && buyerInput.usedPowerTool == true;
        view.eligible = decision != null && decision.eligible == true;
        view.route = decision == null ? 'RETURN' : decision.route;
        view.branchDropoffOnly = decision != null && decision.branchDropoffOnly == true;
        view.maxReturnDays = decision == null ? 30 : decision.maxReturnDays;
        view.decisionCode = decision == null ? 'INVALID_LINE' : decision.decisionCode;
        return view;
    }

}