import { LightningElement, api, wire } from 'lwc';
import { getRecord } from 'lightning/uiRecordApi';
import canDispatch from '@salesforce/customPermission/SG_Dispatch';
import getParts from '@salesforce/apex/SG_WorkspaceController.getParts';
import reserveParts from '@salesforce/apex/SG_WorkspaceController.reserveParts';
import { errorText, toast } from 'c/sgUtils';

const FINISHED = ['Completed', 'Closed', 'Canceled', 'Cannot Complete'];
const BADGES = { Reserved: 'slds-theme_success', Short: 'slds-theme_error' };

export default class PartsAvailability extends LightningElement {
    @api recordId;
    lines = [];
    error;
    loaded = false;
    busy = false;
    finished = false;

    @wire(getRecord, { recordId: '$recordId', fields: ['WorkOrder.LastModifiedDate', 'WorkOrder.Status'] })
    changed({ data }) {
        if (!data) return;
        this.finished = FINISHED.includes(data.fields.Status.value);
        this.load();
    }
    async load() {
        try {
            this.lines = (await getParts({ workOrderId: this.recordId })).map((l) => ({ ...l, badgeClass: `slds-badge ${BADGES[l.status] || ''}` }));
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
        this.loaded = true;
    }
    async reserve() {
        this.busy = true;
        try {
            const short = await reserveParts({ workOrderId: this.recordId });
            if (short.length) toast(this, 'Some parts are short', `${short.join(', ')}. A replenishment suggestion is waiting in AI Review.`, 'warning');
            else toast(this, 'Parts reserved', '');
            await this.load();
        } catch (e) {
            toast(this, 'Parts not reserved', errorText(e), 'error');
        }
        this.busy = false;
    }
    get canReserve() {
        return canDispatch && !this.finished && this.lines.some((l) => l.status !== 'Reserved');
    }
    get empty() {
        return this.loaded && !this.error && !this.lines.length;
    }
}
