import { LightningElement } from 'lwc';
import getManagement from '@salesforce/apex/SG_ConsoleController.getManagement';
import { errorText } from 'c/sgUtils';

const show = (v, unit = '') => (v === undefined || v === null ? 'No data yet' : `${v}${unit}`);

export default class ManagementDashboard extends LightningElement {
    data;
    error;

    connectedCallback() {
        this.load();
    }
    async load() {
        try {
            this.data = await getManagement();
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
    }
    get kpis() {
        const d = this.data;
        const cost = new Intl.NumberFormat('en-GB', { maximumFractionDigits: 0 }).format(d.openCost);
        return [
            { label: 'SLA attainment', value: show(d.slaAttainment, '%'), note: `${d.completed} completed jobs` },
            { label: 'First-time fix', value: show(d.firstTimeFix, '%'), note: 'No repeat visit within 30 days' },
            { label: 'Time to assign', value: show(d.hoursToAssign, ' h'), note: 'Average, from job created' },
            { label: 'Overdue jobs', value: d.overdue, note: 'Open and past the SLA' },
            { label: 'Estimated cost, open jobs', value: cost, note: 'Labour and parts, in the org currency' },
            { label: 'Technician utilisation', value: `${d.utilisation}%`, note: 'Next 7 days' },
            { label: 'High-risk assets', value: d.highRiskAssets, note: 'High Risk or Critical now' },
            { label: 'Admin minutes, with AI summary', value: show(d.minutesWithAI), note: `Average of ${d.jobsWithAI} jobs` },
            { label: 'Admin minutes, without', value: show(d.minutesWithoutAI), note: `Average of ${d.jobsWithoutAI} jobs` }
        ];
    }
    get tasks() {
        return this.data.tasks.map((t) => ({ ...t, accepted: show(t.acceptance, '%') }));
    }
    get noTasks() {
        return !this.data.tasks.length;
    }
}
