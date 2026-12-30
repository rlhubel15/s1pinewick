import { LightningElement } from 'lwc';
import getOrders from '@salesforce/apex/PinewickReturnPolicyService.getOrders';
import getOrderLines from '@salesforce/apex/PinewickReturnPolicyService.getOrderLines';
import recheckOrderLines from '@salesforce/apex/PinewickReturnPolicyService.recheckOrderLines';
import submitReturn from '@salesforce/apex/PinewickReturnSubmissionService.submit';
import pageTitle from '@salesforce/label/c.Return_Page_Title';
import pageIntro from '@salesforce/label/c.Return_Page_Intro';
import trainingBanner from '@salesforce/label/c.Return_Training_Banner';
import submissionReceived from '@salesforce/label/c.Return_Submission_Received';
import simulatedNotice from '@salesforce/label/c.Return_Simulated_Notice';
import selectLine from '@salesforce/label/c.Return_Select_Line';
import orderLine from '@salesforce/label/c.Return_Order_Line';
import shipped from '@salesforce/label/c.Return_Shipped';
import remainingQuantity from '@salesforce/label/c.Return_Remaining_Quantity';
import returnQuantity from '@salesforce/label/c.Return_Quantity';
import returnReason from '@salesforce/label/c.Return_Reason';
import dropoffOnly from '@salesforce/label/c.Return_Dropoff_Only';
import submitButton from '@salesforce/label/c.Return_Submit_Button';
import selectedCount from '@salesforce/label/c.Return_Selected_Count';
import eligible from '@salesforce/label/c.Return_Status_Eligible';
import blocked from '@salesforce/label/c.Return_Status_Blocked';
import warranty from '@salesforce/label/c.Return_Status_Warranty';
import outsideWindow from '@salesforce/label/c.Return_Status_Outside_Window';
import noSelection from '@salesforce/label/c.Return_Error_No_Selection';
import invalidQuantity from '@salesforce/label/c.Return_Error_Invalid_Quantity';
import reasonDamaged from '@salesforce/label/c.Return_Reason_Damaged';
import reasonWrongItem from '@salesforce/label/c.Return_Reason_Wrong_Item';
import reasonWrongQuantity from '@salesforce/label/c.Return_Reason_Wrong_Quantity';
import reasonNotSatisfied from '@salesforce/label/c.Return_Reason_Not_Satisfied';
import reasonOther from '@salesforce/label/c.Return_Reason_Other';
import lineListHeading from '@salesforce/label/c.Return_Line_List_Heading';
import eligibleStandardReason from '@salesforce/label/c.Return_Reason_Eligible_Standard';
import eligibleBlanketReason from '@salesforce/label/c.Return_Reason_Eligible_Blanket';
import blockedCutLengthReason from '@salesforce/label/c.Return_Reason_Cut_Length';
import blockedSpecialOrderReason from '@salesforce/label/c.Return_Reason_Special_Order';
import warrantyDefectiveReason from '@salesforce/label/c.Return_Reason_Warranty_Defective';
import warrantyOpenedGearReason from '@salesforce/label/c.Return_Reason_Warranty_Gear';
import warrantyUsedToolReason from '@salesforce/label/c.Return_Reason_Warranty_Tool';
import outsideWindowReason from '@salesforce/label/c.Return_Reason_Outside_Window';
import submitError from '@salesforce/label/c.Return_Submit_Error';
import orderSelectLabel from '@salesforce/label/c.Return_Order_Select_Label';
import orderSelectPlaceholder from '@salesforce/label/c.Return_Order_Select_Placeholder';
import noOrders from '@salesforce/label/c.Return_No_Orders';
import noOrderLines from '@salesforce/label/c.Return_No_Order_Lines';
import conditionPrompt from '@salesforce/label/c.Return_Condition_Prompt';
import conditionDefective from '@salesforce/label/c.Return_Condition_Defective';
import conditionOpenedGear from '@salesforce/label/c.Return_Condition_Opened_Gear';
import conditionUsedTool from '@salesforce/label/c.Return_Condition_Used_Tool';
import shipmentDateMissing from '@salesforce/label/c.Return_Shipment_Date_Missing';
import orderLinesLoadError from '@salesforce/label/c.Return_Load_Error';
import selectAllEligible from '@salesforce/label/c.Return_Select_All_Eligible';
import selectAllHint from '@salesforce/label/c.Return_Select_All_Hint';
import reviewButton from '@salesforce/label/c.Return_Review_Button';
import reviewHeading from '@salesforce/label/c.Return_Review_Heading';
import reviewIntro from '@salesforce/label/c.Return_Review_Intro';
import reviewQuantity from '@salesforce/label/c.Return_Review_Quantity';
import demoFeeLabel from '@salesforce/label/c.Return_Demo_Fee_Label';
import demoFeeTotalLabel from '@salesforce/label/c.Return_Demo_Fee_Total_Label';
import editSelection from '@salesforce/label/c.Return_Edit_Selection';
import confirmSubmit from '@salesforce/label/c.Return_Confirm_Demo_Submit';
import reviewDisclaimer from '@salesforce/label/c.Return_Review_Disclaimer';
import reviewEligibilityChanged from '@salesforce/label/c.Return_Review_Eligibility_Changed';

const DEMO_FEE_PER_UNIT = 1.5;

const REASONS = [
    { label: reasonDamaged, value: 'Damaged' },
    { label: reasonWrongItem, value: 'Wrong Item' },
    { label: reasonWrongQuantity, value: 'Wrong Quantity' },
    { label: reasonNotSatisfied, value: 'Not Satisfied' },
    { label: reasonOther, value: 'Other' }
];

const labels = {
    pageTitle, pageIntro, trainingBanner, submissionReceived, simulatedNotice,
    selectLine, orderLine, shipped, remainingQuantity, returnQuantity, returnReason,
    dropoffOnly, submitButton, selectedCount, lineListHeading, orderSelectLabel,
    orderSelectPlaceholder, noOrders, noOrderLines, conditionPrompt, conditionDefective,
    conditionOpenedGear, conditionUsedTool, shipmentDateMissing, selectAllEligible, selectAllHint, reviewButton,
    reviewHeading, reviewIntro, reviewQuantity, demoFeeLabel, demoFeeTotalLabel, editSelection, confirmSubmit,
    reviewDisclaimer, reviewEligibilityChanged
};

export default class ReturnExperience extends LightningElement {
    labels = labels;
    reasonOptions = REASONS;
    orders = [];
    orderOptions = [];
    selectedOrderSummaryId = '';
    lines = [];
    errorMessage = '';
    submissionReference = '';
    isLoading = true;
    isRechecking = false;
    isSubmitting = false;
    isReviewing = false;
    submissionKey;

    async connectedCallback() {
        try {
            this.orders = await getOrders();
            this.orderOptions = (this.orders || []).map((order) => ({
                label: order.orderNumber,
                value: order.orderSummaryId
            }));
            if (this.orderOptions.length === 1) {
                this.selectedOrderSummaryId = this.orderOptions[0].value;
                const rows = await getOrderLines({ orderSummaryId: this.selectedOrderSummaryId });
                this.applyOrderLines(rows, []);
            }
        } catch (error) {
            this.errorMessage = error?.body?.message || orderLinesLoadError;
        } finally {
            this.isLoading = false;
            this.setSelectionDisabled(false);
        }
    }

    get selectedLines() {
        return this.lines.filter((line) => line.selected);
    }

    get selectedCount() {
        return this.selectedLines.length;
    }

    get selectAllDisabled() {
        return this.inputsDisabled || !this.lines.some((line) => line.eligible === true);
    }

    get reviewDisabled() {
        return this.inputsDisabled || this.selectedCount === 0;
    }

    get orderSelectionDisabled() {
        return this.isLoading || this.isSubmitting || this.hasSubmission;
    }

    get editSelectionDisabled() {
        return this.isSubmitting || this.hasSubmission;
    }

    get confirmSubmitDisabled() {
        return this.isSubmitting || this.hasSubmission;
    }

    get reviewLines() {
        return this.selectedLines.map((line) => ({
            ...line,
            demoFeeAmount: Number((Number(line.returnQuantity) * DEMO_FEE_PER_UNIT).toFixed(2))
        }));
    }

    get demoFeeTotal() {
        return this.reviewLines.reduce((total, line) => total + line.demoFeeAmount, 0);
    }

    get hasSubmission() {
        return Boolean(this.submissionReference);
    }

    get hasOrders() {
        return this.orderOptions.length > 0;
    }

    get hasSelectedOrder() {
        return Boolean(this.selectedOrderSummaryId);
    }

    get hasLines() {
        return this.lines.length > 0;
    }

    get showNoOrders() {
        return !this.isLoading && !this.hasOrders;
    }

    get showNoOrderLines() {
        return !this.isLoading && this.hasSelectedOrder && !this.hasLines;
    }

    get submitDisabled() {
        return this.isLoading || this.isRechecking || this.isSubmitting || this.selectedCount === 0;
    }

    get inputsDisabled() {
        return this.isLoading || this.isRechecking || this.isSubmitting;
    }

    async handleOrderChange(event) {
        this.selectedOrderSummaryId = event.detail.value;
        this.lines = [];
        this.isReviewing = false;
        this.clearSubmissionState();
        if (!this.selectedOrderSummaryId) {
            return;
        }

        this.isLoading = true;
        try {
            const rows = await getOrderLines({ orderSummaryId: this.selectedOrderSummaryId });
            this.applyOrderLines(rows, []);
        } catch (error) {
            this.errorMessage = error?.body?.message || orderLinesLoadError;
        } finally {
            this.isLoading = false;
            this.setSelectionDisabled(false);
        }
    }

    applyOrderLines(rows, priorLines) {
        const priorById = new Map((priorLines || []).map((line) => [line.lineKey, line]));
        this.lines = (rows || []).map((row) => {
            const prior = priorById.get(row.lineKey);
            const line = {
                ...row,
                selected: prior?.selected === true && row.eligible === true,
                returnQuantity: row.requestedQuantity ?? prior?.returnQuantity ?? 1,
                returnReason: row.reasonCode || prior?.returnReason || 'Other',
                defective: row.defective === true,
                openedSafetyGear: row.openedSafetyGear === true,
                usedPowerTool: row.usedPowerTool === true,
                selectionDisabled: row.eligible !== true || this.isLoading || this.isRechecking || this.isSubmitting,
                showOpenedGearCondition: true,
                showUsedToolCondition: true,
                statusLabel: eligible,
                reason: eligibleStandardReason,
                statusClass: 'status-badge status-eligible'
            };
            return this.mapDecision(line);
        });
    }

    mapDecision(line) {
        let statusLabel = eligible;
        let reason = line.decisionCode === 'ELIGIBLE_BLANKET' ? eligibleBlanketReason : eligibleStandardReason;
        let statusClass = 'status-badge status-eligible';

        if (line.route === 'WARRANTY') {
            statusLabel = warranty;
            reason = line.defective ? warrantyDefectiveReason
                : (line.openedSafetyGear ? warrantyOpenedGearReason : warrantyUsedToolReason);
            statusClass = 'status-badge status-warranty';
        } else if (line.decisionCode === 'CATEGORY_RESTRICTED') {
            statusLabel = blocked;
            reason = (line.categoryCode || '').toUpperCase() === 'CTL'
                ? blockedCutLengthReason : blockedSpecialOrderReason;
            statusClass = 'status-badge status-restricted';
        } else if (line.decisionCode === 'WINDOW_EXPIRED') {
            statusLabel = outsideWindow;
            reason = outsideWindowReason;
            statusClass = 'status-badge status-restricted';
        } else if (line.decisionCode === 'SHIPMENT_DATE_REQUIRED') {
            statusLabel = blocked;
            reason = shipmentDateMissing;
            statusClass = 'status-badge status-restricted';
        } else if (line.decisionCode === 'QUANTITY_INVALID') {
            statusLabel = blocked;
            reason = invalidQuantity;
            statusClass = 'status-badge status-restricted';
        } else if (line.eligible !== true) {
            statusLabel = blocked;
            reason = submitError;
            statusClass = 'status-badge status-restricted';
        }

        return {
            ...line,
            statusLabel,
            reason,
            statusClass,
            selectionDisabled: line.eligible !== true || this.isLoading || this.isRechecking || this.isSubmitting
        };
    }

    toLineInput(line) {
        return {
            lineKey: line.lineKey,
            requestedQuantity: line.returnQuantity,
            reasonCode: line.returnReason || 'Other',
            defective: line.defective === true,
            openedSafetyGear: line.openedSafetyGear === true,
            usedPowerTool: line.usedPowerTool === true
        };
    }

    async recheckCurrentOrder() {
        const priorLines = this.lines;
        this.isRechecking = true;
        this.setSelectionDisabled(true);
        this.errorMessage = '';
        try {
            const rows = await recheckOrderLines({
                orderSummaryId: this.selectedOrderSummaryId,
                buyerInputs: priorLines.map((line) => this.toLineInput(line))
            });
            this.applyOrderLines(rows, priorLines);
        } catch (error) {
            this.errorMessage = error?.body?.message || orderLinesLoadError;
        } finally {
            this.isRechecking = false;
            this.setSelectionDisabled(false);
        }
    }

    setSelectionDisabled(disabled) {
        this.lines = this.lines.map((line) => ({
            ...line,
            selectionDisabled: disabled || line.eligible !== true
        }));
    }

    clearSubmissionState() {
        this.submissionKey = null;
        this.submissionReference = '';
        this.errorMessage = '';
    }

    handleSelectAll() {
        this.lines = this.lines.map((line) => line.eligible === true
            ? { ...line, selected: true, returnQuantity: line.quantityAvailable }
            : { ...line, selected: false });
        this.clearSubmissionState();
    }

    async handleReview() {
        const selectedBeforeReview = this.selectedLines;
        if (!selectedBeforeReview.length) {
            this.errorMessage = noSelection;
            return;
        }
        if (selectedBeforeReview.some((line) => !Number.isInteger(Number(line.returnQuantity))
            || Number(line.returnQuantity) < 1 || Number(line.returnQuantity) > Number(line.quantityAvailable))) {
            this.errorMessage = invalidQuantity;
            return;
        }

        const selectedKeys = new Set(selectedBeforeReview.map((line) => line.lineKey));
        const priorLines = this.lines;
        this.isRechecking = true;
        this.setSelectionDisabled(true);
        this.errorMessage = '';
        try {
            const rows = await recheckOrderLines({
                orderSummaryId: this.selectedOrderSummaryId,
                buyerInputs: priorLines.map((line) => this.toLineInput(line))
            });
            this.applyOrderLines(rows, priorLines);
            const stillSelected = this.selectedLines;
            if (stillSelected.some((line) => !Number.isInteger(Number(line.returnQuantity))
                || Number(line.returnQuantity) < 1 || Number(line.returnQuantity) > Number(line.quantityAvailable))) {
                this.errorMessage = invalidQuantity;
                return;
            }
            if (stillSelected.length !== selectedKeys.size
                || stillSelected.some((line) => !selectedKeys.has(line.lineKey))) {
                this.errorMessage = reviewEligibilityChanged;
                return;
            }
            this.isReviewing = true;
        } catch (error) {
            this.errorMessage = error?.body?.message || orderLinesLoadError;
        } finally {
            this.isRechecking = false;
            this.setSelectionDisabled(false);
        }
    }

    handleEditSelection() {
        this.isReviewing = false;
        this.errorMessage = '';
    }

    handleSelect(event) {
        const lineKey = event.currentTarget.dataset.lineKey;
        this.updateLine(lineKey, { selected: event.target.checked });
        this.clearSubmissionState();
    }

    handleQuantity(event) {
        const lineKey = event.currentTarget.dataset.lineKey;
        const quantity = Number(event.target.value);
        this.updateLine(lineKey, { returnQuantity: quantity });
        this.clearSubmissionState();
    }

    handleReason(event) {
        const lineKey = event.currentTarget.dataset.lineKey;
        this.updateLine(lineKey, { returnReason: event.detail.value });
        this.clearSubmissionState();
    }

    async handleConditionChange(event) {
        const lineKey = event.currentTarget.dataset.lineKey;
        const conditionName = event.currentTarget.dataset.condition;
        this.updateLine(lineKey, { [conditionName]: event.target.checked });
        this.clearSubmissionState();
        await this.recheckCurrentOrder();
    }

    updateLine(lineKey, changes) {
        this.lines = this.lines.map((line) => line.lineKey === lineKey ? { ...line, ...changes } : line);
    }

    createSubmissionKey() {
        if (globalThis.crypto?.randomUUID) {
            return globalThis.crypto.randomUUID();
        }
        if (globalThis.crypto?.getRandomValues) {
            const randomBytes = new Uint8Array(16);
            globalThis.crypto.getRandomValues(randomBytes);
            return Array.from(randomBytes, (value) => value.toString(16).padStart(2, '0')).join('');
        }
        return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
    }

    async handleSubmit() {
        if (!this.isReviewing || this.isSubmitting || this.hasSubmission) {
            return;
        }
        const selected = this.selectedLines;
        if (!selected.length) {
            this.errorMessage = noSelection;
            return;
        }
        if (selected.some((line) => !Number.isInteger(Number(line.returnQuantity))
            || Number(line.returnQuantity) < 1 || Number(line.returnQuantity) > Number(line.quantityAvailable))) {
            this.errorMessage = invalidQuantity;
            return;
        }

        this.isSubmitting = true;
        this.setSelectionDisabled(true);
        this.errorMessage = '';
        this.submissionKey = this.submissionKey || this.createSubmissionKey();
        try {
            const result = await submitReturn({
                orderSummaryId: this.selectedOrderSummaryId,
                lines: selected.map((line) => this.toLineInput(line)),
                submissionKey: this.submissionKey
            });
            this.submissionReference = result.simulatedReference;
        } catch (error) {
            this.errorMessage = error?.body?.message || submitError;
        } finally {
            this.isSubmitting = false;
            this.setSelectionDisabled(false);
        }
    }
}