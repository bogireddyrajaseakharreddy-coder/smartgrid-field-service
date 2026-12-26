import { LightningElement } from 'lwc';
import getTower from '@salesforce/apex/SG_ConsoleController.getTower';
import createServiceRequest from '@salesforce/apex/SG_ConsoleController.createServiceRequest';
import simulateReading from '@salesforce/apex/SG_ConsoleController.simulateReading';
import loadDemoData from '@salesforce/apex/SG_ConsoleController.loadDemoData';
import { errorText, toast, when, badge } from 'c/sgUtils';

const EMPTY_FORM = { asset: undefined, subject: '', details: '', priority: 'Medium', metric: 'temperature', value: 92 };

export default class ControlTower extends LightningElement {
    tower;
    error;
    busy = true;
    showMap = false;
    dialog;
    form = { ...EMPTY_FORM };
    priorityOptions = ['Low', 'Medium', 'High'].map((v) => ({ label: v, value: v }));
    metricOptions = [{ label: 'Temperature (C)', value: 'temperature' }, { label: 'Vibration (mm/s)', value: 'vibration' }, { label: 'Current (% rated)', value: 'current' }];

    connectedCallback() {
        this.load();
    }
    async load() {
        this.busy = true;
        try {
            this.tower = await getTower();
            this.error = undefined;
            const alerts = this.template.querySelector('c-live-alert-panel');
            if (alerts) alerts.refresh();
        } catch (e) {
            this.error = errorText(e);
        }
        this.busy = false;
    }
    alertArrived() {
        // The case and the job are created just after the alert, so wait a moment before reloading.
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => this.load(), 4000);
    }
    get ready() {
        return this.tower && this.tower.hasData;
    }
    get noData() {
        return this.tower && !this.tower.hasData;
    }
    get kpis() {
        const t = this.tower;
        return [['Open jobs', t.openJobs], ['High priority, unassigned', t.unassignedHigh], ['SLA at risk or late', t.slaRisk], ['Overdue visits', t.overdueVisits], ['Parts at reorder point', t.partShortages], ['High-risk assets', t.highRiskAssets]].map(([label, value]) => ({ label, value }));
    }
    get jobs() {
        const now = Date.now();
        return this.tower.jobs.map((j) => {
            const late = j.SLA_Due__c && new Date(j.SLA_Due__c).getTime() < now;
            return { ...j, url: `/${j.Id}`, assetName: j.Asset ? j.Asset.Name : '', badgeClass: badge(j.Priority), sla: `${late ? 'Late: ' : ''}${when(j.SLA_Due__c)}`, slaClass: late ? 'slds-text-color_error' : '' };
        });
    }
    get noJobs() {
        return !this.tower.jobs.length;
    }
    get markers() {
        return this.tower.jobs
            .filter((j) => j.Asset && j.Asset.Site_Latitude__c)
            .map((j) => ({ location: { Latitude: j.Asset.Site_Latitude__c, Longitude: j.Asset.Site_Longitude__c }, title: `${j.WorkOrderNumber}: ${j.Asset.Name}`, description: `${j.Priority}, ${j.Status}` }));
    }
    get viewLabel() {
        return this.showMap ? 'Show list' : 'Show map';
    }
    get technicians() {
        return this.tower.technicians.map((t) => ({ ...t, bar: Math.min(100, t.utilisation), label: `${t.bookedHours} h, ${t.openJobs} open` }));
    }
    get assetOptions() {
        return this.tower.assets.map((a) => ({ label: `${a.Name} (${a.External_Asset_Id__c})`, value: a.Id }));
    }
    get isRequest() {
        return this.dialog === 'request';
    }
    get dialogTitle() {
        return this.isRequest ? 'New service request' : 'Simulate a sensor reading';
    }
    get dialogAction() {
        return this.isRequest ? 'Create request' : 'Send reading';
    }
    toggleView() {
        this.showMap = !this.showMap;
    }
    openRequest() {
        this.open('request');
    }
    openSimulator() {
        this.open('simulate');
    }
    open(kind) {
        if (!this.ready) return;
        this.form = { ...EMPTY_FORM, asset: this.tower.assets[0].Id };
        this.dialog = kind;
    }
    closeDialog() {
        this.dialog = undefined;
    }
    dialogKey(event) {
        if (event.key === 'Escape') this.closeDialog();
    }
    setField(event) {
        this.form = { ...this.form, [event.target.name]: event.detail.value };
    }
    async submitDialog() {
        const fields = [...this.template.querySelectorAll('section lightning-input, section lightning-combobox, section lightning-textarea')];
        if (!fields.map((f) => f.reportValidity()).every(Boolean)) return;
        const f = this.form;
        this.busy = true;
        try {
            if (this.isRequest) {
                await createServiceRequest({ assetId: f.asset, subject: f.subject, details: f.details, priority: f.priority });
                toast(this, 'Request created', 'If the asset already had an open job, that job was marked for review.');
            } else {
                const asset = this.tower.assets.find((a) => a.Id === f.asset);
                await simulateReading({ assetExternalId: asset.External_Asset_Id__c, metric: f.metric, value: Number(f.value) });
                toast(this, 'Reading stored', 'If it is high, an alert and a job appear in a few seconds.');
                this.alertArrived();
            }
            this.dialog = undefined;
            await this.load();
        } catch (e) {
            toast(this, 'Not saved', errorText(e), 'error');
        }
        this.busy = false;
    }
    async loadDemo() {
        this.busy = true;
        try {
            toast(this, 'Demo data', await loadDemoData());
            await this.load();
        } catch (e) {
            toast(this, 'Demo data not loaded', errorText(e), 'error');
        }
        this.busy = false;
    }
}
