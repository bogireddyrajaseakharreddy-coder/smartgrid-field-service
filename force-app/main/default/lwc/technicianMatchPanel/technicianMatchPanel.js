import { LightningElement, api, wire } from 'lwc';
import { getRecord, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getAssignment from '@salesforce/apex/SG_WorkspaceController.getAssignment';
import assignTechnician from '@salesforce/apex/SG_WorkspaceController.assignTechnician';
import changeStatus from '@salesforce/apex/SG_WorkspaceController.changeStatus';
import { errorText, toast, when } from 'c/sgUtils';

export default class TechnicianMatchPanel extends LightningElement {
    @api recordId;
    data;
    error;
    busy = false;
    overrideId;
    reason = '';

    // Reloads whenever the work order changes, including changes made by other panels.
    @wire(getRecord, { recordId: '$recordId', fields: ['WorkOrder.LastModifiedDate'] })
    changed({ data }) {
        if (data) this.load();
    }
    async load() {
        try {
            this.data = await getAssignment({ workOrderId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
    }
    get eligible() {
        return this.data.candidates.filter((c) => c.eligible);
    }
    get top() {
        return this.eligible.slice(0, 3).map((c, i) => ({ ...c, rank: i + 1, startText: when(c.start), variant: i === 0 ? 'brand' : 'neutral' }));
    }
    get others() {
        return this.data.candidates.filter((c) => !c.eligible).map((c) => ({ ...c, why: c.reasons[0] }));
    }
    get othersLabel() {
        return `Not eligible (${this.others.length})`;
    }
    get noneEligible() {
        return this.data.isSmartGrid && this.data.isDispatcher && !this.data.assignedTo && !this.eligible.length;
    }
    get notSmartGrid() {
        return !this.data.isSmartGrid;
    }
    get triageFirst() {
        return this.data.isSmartGrid && this.data.isDispatcher && this.data.status === 'Triage';
    }
    get assignedStart() {
        return when(this.data.assignedStart);
    }
    get canDispatch() {
        return this.data.isSmartGrid && this.data.isDispatcher && this.data.status === 'Scheduled';
    }
    get canClose() {
        return this.data.isSmartGrid && this.data.isDispatcher && this.data.status === 'Completed';
    }
    get needsReason() {
        return !!this.overrideId;
    }
    setReason(event) {
        this.reason = event.target.value;
    }
    assign(event) {
        const { id, rank } = event.target.dataset;
        if (rank === '1') this.save(id, null);
        else this.overrideId = id;
    }
    assignWithReason() {
        if (!this.template.querySelector('lightning-textarea').reportValidity()) return;
        this.save(this.overrideId, this.reason);
    }
    save(resourceId, overrideReason) {
        return this.run(() => assignTechnician({ workOrderId: this.recordId, resourceId, overrideReason }), 'Technician assigned');
    }
    change(event) {
        const action = event.target.dataset.action;
        return this.run(() => changeStatus({ workOrderId: this.recordId, action }), action === 'dispatch' ? 'Job dispatched' : 'Job closed');
    }
    async run(work, done) {
        this.busy = true;
        try {
            await work();
            this.overrideId = undefined;
            this.reason = '';
            toast(this, done, '');
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            await this.load();
        } catch (e) {
            toast(this, 'Nothing was changed', errorText(e), 'error');
        }
        this.busy = false;
    }
}
