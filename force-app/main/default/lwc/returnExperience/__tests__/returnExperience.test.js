import { createElement } from 'lwc';
import ReturnExperience from 'c/returnExperience';
import getOrders from '@salesforce/apex/PinewickReturnPolicyService.getOrders';
import getOrderLines from '@salesforce/apex/PinewickReturnPolicyService.getOrderLines';
import recheckOrderLines from '@salesforce/apex/PinewickReturnPolicyService.recheckOrderLines';
import submitReturn from '@salesforce/apex/PinewickReturnSubmissionService.submit';

jest.mock('@salesforce/apex/PinewickReturnPolicyService.getOrders', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/PinewickReturnPolicyService.getOrderLines', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/PinewickReturnPolicyService.recheckOrderLines', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/PinewickReturnSubmissionService.submit', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/label/c.Return_Simulated_Notice', () => ({ default: 'Simulated result only — no ERP RMA was issued.' }), { virtual: true });

const flushPromises = () => new Promise((resolve) => setTimeout(resolve, 0));

const orderLines = [
    {
        lineKey: 'line-eligible-1',
        lineNumber: 'ERP-10',
        productName: 'Sample fitting',
        categoryCode: 'FST',
        shipDate: '2026-12-01',
        quantityAvailable: 3,
        requestedQuantity: 1,
        reasonCode: 'Other',
        eligible: true,
        route: 'RETURN',
        branchDropoffOnly: false,
        maxReturnDays: 30,
        decisionCode: 'ELIGIBLE_STANDARD'
    },
    {
        lineKey: 'line-restricted-2',
        lineNumber: 'ERP-20',
        productName: 'Sample cut hose',
        categoryCode: 'CTL',
        shipDate: '2026-12-01',
        quantityAvailable: 2,
        requestedQuantity: 1,
        reasonCode: 'Other',
        eligible: false,
        route: 'RETURN',
        branchDropoffOnly: false,
        maxReturnDays: 30,
        decisionCode: 'CATEGORY_RESTRICTED'
    }
];

function mountComponent() {
    const element = createElement('c-return-experience', { is: ReturnExperience });
    document.body.appendChild(element);
    return element;
}

beforeEach(() => {
    getOrders.mockResolvedValue([{ orderSummaryId: 'order-1', orderNumber: 'ORD-1' }]);
    getOrderLines.mockResolvedValue(orderLines);
    recheckOrderLines.mockImplementation(({ buyerInputs }) => Promise.resolve(orderLines.map((line) => ({
        ...line,
        requestedQuantity: buyerInputs.find((input) => input.lineKey === line.lineKey)?.requestedQuantity ?? line.requestedQuantity
    }))));
    submitReturn.mockResolvedValue({ simulatedReference: 'SIM-000001', status: 'Simulated', duplicate: false });
});

afterEach(() => {
    document.body.innerHTML = '';
    jest.clearAllMocks();
});

describe('returnExperience order-level selection and confirmation', () => {
    it('selects all eligible lines at their available quantity and leaves restricted lines visible and disabled', async () => {
        const element = mountComponent();
        await flushPromises();

        const selectAllButton = element.shadowRoot.querySelector('[data-action="select-all"]');
        expect(selectAllButton).not.toBeNull();
        selectAllButton.click();
        await flushPromises();

        const eligibleCheckbox = element.shadowRoot.querySelector('lightning-input[data-line-select="true"][data-line-key="line-eligible-1"]');
        const restrictedCheckbox = element.shadowRoot.querySelector('lightning-input[data-line-select="true"][data-line-key="line-restricted-2"]');
        const quantityInput = element.shadowRoot.querySelector('lightning-input[data-line-quantity="true"][data-line-key="line-eligible-1"]');

        expect(eligibleCheckbox.checked).toBe(true);
        expect(quantityInput.value).toBe(3);
        expect(restrictedCheckbox.checked).toBe(false);
        expect(restrictedCheckbox.disabled).toBe(true);
        expect(element.shadowRoot.textContent).toContain('ERP-20');
    });

    it('rechecks selected lines and shows the review and sample fee before any submission', async () => {
        const element = mountComponent();
        await flushPromises();
        element.shadowRoot.querySelector('[data-action="select-all"]').click();
        await flushPromises();

        element.shadowRoot.querySelector('[data-action="review"]').click();
        await flushPromises();

        expect(recheckOrderLines).toHaveBeenCalledTimes(1);
        expect(element.shadowRoot.querySelector('[data-step="review"]')).not.toBeNull();
        expect(element.shadowRoot.querySelector('[data-review-line-key="line-eligible-1"]')).not.toBeNull();
        expect(element.shadowRoot.querySelector('[data-review-line-key="line-restricted-2"]')).toBeNull();
        expect(element.shadowRoot.querySelector('[data-fee-for="line-eligible-1"]').value).toBe(4.5);
        expect(submitReturn).not.toHaveBeenCalled();
    });

    it('submits exactly once only after the buyer confirms the reviewed sample request', async () => {
        const element = mountComponent();
        await flushPromises();
        element.shadowRoot.querySelector('[data-action="select-all"]').click();
        await flushPromises();
        element.shadowRoot.querySelector('[data-action="review"]').click();
        await flushPromises();

        expect(submitReturn).not.toHaveBeenCalled();
        element.shadowRoot.querySelector('[data-action="confirm"]').click();
        await flushPromises();

        expect(submitReturn).toHaveBeenCalledTimes(1);
        expect(submitReturn.mock.calls[0][0].lines).toHaveLength(1);
        expect(submitReturn.mock.calls[0][0].lines[0].lineKey).toBe('line-eligible-1');
        expect(element.shadowRoot.textContent).toContain('SIM-000001');
        expect(element.shadowRoot.textContent).toContain('no ERP RMA was issued');
        const confirmButton = element.shadowRoot.querySelector('[data-action="confirm"]');
        expect(confirmButton.disabled).toBe(true);
        expect(element.shadowRoot.querySelector('[data-action="back"]').disabled).toBe(true);
        expect(element.shadowRoot.querySelector('.order-picker lightning-combobox').disabled).toBe(true);
        confirmButton.click();
        await flushPromises();
        expect(submitReturn).toHaveBeenCalledTimes(1);
    });
});
