/** Runs a task, falls back to rules if the external model fails, and records every suggestion for review. */
public without sharing class SG_AIService {
    public static final Set<String> ON_DEMAND = new Set<String>{ 'Diagnostic Checks', 'Job Summary', 'Customer Update', 'Visual Inspection' };
    private static final Integer MAX_IMAGE_BYTES = 3000000;

    public class Draft {
        public Id workOrderId;
        public Id assetId;
        public Id relatedId;
        public String taskType;
        public SG_AIResult result;
        public String decision = 'Pending';
        public String reason;
        public Draft(Id workOrderId, Id assetId, String taskType, SG_AIResult result) {
            this.workOrderId = workOrderId;
            this.assetId = assetId;
            this.relatedId = workOrderId;
            this.taskType = taskType;
            this.result = result;
        }
    }

    /** Callouts come before any database change, as the platform requires. */
    public static Id draft(Id workOrderId, String taskType, String notes) {
        if (!ON_DEMAND.contains(taskType)) throw SG_Access.error('This type of draft is not available.');
        SG_AIRequest q = build(workOrderId, taskType, notes);
        Long started = System.currentTimeMillis();
        SG_AIResult r;
        String failure;
        if (SG_Config.useExternalAI()) {
            try {
                r = new SG_ExternalAIProvider().run(q);
            } catch (Exception e) {
                failure = e.getTypeName() + ': ' + e.getMessage();
            }
        }
        if (r == null) {
            r = new SG_RulesAIProvider().run(q);
            r.fallbackUsed = failure != null;
        }
        r.latencyMs = System.currentTimeMillis() - started;
        if (failure != null) SG_ErrorLog.log('External AI', failure, taskType + ' ' + workOrderId, 'Dead Letter', 1);
        supersede(workOrderId, taskType);
        return save(new List<Draft>{ new Draft(workOrderId, q.job.AssetId, taskType, r) })[0].Id;
    }

    private static SG_AIRequest build(Id workOrderId, String taskType, String notes) {
        SG_AIRequest q = new SG_AIRequest(taskType);
        q.job = [
            SELECT Id, WorkOrderNumber, Subject, Status, Priority, Fault_Type__c, Description, Completion_Notes__c, AssetId, Asset.Name
            FROM WorkOrder WHERE Id = :workOrderId AND SmartGrid_Job__c = true
        ];
        q.asset = q.job.Asset;
        q.reportText = q.job.Description;
        q.notes = String.isBlank(notes) ? q.job.Completion_Notes__c : notes.left(5000);
        for (Asset_Health__c h : [SELECT Risk_Score__c, Health_Status__c, Reason__c, Likely_Fault__c FROM Asset_Health__c WHERE Asset__c = :q.job.AssetId LIMIT 1]) q.health = h;
        for (WorkOrder p : [
            SELECT WorkOrderNumber, Fault_Type__c, Completed_At__c FROM WorkOrder
            WHERE SmartGrid_Job__c = true AND AssetId = :q.job.AssetId AND Completed_At__c != null AND Id != :workOrderId ORDER BY Completed_At__c DESC LIMIT 3
        ]) q.history.add(p.WorkOrderNumber + ', ' + p.Fault_Type__c + ', completed ' + p.Completed_At__c.format('yyyy-MM-dd'));
        if (taskType == 'Visual Inspection') addPhoto(q, workOrderId);
        return q;
    }
    private static void addPhoto(SG_AIRequest q, Id workOrderId) {
        Set<Id> docs = new Set<Id>();
        for (ContentDocumentLink l : [SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :workOrderId]) docs.add(l.ContentDocumentId);
        List<ContentVersion> photos = [
            SELECT Id, FileExtension, ContentSize FROM ContentVersion
            WHERE ContentDocumentId IN :docs AND IsLatest = true AND FileExtension IN ('jpg', 'jpeg', 'png') ORDER BY CreatedDate DESC LIMIT 1
        ];
        if (photos.isEmpty()) throw SG_Access.error('Upload a JPG or PNG photo first.');
        if (!SG_Config.useExternalAI()) return;
        if (photos[0].ContentSize > MAX_IMAGE_BYTES) throw SG_Access.error('The latest photo is larger than 3 MB. Upload a smaller one.');
        q.imageBase64 = EncodingUtil.base64Encode([SELECT VersionData FROM ContentVersion WHERE Id = :photos[0].Id].VersionData);
        q.imageType = photos[0].FileExtension.toLowerCase() == 'png' ? 'image/png' : 'image/jpeg';
    }

    private static void supersede(Id workOrderId, String taskType) {
        List<AI_Recommendation__c> old = [
            SELECT Id FROM AI_Recommendation__c WHERE Work_Order__c = :workOrderId AND Recommendation_Type__c = :taskType AND Status__c = 'Pending'
        ];
        if (old.isEmpty()) return;
        List<SG_AI_Audit_Log__c> logs = [SELECT Id FROM SG_AI_Audit_Log__c WHERE Recommendation__c IN :old];
        for (AI_Recommendation__c r : old) r.Status__c = 'Superseded';
        for (SG_AI_Audit_Log__c l : logs) l.User_Decision__c = 'Superseded';
        update old;
        update logs;
    }

    public static List<AI_Recommendation__c> save(List<Draft> drafts) {
        List<AI_Recommendation__c> recs = new List<AI_Recommendation__c>();
        for (Draft d : drafts) {
            Boolean decided = d.decision != 'Pending';
            recs.add(new AI_Recommendation__c(
                Recommendation_Type__c = d.taskType, Work_Order__c = d.workOrderId, Asset__c = d.assetId, Related_Record_Id__c = d.relatedId,
                Recommendation__c = d.result.text, Explanation__c = d.result.explanation, Evidence__c = d.result.evidence,
                Confidence__c = d.result.confidence, Payload__c = d.result.payload, Model__c = d.result.model,
                Status__c = decided ? 'Approved' : 'Pending', Approved_By__c = decided ? UserInfo.getUserId() : null,
                Reviewed_At__c = decided ? System.now() : null, Decision_Reason__c = d.reason == null ? null : d.reason.left(255)
            ));
        }
        insert recs;
        List<SG_AI_Audit_Log__c> logs = new List<SG_AI_Audit_Log__c>();
        for (Integer i = 0; i < drafts.size(); i++) {
            Draft d = drafts[i];
            Boolean decided = d.decision != 'Pending';
            logs.add(new SG_AI_Audit_Log__c(
                Request_Id__c = UUID.randomUUID().toString(), Model__c = d.result.model, Task_Type__c = d.taskType,
                Input_Reference__c = 'WorkOrder ' + d.workOrderId, Output_Summary__c = d.result.text, Logged_At__c = System.now(),
                Confidence__c = d.result.confidence, User_Decision__c = d.decision, Decided_By__c = decided ? UserInfo.getUserId() : null,
                Decided_At__c = decided ? System.now() : null, Final_Action__c = decided ? 'Technician assigned' : null,
                Latency_Ms__c = d.result.latencyMs, Fallback_Used__c = d.result.fallbackUsed, Recommendation__c = recs[i].Id
            ));
        }
        insert logs;
        return recs;
    }
}
