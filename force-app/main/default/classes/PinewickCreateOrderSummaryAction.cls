public with sharing class PinewickCreateOrderSummaryAction {
    private static final String TEST_ORDER_MARKER = 'CARLA-RETURNS-UI-SEED';

    public interface OrderSummaryGateway {
        void createForOrder(Id orderId);
    }

    private with sharing class ConnectApiOrderSummaryGateway implements OrderSummaryGateway {
        public void createForOrder(Id orderId) {
            ConnectApi.OrderSummaryInputRepresentation summaryInput =
                new ConnectApi.OrderSummaryInputRepresentation();
            summaryInput.orderId = String.valueOf(orderId);
            summaryInput.externalReferenceIdentifier = String.valueOf(orderId);
            ConnectApi.OrderSummaryCreation.createOrderSummary(summaryInput);
        }
    }

    @TestVisible
    private static OrderSummaryGateway gateway = new ConnectApiOrderSummaryGateway();

    @InvocableMethod(label='Create Order Summary')
    public static void createOrderSummaries(List<Id> orderIds) {
        if (orderIds == null || orderIds.isEmpty()) {
            return;
        }

        Set<Id> requestedOrderIds = new Set<Id>();
        for (Id orderId : orderIds) {
            if (orderId != null) {
                requestedOrderIds.add(orderId);
            }
        }
        if (requestedOrderIds.isEmpty()) {
            return;
        }

        List<Order> sourceOrders = [
            SELECT Id, Status, Description
            FROM Order
            WHERE Id IN :requestedOrderIds
            WITH USER_MODE
        ];
        processEligibleOrders(sourceOrders);
    }

    @TestVisible
    private static void processEligibleOrders(List<Order> sourceOrders) {
        if (sourceOrders == null || sourceOrders.isEmpty()) {
            return;
        }

        for (Order sourceOrder : sourceOrders) {
            if (sourceOrder != null
                && sourceOrder.Id != null
                && sourceOrder.Status == 'Activated'
                && sourceOrder.Description == TEST_ORDER_MARKER) {
                gateway.createForOrder(sourceOrder.Id);
            }
        }
    }
}