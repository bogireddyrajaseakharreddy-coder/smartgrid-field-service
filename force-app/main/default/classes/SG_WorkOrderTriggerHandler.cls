/** Keeps stock and completion time right however the status was changed. Ignores non-SmartGrid jobs. */
public without sharing class SG_WorkOrderTriggerHandler {
    public static void beforeUpdate(List<WorkOrder> rows, Map<Id, WorkOrder> old) {
        for (WorkOrder w : rows) {
            if (!w.SmartGrid_Job__c || w.Status == old.get(w.Id).Status) continue;
            if (w.Status == 'Completed') {
                w.Completed_At__c = System.now();
                if (w.SLA_Due__c != null && w.Completed_At__c > w.SLA_Due__c) w.SLA_Breached__c = true;
            } else if (w.Status == 'In Progress' && old.get(w.Id).Status == 'Completed') {
                w.Completed_At__c = null;
            }
        }
    }
    public static void afterUpdate(List<WorkOrder> rows, Map<Id, WorkOrder> old) {
        Set<Id> completed = new Set<Id>(), released = new Set<Id>();
        for (WorkOrder w : rows) {
            if (!w.SmartGrid_Job__c || w.Status == old.get(w.Id).Status) continue;
            if (w.Status == 'Completed') completed.add(w.Id);
            else if (w.Status == 'Canceled' || w.Status == 'Cannot Complete') released.add(w.Id);
        }
        if (!completed.isEmpty()) SG_PartsService.consume(completed);
        if (!released.isEmpty()) SG_PartsService.release(released);
    }
}
