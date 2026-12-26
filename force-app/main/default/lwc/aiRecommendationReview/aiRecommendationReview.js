import { LightningElement, api, wire } from 'lwc';
import { getRecord, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getRecommendations from '@salesforce/apex/SG_WorkspaceController.getRecommendations';
import getFaultTypes from '@salesforce/apex/SG_WorkspaceController.getFaultTypes';
import decideRecommendation from '@salesforce/apex/SG_WorkspaceController.decide';
import requestDraft from '@salesforce/apex/SG_WorkspaceController.requestDraft';
import { errorText, toast, when } from 'c/sgUtils';

const EDITABLE = ['Job Summary', 'Customer Update'];

export default class AiRecommendationReview extends LightningElement {
    @api recordId;
    @api notes;
    items = [];
    faultOptions = [];
    priorityOptions = ['Low', 'Medium', 'High', 'Critical'].map((v) => ({ label: v, value: v }));
    error;
    busy = false;
    loaded = false;

    @wire(getFaultTypes)
    faults({ data }) {
        if (data) this.faultOptions = data.map((v) => ({ label: v, value: v }));
    }
    @wire(getRecord, { recordId: '$recordId', fields: ['WorkOrder.LastModifiedDate'] })
    changed({ data }) {
        if (data && this.loaded) this.load();
    }
    connectedCallback() {
        this.load();
    }
    async load() {
        try {
            const rows = await getRecommendations({ workOrderId: this.recordId || null });
            this.items = rows.map((r) => this.view(r));
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
        this.loaded = true;
    }
    view(r) {
        const pending = r.Status__c === 'Pending';
        const isTriage = r.Recommendation_Type__c === 'Fault Triage';
        const p = isTriage && r.Payload__c ? JSON.parse(r.Payload__c) : {};
        const job = !this.recordId && r.Work_Order__r ? `${r.Work_Order__r.WorkOrderNumber}: ${r.Work_Order__r.Subject}` : null;
        return {
            ...r, pending, isTriage, job,
            url: `/${r.Work_Order__c}`,
            editable: pending && EDITABLE.includes(r.Recommendation_Type__c),
            text: r.Recommendation__c,
            faultType: p.faultType,
            priority: p.priority,
            reason: '',
            rejectLabel: isTriage ? 'Reject and use my values' : 'Reject',
            source: `Suggested by ${r.Model__c}, confidence ${Math.round(r.Confidence__c || 0)}%`,
            decided: `${r.Status__c} by ${r.Approved_By__r ? r.Approved_By__r.Name : 'unknown'}, ${when(r.Reviewed_At__c)}${r.Decision_Reason__c ? `. Reason: ${r.Decision_Reason__c}` : ''}`
        };
    }
    edit(event) {
        const { id, field } = event.target.dataset;
        const value = event.detail.value;
        this.items = this.items.map((r) => (r.Id === id ? { ...r, [field]: value } : r));
    }
    async decide(event) {
        const { id, approve } = event.target.dataset;
        const r = this.items.find((i) => i.Id === id);
        await this.run(async () => {
            await decideRecommendation({
                recommendationId: id, approve: approve === 'yes', editedText: r.editable ? r.text : null,
                faultType: r.isTriage ? r.faultType : null, priority: r.isTriage ? r.priority : null, reason: r.reason || null
            });
            toast(this, approve === 'yes' ? 'Approved' : 'Rejected', '');
            this.dispatchEvent(new CustomEvent('decided', { detail: { type: r.Recommendation_Type__c, text: approve === 'yes' ? r.text : null } }));
        });
    }
    async request(event) {
        const taskType = event.target.dataset.task;
        await this.run(async () => {
            const ready = await requestDraft({ workOrderId: this.recordId, taskType, notes: this.notes || null });
            if (!ready) {
                toast(this, 'Writing the draft', 'It will appear here in a few seconds.', 'info');
                // eslint-disable-next-line @lwc/lwc/no-async-operation
                setTimeout(() => this.load(), 8000);
            }
        });
    }
    async run(work) {
        this.busy = true;
        try {
            await work();
            if (this.recordId) await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            await this.load();
        } catch (e) {
            toast(this, 'Nothing was changed', errorText(e), 'error');
        }
        this.busy = false;
    }
    get title() {
        return this.recordId ? 'AI suggestions' : 'Suggestions waiting for review';
    }
    get empty() {
        return this.loaded && !this.error && !this.items.length;
    }
}
