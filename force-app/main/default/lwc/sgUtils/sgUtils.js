import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export function errorText(error) {
    const body = error && error.body;
    if (Array.isArray(body)) return body.map((e) => e.message).join(', ');
    return (body && body.message) || (error && error.message) || 'Something went wrong. Refresh the page and try again.';
}
export function toast(cmp, title, message, variant = 'success') {
    cmp.dispatchEvent(new ShowToastEvent({ title, message, variant }));
}
export function when(value) {
    if (!value) return 'Not set';
    return new Date(value).toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
}
/** Status text always appears next to the colour. */
export function badge(level) {
    const map = { Critical: 'slds-theme_error', High: 'slds-theme_warning', 'High Risk': 'slds-theme_warning', Watch: 'slds-badge_lightest', Healthy: 'slds-theme_success' };
    return `slds-badge ${map[level] || ''}`;
}
