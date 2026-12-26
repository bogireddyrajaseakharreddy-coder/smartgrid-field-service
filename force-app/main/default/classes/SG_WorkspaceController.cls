/** Data and actions for the asset and work order pages. */
public without sharing class SG_WorkspaceController {
    public class Health {
        @AuraEnabled public Id assetId;
        @AuraEnabled public String assetName;
        @AuraEnabled public Asset_Health__c record;
    }
    public class Point {
        @AuraEnabled public Datetime at;
        @AuraEnabled public Decimal value;
        @AuraEnabled public String quality;
    }
    public class Series {
        @AuraEnabled public String metric;
        @AuraEnabled public String unit;
        @AuraEnabled public Decimal warning;
        @AuraEnabled public Decimal high;
        @AuraEnabled public Decimal critical;
        @AuraEnabled public List<Point> points = new List<Point>();
    }
    public class TimelineItem implements Comparable {
        @AuraEnabled public String id;
        @AuraEnabled public Datetime at;
        @AuraEnabled public String title;
        @AuraEnabled public String detail;
        @AuraEnabled public String icon;
        public TimelineItem(String id, Datetime at, String title, String detail, String icon) {
            this.id = id; this.at = at; this.title = title; this.detail = detail; this.icon = icon;
        }
        public Integer compareTo(Object o) {
            Long other = ((TimelineItem) o).at.getTime();
            return at.getTime() == other ? 0 : at.getTime() > other ? -1 : 1;
        }
    }
    public class Assignment {
        @AuraEnabled public String status;
        @AuraEnabled public Boolean isSmartGrid;
        @AuraEnabled public Boolean canAssign;
        @AuraEnabled public Boolean isDispatcher;
        @AuraEnabled public String assignedTo;
        @AuraEnabled public Datetime assignedStart;
        @AuraEnabled public List<SG_TechnicianMatcher.Candidate> candidates;
    }

    private static Id assetIdFor(Id recordId) {
        if (recordId.getSObjectType() == WorkOrder.SObjectType) {
            SG_Access.requireJobAccess(recordId);
            return [SELECT AssetId FROM WorkOrder WHERE Id = :recordId].AssetId;
        }
        if (SG_Access.isDispatcher()) return recordId;
        // A technician may open only the assets on their own jobs.
        if (SG_Access.isTechnician()) {
            for (WorkOrder w : [SELECT Id FROM WorkOrder WHERE AssetId = :recordId AND SmartGrid_Job__c = true ORDER BY CreatedDate DESC LIMIT 20]) {
                if (SG_Access.isAssigned(w.Id, UserInfo.getUserId())) return recordId;
            }
        }
        throw SG_Access.error('You do not have access to this asset.');
    }

    @AuraEnabled
    public static Health getHealth(Id recordId) {
        Health h = new Health();
        h.assetId = assetIdFor(recordId);
        if (h.assetId == null) return h;
        h.assetName = [SELECT Name FROM Asset WHERE Id = :h.assetId].Name;
        for (Asset_Health__c r : [
            SELECT Id, Risk_Score__c, Health_Status__c, Reason__c, Predicted_Failure_Window__c, Calculated_At__c, Last_Reading_At__c,
                Data_Status__c, Rule_Version__c, Acknowledged_At__c, Acknowledged_By__r.Name
            FROM Asset_Health__c WHERE Asset__c = :h.assetId LIMIT 1
        ]) h.record = r;
        return h;
    }

    @AuraEnabled
    public static List<Series> getTrend(Id recordId) {
        Id assetId = assetIdFor(recordId);
        Map<String, Series> series = new Map<String, Series>();
        for (SG_Sensor_Reading__c r : [
            SELECT Metric__c, Value__c, Captured_At__c, Quality_Status__c FROM SG_Sensor_Reading__c
            WHERE Asset__c = :assetId ORDER BY Captured_At__c DESC LIMIT 120
        ]) {
            if (!series.containsKey(r.Metric__c)) {
                SG_Risk_Threshold__mdt t = SG_Config.thresholds.get(r.Metric__c);
                Series s = new Series();
                s.metric = r.Metric__c;
                s.unit = t.Unit__c;
                s.warning = t.Warning__c;
                s.high = t.High__c;
                s.critical = t.Critical__c;
                series.put(r.Metric__c, s);
            }
            Point p = new Point();
            p.at = r.Captured_At__c;
            p.value = r.Value__c;
            p.quality = r.Quality_Status__c;
            List<Point> points = series.get(r.Metric__c).points;
            if (points.isEmpty()) points.add(p); else points.add(0, p);
        }
        return series.values();
    }

    @AuraEnabled
    public static Assignment getAssignment(Id workOrderId) {
        SG_Access.requireJobAccess(workOrderId);
        WorkOrder w = [SELECT Status, SmartGrid_Job__c FROM WorkOrder WHERE Id = :workOrderId];
        Assignment a = new Assignment();
        a.status = w.Status;
        a.isSmartGrid = w.SmartGrid_Job__c;
        a.isDispatcher = SG_Access.isDispatcher();
        a.canAssign = a.isSmartGrid && a.isDispatcher && w.Status == 'Awaiting Approval';
        for (AssignedResource r : [
            SELECT ServiceResource.Name, ServiceAppointment.SchedStartTime FROM AssignedResource
            WHERE ServiceAppointmentId IN (SELECT Id FROM ServiceAppointment WHERE ParentRecordId = :workOrderId AND Status != 'Canceled')
            ORDER BY CreatedDate DESC LIMIT 1
        ]) {
            a.assignedTo = r.ServiceResource.Name;
            a.assignedStart = r.ServiceAppointment.SchedStartTime;
        }
        a.candidates = a.isSmartGrid && a.isDispatcher && a.assignedTo == null
            ? SG_TechnicianMatcher.rank(workOrderId) : new List<SG_TechnicianMatcher.Candidate>();
        return a;
    }

    @AuraEnabled
    public static void assignTechnician(Id workOrderId, Id resourceId, String overrideReason) {
        SG_Access.requireDispatcher();
        Savepoint sp = Database.setSavepoint();
        try {
            SG_TechnicianMatcher.assign(workOrderId, resourceId, overrideReason);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        } catch (Exception e) {
            Database.rollback(sp);
            throw SG_Access.error(friendly(e));
        }
    }

    @AuraEnabled
    public static void changeStatus(Id workOrderId, String action) {
        SG_Access.requireDispatcher();
        try {
            if (action == 'dispatch') SG_WorkOrderService.move(workOrderId, 'Dispatched', 'Dispatched');
            else if (action == 'close') SG_WorkOrderService.move(workOrderId, 'Closed', null);
            else if (action == 'cancel') SG_WorkOrderService.move(workOrderId, 'Canceled', 'Canceled');
            else throw SG_Access.error('Unknown action.');
        } catch (DmlException e) {
            throw SG_Access.error(friendly(e));
        }
    }

    @AuraEnabled
    public static List<SG_PartsService.PartLine> getParts(Id workOrderId) {
        SG_Access.requireJobAccess(workOrderId);
        return SG_PartsService.lines(workOrderId);
    }
    @AuraEnabled
    public static List<String> reserveParts(Id workOrderId) {
        SG_Access.requireDispatcher();
        WorkOrder w = [SELECT Status, SmartGrid_Job__c FROM WorkOrder WHERE Id = :workOrderId];
        if (!w.SmartGrid_Job__c || SG_Config.CLOSED_STATUSES.contains(w.Status)) throw SG_Access.error('Parts can be reserved only for open SmartGrid jobs.');
        return SG_PartsService.reserve(workOrderId);
    }

    @AuraEnabled
    public static List<TimelineItem> getTimeline(Id workOrderId) {
        SG_Access.requireJobAccess(workOrderId);
        List<TimelineItem> items = new List<TimelineItem>();
        WorkOrder w = [
            SELECT Id, CreatedDate, CreatedBy.Name, Approved_At__c, Approved_By__r.Name, Completed_At__c, SLA_Due__c, SLA_Breached__c, Status, AssetId
            FROM WorkOrder WHERE Id = :workOrderId
        ];
        items.add(new TimelineItem('created', w.CreatedDate, 'Job created', 'By ' + w.CreatedBy.Name, 'standard:work_order'));
        if (w.Approved_At__c != null) items.add(new TimelineItem('approved', w.Approved_At__c, 'Assignment approved', 'By ' + w.Approved_By__r.Name, 'standard:approval'));
        if (w.Completed_At__c != null) items.add(new TimelineItem('completed', w.Completed_At__c, 'Job completed', w.SLA_Breached__c ? 'After the SLA' : 'Within the SLA', 'standard:task2'));
        for (ServiceAppointment s : [
            SELECT Id, AppointmentNumber, SchedStartTime, ActualStartTime, Status FROM ServiceAppointment WHERE ParentRecordId = :workOrderId
        ]) {
            if (s.ActualStartTime != null) items.add(new TimelineItem(s.Id + 'a', s.ActualStartTime, 'Technician started work', s.AppointmentNumber, 'standard:service_appointment'));
        }
        for (SG_AI_Audit_Log__c l : [
            SELECT Id, Logged_At__c, Task_Type__c, User_Decision__c, Model__c, Decided_At__c, Decided_By__r.Name, Final_Action__c
            FROM SG_AI_Audit_Log__c WHERE Recommendation__r.Work_Order__c = :workOrderId ORDER BY Logged_At__c DESC LIMIT 50
        ]) {
            items.add(new TimelineItem(l.Id, l.Logged_At__c, l.Task_Type__c + ' suggested', 'Source: ' + l.Model__c, 'standard:bot'));
            if (l.Decided_At__c != null) items.add(new TimelineItem(l.Id + 'd', l.Decided_At__c, l.Task_Type__c + ' ' + l.User_Decision__c.toLowerCase(), 'By ' + l.Decided_By__r.Name + '. ' + l.Final_Action__c, 'standard:user'));
        }
        items.sort();
        return items;
    }

    @AuraEnabled
    public static List<AI_Recommendation__c> getRecommendations(Id workOrderId) {
        if (workOrderId == null) SG_Access.requireDispatcher(); else SG_Access.requireJobAccess(workOrderId);
        String query = 'SELECT Id, Name, Recommendation_Type__c, Recommendation__c, Explanation__c, Evidence__c, Confidence__c, Payload__c, Status__c, '
            + 'Approved_By__r.Name, Reviewed_At__c, Decision_Reason__c, Model__c, CreatedDate, Work_Order__c, Work_Order__r.WorkOrderNumber, '
            + 'Work_Order__r.Subject, Asset__r.Name FROM AI_Recommendation__c WHERE '
            + (workOrderId == null ? 'Status__c = \'Pending\'' : 'Work_Order__c = :workOrderId AND Status__c != \'Superseded\'')
            + ' ORDER BY CreatedDate DESC LIMIT 100';
        return Database.query(query);
    }
    @AuraEnabled
    public static void decide(Id recommendationId, Boolean approve, String editedText, String faultType, String priority, String reason) {
        Savepoint sp = Database.setSavepoint();
        try {
            SG_RecommendationService.decide(recommendationId, approve, editedText, faultType, priority, reason);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw SG_Access.error(friendly(e));
        }
    }
    /** Returns true if the draft is ready now, false if it is being written in the background. */
    @AuraEnabled
    public static Boolean requestDraft(Id workOrderId, String taskType, String notes) {
        SG_Access.requireJobAccess(workOrderId);
        if (SG_Config.useExternalAI()) {
            if (!SG_AIService.ON_DEMAND.contains(taskType)) throw SG_Access.error('This type of draft is not available.');
            System.enqueueJob(new SG_AIJob(workOrderId, taskType, notes));
            return false;
        }
        SG_AIService.draft(workOrderId, taskType, notes);
        return true;
    }
    @AuraEnabled(cacheable=true)
    public static List<String> getFaultTypes() {
        return new List<String>(SG_Config.faultRules.keySet());
    }
    public static String friendly(Exception e) {
        return e instanceof DmlException ? ((DmlException) e).getDmlMessage(0) : e.getMessage();
    }
}
