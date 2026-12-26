import { LightningElement, api } from 'lwc';
import { subscribe, unsubscribe, onError } from 'lightning/empApi';
import getAlerts from '@salesforce/apex/SG_ConsoleController.getAlerts';
import acknowledgeAlert from '@salesforce/apex/SG_ConsoleController.acknowledge';
import { errorText, toast, when, badge } from 'c/sgUtils';

const CHANNEL = '/event/Asset_Risk_Alert__e';

export default class LiveAlertPanel extends LightningElement {
    alerts = [];
    error;
    live = false;
    loaded = false;
    subscription;

    connectedCallback() {
        this.refresh();
        this.listen();
    }
    disconnectedCallback() {
        if (this.subscription) unsubscribe(this.subscription, () => {});
    }
    async listen() {
        onError(() => {
            this.live = false;
        });
        try {
            this.subscription = await subscribe(CHANNEL, -1, () => {
                this.refresh();
                this.dispatchEvent(new CustomEvent('alert'));
            });
            this.live = true;
        } catch (e) {
            this.live = false;
        }
    }
    @api async refresh() {
        try {
            this.alerts = (await getAlerts()).map((a) => ({
                ...a,
                name: a.Asset__r.Name,
                label: `${a.Health_Status__c}, ${a.Risk_Score__c}`,
                badgeClass: `${badge(a.Health_Status__c)} slds-var-m-left_x-small`,
                time: `${a.Asset__r.Site__c || 'No site'}. Raised ${when(a.Alerted_At__c)}. Data: ${a.Data_Status__c}.`
            }));
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
        this.loaded = true;
    }
    async acknowledge(event) {
        try {
            await acknowledgeAlert({ healthId: event.target.dataset.id });
            await this.refresh();
        } catch (e) {
            toast(this, 'Alert not acknowledged', errorText(e), 'error');
        }
    }
    get empty() {
        return this.loaded && !this.error && !this.alerts.length;
    }
    get liveText() {
        return this.live ? 'Live' : 'Not live. Use Refresh.';
    }
}
