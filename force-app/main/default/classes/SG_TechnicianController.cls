/** Technician workbench. Every method checks that the job belongs to the caller. */
public without sharing class SG_TechnicianController {
    public class Job {
        @AuraEnabled public Id workOrderId;
        @AuraEnabled public String workOrderNumber;
        @AuraEnabled public String subject;
        @AuraEnabled public String status;
        @AuraEnabled public String priority;
        @AuraEnabled public String faultType;
        @AuraEnabled public String description;
        @AuraEnabled public String assetName;
        @AuraEnabled public String serialNumber;
        @AuraEnabled public String site;
        @AuraEnabled public Decimal latitude;
        @AuraEnabled public Decimal longitude;
        @AuraEnabled public Datetime scheduledStart;
        @AuraEnabled public Datetime scheduledEnd;
        @AuraEnabled public Datetime slaDue;
        @AuraEnabled public String notes;
        @AuraEnabled public List<String> checked;
    }
    public class Workbench {
        @AuraEnabled public Boolean isDispatcher;
        @AuraEnabled public Id resourceId;
        @AuraEnabled public String technicianName;
        @AuraEnabled public List<ServiceResource> technicians = new List<ServiceResource>();
        @AuraEnabled public List<Job> jobs = new List<Job>();
        @AuraEnabled public List<String> safetyChecklist = SG_Config.SAFETY_CHECKLIST;
    }

    /** Dispatchers can look at any technician's day. Technicians always get their own. */
    @AuraEnabled
    public static Workbench getWorkbench(Id resourceId) {
        Workbench b = new Workbench();
        b.isDispatcher = SG_Access.isDispatcher();
        if (!b.isDispatcher && !SG_Access.isTechnician()) throw SG_Access.error('You need the SmartGrid Technician permission set to open this page.');
        if (b.isDispatcher) {
            b.technicians = [SELECT Id, Name FROM ServiceResource WHERE SmartGrid_Technician__c = true AND IsActive = true ORDER BY Name];
        }
        List<ServiceResource> mine = b.isDispatcher && resourceId != null
            ? [SELECT Id, Name FROM ServiceResource WHERE Id = :resourceId AND SmartGrid_Technician__c = true]
            : [SELECT Id, Name FROM ServiceResource WHERE RelatedRecordId = :UserInfo.getUserId() AND IsActive = true LIMIT 1];
        if (mine.isEmpty() && !b.technicians.isEmpty()) mine.add(b.technicians[0]);
        if (mine.isEmpty()) return b;
        b.resourceId = mine[0].Id;
        b.technicianName = mine[0].Name;

        Map<Id, ServiceAppointment> visits = new Map<Id, ServiceAppointment>();
        for (AssignedResource a : [
            SELECT ServiceAppointment.ParentRecordId, ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime FROM AssignedResource
            WHERE ServiceResourceId = :b.resourceId AND ServiceAppointment.Status NOT IN ('Canceled', 'Cannot Complete')
                AND ServiceAppointment.SchedStartTime >= :System.now().addDays(-7)
            ORDER BY ServiceAppointment.SchedStartTime LIMIT 200
        ]) visits.put(a.ServiceAppointment.ParentRecordId, a.ServiceAppointment);
        for (WorkOrder w : [
            SELECT Id, WorkOrderNumber, Subject, Status, Priority, Fault_Type__c, Description, SLA_Due__c, Completion_Notes__c, Safety_Checklist__c,
                Asset.Name, Asset.SerialNumber, Asset.Site__c, Asset.Site_Latitude__c, Asset.Site_Longitude__c
            FROM WorkOrder WHERE Id IN :visits.keySet() AND SmartGrid_Job__c = true AND Status IN ('Scheduled', 'Dispatched', 'In Progress', 'Completed')
        ]) {
            Job j = new Job();
            j.workOrderId = w.Id; j.workOrderNumber = w.WorkOrderNumber; j.subject = w.Subject; j.status = w.Status; j.priority = w.Priority;
            j.faultType = w.Fault_Type__c; j.description = w.Description; j.slaDue = w.SLA_Due__c; j.notes = w.Completion_Notes__c;
            j.assetName = w.Asset.Name; j.serialNumber = w.Asset.SerialNumber; j.site = w.Asset.Site__c;
            j.latitude = w.Asset.Site_Latitude__c; j.longitude = w.Asset.Site_Longitude__c;
            j.scheduledStart = visits.get(w.Id).SchedStartTime; j.scheduledEnd = visits.get(w.Id).SchedEndTime;
            j.checked = w.Safety_Checklist__c == null ? new List<String>() : w.Safety_Checklist__c.split('\n');
            b.jobs.add(j);
        }
        return b;
    }

    @AuraEnabled
    public static void startJob(Id workOrderId, List<String> checked) {
        SG_Access.requireJobAccess(workOrderId);
        if (!allChecked(checked)) throw SG_Access.error('Finish every safety check before you start work.');
        try {
            update new WorkOrder(Id = workOrderId, Safety_Checklist__c = String.join(checked, '\n'), Safety_Checklist_Complete__c = true);
            SG_WorkOrderService.move(workOrderId, 'In Progress', 'In Progress');
        } catch (DmlException e) {
            throw SG_Access.error(e.getDmlMessage(0));
        }
    }
    @AuraEnabled
    public static void saveNotes(Id workOrderId, String notes) {
        SG_Access.requireJobAccess(workOrderId);
        if (SG_Config.CLOSED_STATUSES.contains([SELECT Status FROM WorkOrder WHERE Id = :workOrderId].Status)) throw SG_Access.error('This job is already finished.');
        update new WorkOrder(Id = workOrderId, Completion_Notes__c = notes);
    }
    @AuraEnabled
    public static void completeJob(Id workOrderId, String notes, Integer manualMinutes) {
        SG_Access.requireJobAccess(workOrderId);
        if (String.isBlank(notes)) throw SG_Access.error('Add completion notes first.');
        if (manualMinutes != null && manualMinutes < 0) throw SG_Access.error('Admin minutes cannot be negative.');
        Savepoint sp = Database.setSavepoint();
        try {
            update new WorkOrder(Id = workOrderId, Completion_Notes__c = notes, Manual_Minutes__c = manualMinutes);
            SG_WorkOrderService.move(workOrderId, 'Completed', 'Completed');
        } catch (DmlException e) {
            Database.rollback(sp);
            throw SG_Access.error(e.getDmlMessage(0));
        }
    }
    private static Boolean allChecked(List<String> checked) {
        return checked != null && new Set<String>(checked).containsAll(SG_Config.SAFETY_CHECKLIST);
    }
}
