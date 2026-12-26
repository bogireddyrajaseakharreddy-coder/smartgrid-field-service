import { LightningElement, api, wire } from 'lwc';
import { getRecord } from 'lightning/uiRecordApi';
import getTimeline from '@salesforce/apex/SG_WorkspaceController.getTimeline';
import { errorText, when } from 'c/sgUtils';

export default class WorkOrderTimeline extends LightningElement {
    @api recordId;
    items = [];
    error;

    @wire(getRecord, { recordId: '$recordId', fields: ['WorkOrder.LastModifiedDate'] })
    changed({ data }) {
        if (data) this.load();
    }
    async load() {
        try {
            this.items = (await getTimeline({ workOrderId: this.recordId })).map((i) => ({ ...i, time: when(i.at) }));
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
    }
}
