import { LightningElement, api } from 'lwc';
import getTrend from '@salesforce/apex/SG_WorkspaceController.getTrend';
import { errorText, when } from 'c/sgUtils';

export default class AssetTrendChart extends LightningElement {
    @api recordId;
    charts = [];
    error;
    loaded = false;
    showTable = false;

    connectedCallback() {
        this.load();
    }
    async load() {
        this.error = undefined;
        try {
            this.charts = (await getTrend({ recordId: this.recordId })).map((s) => this.build(s));
        } catch (e) {
            this.error = errorText(e);
        }
        this.loaded = true;
    }
    build(s) {
        // Suspect readings are in the table but not on the line, because they are not scored.
        const pts = s.points.filter((p) => p.quality !== 'Suspect').slice(-30);
        const values = pts.map((p) => p.value);
        const max = Math.ceil(Math.max(s.critical, ...values) * 1.05);
        const min = Math.floor(Math.min(0, ...values));
        const times = pts.map((p) => new Date(p.at).getTime());
        const t0 = Math.min(...times);
        const span = Math.max(1, Math.max(...times) - t0);
        const x = (t) => (pts.length === 1 ? 272 : 44 + ((t - t0) / span) * 456);
        const y = (v) => 150 - ((v - min) / (max - min)) * 136;
        const dots = pts.map((p, i) => ({ key: `d${i}`, x: x(times[i]).toFixed(1), y: y(p.value).toFixed(1), tip: `${p.value} ${s.unit}, ${when(p.at)}` }));
        const name = s.metric.charAt(0).toUpperCase() + s.metric.slice(1);
        const latest = values[values.length - 1];
        return {
            metric: s.metric,
            title: `${name} (${s.unit})`,
            min, max, dots,
            path: dots.map((d) => `${d.x},${d.y}`).join(' '),
            from: pts.length ? when(pts[0].at) : '',
            to: pts.length > 1 ? when(pts[pts.length - 1].at) : '',
            lines: [['Warning', s.warning], ['High', s.high], ['Critical', s.critical]].map(([n, v]) => ({ name: n, y: y(v), labelY: y(v) + 4, label: `${n} ${v}` })),
            summary: `${name}: latest ${latest} ${s.unit}. Warning ${s.warning}, high ${s.high}, critical ${s.critical}.`,
            rows: [...s.points].reverse().map((p, i) => ({ key: `r${i}`, time: when(p.at), value: `${p.value} ${s.unit}`, quality: p.quality }))
        };
    }
    toggleTable() {
        this.showTable = !this.showTable;
    }
    get toggleLabel() {
        return this.showTable ? 'Show charts' : 'Show table';
    }
    get empty() {
        return this.loaded && !this.error && !this.charts.length;
    }
}
