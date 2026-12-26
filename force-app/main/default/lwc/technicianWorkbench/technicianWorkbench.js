import { LightningElement } from 'lwc';
import getWorkbench from '@salesforce/apex/SG_TechnicianController.getWorkbench';
import startJob from '@salesforce/apex/SG_TechnicianController.startJob';
import saveNotes from '@salesforce/apex/SG_TechnicianController.saveNotes';
import completeJob from '@salesforce/apex/SG_TechnicianController.completeJob';
import { errorText, toast, when, badge } from 'c/sgUtils';

export default class TechnicianWorkbench extends LightningElement {
    bench;
    error;
    busy = true;
    jobId;
    checked = [];
    notes = '';
    minutes;
    listening = false;
    photoTypes = ['.jpg', '.jpeg', '.png'];
    recogniser;

    connectedCallback() {
        this.load();
    }
    disconnectedCallback() {
        if (this.recogniser) this.recogniser.stop();
    }
    async load(resourceId) {
        this.busy = true;
        try {
            this.bench = await getWorkbench({ resourceId: resourceId || (this.bench && this.bench.resourceId) || null });
            this.error = undefined;
        } catch (e) {
            this.error = errorText(e);
        }
        this.busy = false;
    }
    get heading() {
        return this.bench && this.bench.technicianName ? `Jobs for ${this.bench.technicianName}` : 'My jobs';
    }
    get showPicker() {
        return this.bench && this.bench.isDispatcher && this.bench.technicians.length && !this.jobId;
    }
    get technicianOptions() {
        return this.bench.technicians.map((t) => ({ label: t.Name, value: t.Id }));
    }
    get jobs() {
        const order = { 'In Progress': 0, Dispatched: 1, Scheduled: 2, Completed: 3 };
        return ((this.bench && this.bench.jobs) || [])
            .map((j) => ({ ...j, badgeClass: badge(j.priority), visit: `${when(j.scheduledStart)} to ${when(j.scheduledEnd)}`, mapUrl: j.latitude ? `https://www.google.com/maps/dir/?api=1&destination=${j.latitude},${j.longitude}` : null }))
            .sort((a, b) => order[a.status] - order[b.status] || new Date(a.scheduledStart) - new Date(b.scheduledStart));
    }
    get job() {
        return this.jobs.find((j) => j.workOrderId === this.jobId);
    }
    get noJobs() {
        return this.bench && !this.jobs.length;
    }
    get safetyOptions() {
        return this.bench.safetyChecklist.map((v) => ({ label: v, value: v }));
    }
    get canStart() {
        return this.job.status === 'Dispatched';
    }
    get waiting() {
        return this.job.status === 'Scheduled';
    }
    get inProgress() {
        return this.job.status === 'In Progress';
    }
    get cannotStart() {
        return this.busy || this.checked.length < this.bench.safetyChecklist.length;
    }
    get canDictate() {
        return !!window.webkitSpeechRecognition;
    }
    get dictateLabel() {
        return this.listening ? 'Stop dictation' : 'Dictate notes';
    }
    pickTechnician(event) {
        this.load(event.detail.value);
    }
    openJob(event) {
        this.jobId = event.currentTarget.dataset.id;
        this.checked = this.job.checked;
        this.notes = this.job.notes || '';
        this.minutes = undefined;
    }
    back() {
        this.jobId = undefined;
        this.load();
    }
    setChecked(event) {
        this.checked = event.detail.value;
    }
    setNotes(event) {
        this.notes = event.detail.value;
    }
    setMinutes(event) {
        this.minutes = event.detail.value;
    }
    uploaded(event) {
        toast(this, 'Photos added', `${event.detail.files.length} uploaded`);
    }
    decided(event) {
        if (event.detail.type === 'Job Summary' && event.detail.text) this.notes = event.detail.text;
    }
    dictate() {
        if (this.listening) {
            this.recogniser.stop();
            return;
        }
        const failed = () => {
            this.listening = false;
            toast(this, 'Dictation is not available', 'Use the microphone on your keyboard instead.', 'warning');
        };
        try {
            this.recogniser = new window.webkitSpeechRecognition();
            this.recogniser.lang = 'en-GB';
            this.recogniser.onresult = (e) => {
                this.notes = `${this.notes} ${e.results[0][0].transcript}`.trim();
            };
            this.recogniser.onend = () => {
                this.listening = false;
            };
            this.recogniser.onerror = failed;
            this.recogniser.start();
            this.listening = true;
        } catch (e) {
            failed();
        }
    }
    async saveDraftNotes() {
        try {
            await saveNotes({ workOrderId: this.jobId, notes: this.notes });
        } catch (e) {
            toast(this, 'Notes not saved', errorText(e), 'error');
        }
    }
    start() {
        return this.run(() => startJob({ workOrderId: this.jobId, checked: this.checked }), 'Work started');
    }
    async complete() {
        const minutes = this.minutes === undefined || this.minutes === '' ? null : Math.round(Number(this.minutes));
        await this.run(() => completeJob({ workOrderId: this.jobId, notes: this.notes, manualMinutes: minutes }), 'Job completed');
        if (this.job && this.job.status === 'Completed') this.jobId = undefined;
    }
    async run(work, done) {
        this.busy = true;
        try {
            await work();
            toast(this, done, '');
            await this.load();
        } catch (e) {
            toast(this, 'Nothing was changed', errorText(e), 'error');
        }
        this.busy = false;
    }
}
