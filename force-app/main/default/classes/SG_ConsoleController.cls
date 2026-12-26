/** Control tower and management dashboard. Dispatchers only. */
public without sharing class SG_ConsoleController {
    public class Capacity {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Integer openJobs = 0;
        @AuraEnabled public Decimal bookedHours = 0;
        @AuraEnabled public Integer utilisation = 0;
    }
    public class Tower {
        @AuraEnabled public Integer openJobs = 0;
        @AuraEnabled public Integer unassignedHigh = 0;
        @AuraEnabled public Integer slaRisk = 0;
        @AuraEnabled public Integer overdueVisits = 0;
        @AuraEnabled public Integer partShortages = 0;
        @AuraEnabled public Integer highRiskAssets = 0;
        @AuraEnabled public List<WorkOrder> jobs;
        @AuraEnabled public List<Capacity> technicians;
        @AuraEnabled public List<Asset> assets;
        @AuraEnabled public Boolean hasData;
        @AuraEnabled public Datetime loadedAt = System.now();
    }

    @AuraEnabled
    public static Tower getTower() {
        SG_Access.requireDispatcher();
        Tower t = new Tower();
        t.jobs = [
            SELECT Id, WorkOrderNumber, Subject, Status, Priority, Fault_Type__c, SLA_Due__c, SLA_Breached__c, Risk_Score__c, Needs_Review__c, Review_Note__c,
                Repeat_Visit__c, Asset.Name, Asset.Site__c, Asset.Site_Latitude__c, Asset.Site_Longitude__c
            FROM WorkOrder WHERE SmartGrid_Job__c = true AND Status NOT IN :SG_Config.CLOSED_STATUSES ORDER BY SLA_Due__c LIMIT 200
        ];
        Datetime now = System.now();
        for (WorkOrder w : t.jobs) {
            t.openJobs++;
            Boolean unassigned = w.Status == 'New' || w.Status == 'Triage' || w.Status == 'Awaiting Approval';
            if (unassigned && (w.Priority == 'High' || w.Priority == 'Critical')) t.unassignedHigh++;
            // At risk: already late, or due within two hours.
            if (w.SLA_Due__c != null && w.SLA_Due__c < now.addHours(2)) t.slaRisk++;
        }
        Set<Id> jobIds = new Map<Id, WorkOrder>(t.jobs).keySet();
        t.overdueVisits = [
            SELECT COUNT() FROM ServiceAppointment
            WHERE ParentRecordId IN :jobIds AND SchedEndTime < :now AND Status NOT IN ('Completed', 'Canceled', 'Cannot Complete')
        ];
        for (ProductItem i : [SELECT QuantityOnHand, Reserved_Quantity__c, Reorder_Point__c FROM ProductItem WHERE Reorder_Point__c != null LIMIT 1000]) {
            if (i.QuantityOnHand - (i.Reserved_Quantity__c == null ? 0 : i.Reserved_Quantity__c) <= i.Reorder_Point__c) t.partShortages++;
        }
        t.highRiskAssets = [SELECT COUNT() FROM Asset_Health__c WHERE Health_Status__c IN :SG_RiskScoringService.ALERT_STATUSES];
        t.technicians = capacity();
        t.assets = [SELECT Id, Name, External_Asset_Id__c, Site__c FROM Asset WHERE External_Asset_Id__c != null ORDER BY Name LIMIT 200];
        t.hasData = !t.assets.isEmpty();
        return t;
    }

    /** Booked hours in the next 7 days against a 37.5 hour week. */
    private static List<Capacity> capacity() {
        Map<Id, Capacity> result = new Map<Id, Capacity>();
        for (ServiceResource r : [SELECT Id, Name FROM ServiceResource WHERE SmartGrid_Technician__c = true AND IsActive = true ORDER BY Name]) {
            Capacity c = new Capacity();
            c.id = r.Id;
            c.name = r.Name;
            result.put(r.Id, c);
        }
        for (AssignedResource a : [
            SELECT ServiceResourceId, ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime FROM AssignedResource
            WHERE ServiceResourceId IN :result.keySet() AND ServiceAppointment.Status NOT IN ('Canceled', 'Completed', 'Cannot Complete')
                AND ServiceAppointment.SchedStartTime >= :System.now().addDays(-1) AND ServiceAppointment.SchedStartTime <= :System.now().addDays(7)
        ]) {
            Capacity c = result.get(a.ServiceResourceId);
            c.openJobs++;
            c.bookedHours += (a.ServiceAppointment.SchedEndTime.getTime() - a.ServiceAppointment.SchedStartTime.getTime()) / 3600000.0;
        }
        for (Capacity c : result.values()) {
            c.bookedHours = c.bookedHours.setScale(1);
            c.utilisation = (c.bookedHours / 37.5 * 100).intValue();
        }
        return result.values();
    }

    @AuraEnabled
    public static List<Asset_Health__c> getAlerts() {
        SG_Access.requireDispatcher();
        return [
            SELECT Id, Asset__c, Asset__r.Name, Asset__r.Site__c, Risk_Score__c, Health_Status__c, Reason__c, Alerted_At__c, Data_Status__c
            FROM Asset_Health__c WHERE Health_Status__c IN :SG_RiskScoringService.ALERT_STATUSES AND Acknowledged_At__c = null
            ORDER BY Risk_Score__c DESC LIMIT 50
        ];
    }
    @AuraEnabled
    public static void acknowledge(Id healthId) {
        SG_Access.requireDispatcher();
        update new Asset_Health__c(Id = healthId, Acknowledged_At__c = System.now(), Acknowledged_By__c = UserInfo.getUserId());
    }
    @AuraEnabled
    public static void createServiceRequest(Id assetId, String subject, String details, String priority) {
        SG_Access.requireDispatcher();
        if (assetId == null || String.isBlank(subject)) throw SG_Access.error('Choose an asset and enter a subject.');
        Asset a = [SELECT Id, AccountId FROM Asset WHERE Id = :assetId AND External_Asset_Id__c != null];
        try {
            insert new Case(
                SmartGrid_Case__c = true, AssetId = a.Id, AccountId = a.AccountId, Subject = subject.left(255),
                Fault_Details__c = details, Priority = priority, Origin = 'Phone'
            );
        } catch (DmlException e) {
            throw SG_Access.error(e.getDmlMessage(0));
        }
    }
    /** Sends a demo reading through the same service as the REST endpoint. */
    @AuraEnabled
    public static String simulateReading(String assetExternalId, String metric, Decimal value) {
        SG_Access.requireDispatcher();
        SG_ReadingService.Result r = SG_ReadingService.ingest(new List<Object>{ new Map<String, Object>{
            'assetExternalId' => assetExternalId, 'metric' => metric, 'value' => value,
            'capturedAt' => System.now().formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''), 'source' => 'control-tower-simulator',
            'eventId' => UUID.randomUUID().toString()
        } })[0];
        if (r.status == 'rejected') throw SG_Access.error(r.message);
        return r.message;
    }
    @AuraEnabled
    public static String loadDemoData() {
        SG_Access.requireDispatcher();
        return SG_DemoData.load();
    }

    public class TaskMeasure {
        @AuraEnabled public String task;
        @AuraEnabled public Integer total = 0;
        @AuraEnabled public Integer approved = 0;
        @AuraEnabled public Integer edited = 0;
        @AuraEnabled public Integer rejected = 0;
        @AuraEnabled public Integer pending = 0;
        @AuraEnabled public Integer acceptance; // null until something is decided
    }
    public class Management {
        @AuraEnabled public Integer completed = 0;
        @AuraEnabled public Integer slaAttainment;
        @AuraEnabled public Integer firstTimeFix;
        @AuraEnabled public Decimal hoursToAssign;
        @AuraEnabled public Integer overdue = 0;
        @AuraEnabled public Decimal openCost = 0;
        @AuraEnabled public Integer utilisation = 0;
        @AuraEnabled public Integer highRiskAssets = 0;
        @AuraEnabled public Decimal minutesWithAI;
        @AuraEnabled public Integer jobsWithAI = 0;
        @AuraEnabled public Decimal minutesWithoutAI;
        @AuraEnabled public Integer jobsWithoutAI = 0;
        @AuraEnabled public List<TaskMeasure> tasks = new List<TaskMeasure>();
    }

    /** Last 90 days. Shows only what was measured: a value with no data stays empty. */
    @AuraEnabled
    public static Management getManagement() {
        SG_Access.requireDispatcher();
        Management m = new Management();
        Set<Id> drafted = new Set<Id>();
        for (AI_Recommendation__c r : [
            SELECT Work_Order__c FROM AI_Recommendation__c
            WHERE Recommendation_Type__c = 'Job Summary' AND Status__c = 'Approved' AND CreatedDate = LAST_N_DAYS:90 LIMIT 10000
        ]) drafted.add(r.Work_Order__c);
        Integer inSla = 0, assigned = 0;
        Decimal assignHours = 0, minutesAI = 0, minutesOther = 0;
        List<WorkOrder> jobs = [
            SELECT Id, Status, CreatedDate, Approved_At__c, Completed_At__c, SLA_Due__c, SLA_Breached__c, Repeat_Visit__c, Estimated_Cost__c, Manual_Minutes__c
            FROM WorkOrder WHERE SmartGrid_Job__c = true AND CreatedDate = LAST_N_DAYS:90 LIMIT 10000
        ];
        Integer repeats = 0;
        for (WorkOrder w : jobs) {
            if (w.Repeat_Visit__c) repeats++;
            if (w.Approved_At__c != null) {
                assigned++;
                assignHours += (w.Approved_At__c.getTime() - w.CreatedDate.getTime()) / 3600000.0;
            }
            if (w.Completed_At__c != null) {
                m.completed++;
                if (!w.SLA_Breached__c) inSla++;
                if (w.Manual_Minutes__c != null) {
                    if (drafted.contains(w.Id)) { m.jobsWithAI++; minutesAI += w.Manual_Minutes__c; }
                    else { m.jobsWithoutAI++; minutesOther += w.Manual_Minutes__c; }
                }
            } else if (!SG_Config.CLOSED_STATUSES.contains(w.Status)) {
                if (w.SLA_Due__c < System.now()) m.overdue++;
                m.openCost += w.Estimated_Cost__c == null ? 0 : w.Estimated_Cost__c;
            }
        }
        if (m.completed > 0) {
            m.slaAttainment = inSla * 100 / m.completed;
            m.firstTimeFix = Math.max(0, (m.completed - repeats) * 100 / m.completed);
        }
        if (assigned > 0) m.hoursToAssign = (assignHours / assigned).setScale(1);
        if (m.jobsWithAI > 0) m.minutesWithAI = (minutesAI / m.jobsWithAI).setScale(1);
        if (m.jobsWithoutAI > 0) m.minutesWithoutAI = (minutesOther / m.jobsWithoutAI).setScale(1);
        List<Capacity> people = capacity();
        for (Capacity c : people) m.utilisation += c.utilisation;
        if (!people.isEmpty()) m.utilisation = m.utilisation / people.size();
        m.highRiskAssets = [SELECT COUNT() FROM Asset_Health__c WHERE Health_Status__c IN :SG_RiskScoringService.ALERT_STATUSES];

        Map<String, TaskMeasure> tasks = new Map<String, TaskMeasure>();
        for (AggregateResult a : [
            SELECT Task_Type__c t, User_Decision__c d, COUNT(Id) n FROM SG_AI_Audit_Log__c
            WHERE Logged_At__c = LAST_N_DAYS:90 AND User_Decision__c != 'Superseded' GROUP BY Task_Type__c, User_Decision__c ORDER BY Task_Type__c
        ]) {
            String name = (String) a.get('t');
            if (!tasks.containsKey(name)) { tasks.put(name, new TaskMeasure()); tasks.get(name).task = name; }
            TaskMeasure x = tasks.get(name);
            Integer n = (Integer) a.get('n');
            String d = (String) a.get('d');
            x.total += n;
            if (d == 'Approved') x.approved = n;
            else if (d == 'Edited') x.edited = n;
            else if (d == 'Rejected') x.rejected = n;
            else x.pending = n;
        }
        for (TaskMeasure x : tasks.values()) {
            Integer decided = x.approved + x.edited + x.rejected;
            if (decided > 0) x.acceptance = (x.approved + x.edited) * 100 / decided;
        }
        m.tasks = tasks.values();
        return m;
    }
}
