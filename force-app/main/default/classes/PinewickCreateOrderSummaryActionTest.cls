@IsTest
private class PinewickCreateOrderSummaryActionTest {
    private class RecordingGateway implements PinewickCreateOrderSummaryAction.OrderSummaryGateway {
        private List<Id> receivedOrderIds = new List<Id>();

        public void createForOrder(Id orderId) {
            receivedOrderIds.add(orderId);
        }
    }

    @IsTest
    static void createsOnlyForActivatedMarkedOrders() {
        Account testAccount = new Account(Name = 'Order Summary Action Test');
        insert testAccount;

        Order draftOrder = new Order(
            AccountId = testAccount.Id,
            EffectiveDate = Date.today(),
            Status = 'Draft',
            Description = 'CARLA-RETURNS-UI-SEED'
        );
        insert draftOrder;

        RecordingGateway fakeGateway = new RecordingGateway();
        PinewickCreateOrderSummaryAction.gateway = fakeGateway;

        Test.startTest();
        PinewickCreateOrderSummaryAction.createOrderSummaries(
            new List<Id>{ null, draftOrder.Id, draftOrder.Id }
        );
        PinewickCreateOrderSummaryAction.processEligibleOrders(new List<Order>{
            new Order(Id = draftOrder.Id, Status = 'Activated', Description = 'CARLA-RETURNS-UI-SEED'),
            new Order(Id = draftOrder.Id, Status = 'Draft', Description = 'CARLA-RETURNS-UI-SEED'),
            new Order(Id = draftOrder.Id, Status = 'Activated', Description = 'NOT-THE-CARLA-SEED'),
            null
        });
        Test.stopTest();

        System.assertEquals(
            new List<Id>{ draftOrder.Id },
            fakeGateway.receivedOrderIds,
            'Only the activated order with the exact test marker should be sent to the OMS gateway.'
        );
    }

    @IsTest
    static void ignoresNullAndEmptyInputs() {
        RecordingGateway fakeGateway = new RecordingGateway();
        PinewickCreateOrderSummaryAction.gateway = fakeGateway;

        Test.startTest();
        PinewickCreateOrderSummaryAction.createOrderSummaries(null);
        PinewickCreateOrderSummaryAction.createOrderSummaries(new List<Id>());
        PinewickCreateOrderSummaryAction.createOrderSummaries(new List<Id>{ null });
        PinewickCreateOrderSummaryAction.processEligibleOrders(null);
        PinewickCreateOrderSummaryAction.processEligibleOrders(new List<Order>());
        Test.stopTest();

        System.assertEquals(
            0,
            fakeGateway.receivedOrderIds.size(),
            'Missing inputs must not call the OMS gateway.'
        );
    }
}