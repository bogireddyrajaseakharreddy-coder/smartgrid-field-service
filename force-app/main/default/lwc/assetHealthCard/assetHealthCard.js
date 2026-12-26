import { LightningElement, api } from 'lwc';
import getHealth from '@salesforce/apex/SG_WorkspaceController.getHealth';
import { errorText, when, badge } from 'c/sgUtils';

export default class AssetHealthCard extends LightningElement {
    @api recordId;
    health;
    error;
    loading = true;

    connectedCallback() {
        this.load();
    }
    async load() {
        this.loading = true;
        this.error = undefined;
        try {
            this.health = (await getHealth({ recordId: this.recordId })).record;
        } catch (e) {
            this.error = errorText(e);
        }
        this.loading = false;
    }
    get empty() {
        return !this.loading && !this.error && !this.health;
    }
    get badgeClass() {
        return badge(this.health.Health_Status__c);
    }
    get lastReading() {
        return when(this.health.Last_Reading_At__c);
    }
}
