/** Records a person's decision and applies it. Nothing AI suggests changes a job without passing through here. */
public without sharing class SG_RecommendationService {
    private static final Set<String> TECHNICIAN_TASKS = new Set<String>{ 'Diagnostic Checks', 'Job Summary', 'Customer Update', 'Visual Inspection' };

    public static void decide(Id recommendationId, Boolean approve, String editedText, String faultType, String priority, String reason) {
        AI_Recommendation__c r = [
            SELECT Id, Status__c, Recommendation_Type__c, Recommendation__c, Payload__c, Work_Order__c FROM AI_Recommendation__c
            WHERE Id = :recommendationId FOR UPDATE
        ];
        if (TECHNICIAN_TASKS.contains(r.Recommendation_Type__c)) SG_Access.requireJobAccess(r.Work_Order__c);
        else SG_Access.requireDispatcher();
        if (r.Status__c != 'Pending') throw SG_Access.error('Someone has already reviewed this recommendation.');
        if (!approve && String.isBlank(reason)) throw SG_Access.error('Give a reason for rejecting it.');

        String decision = approve ? 'Approved' : 'Rejected';
        String action = 'No change';
        if (r.Recommendation_Type__c == 'Fault Triage') {
            Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(r.Payload__c);
            String fault = String.isBlank(faultType) ? (String) p.get('faultType') : faultType;
            String level = String.isBlank(priority) ? (String) p.get('priority') : priority;
            if (approve) {
                if (fault != p.get('faultType') || level != p.get('priority')) decision = 'Edited';
                SG_WorkOrderService.confirmTriage(r.Work_Order__c, fault, level);
                action = 'Triage confirmed as ' + fault + ', ' + level;
            } else {
                // A rejected suggestion still needs a human triage, so the dispatcher's own values are required.
                if (String.isBlank(faultType) || String.isBlank(priority)) throw SG_Access.error('Choose the correct fault type and priority.');
                SG_WorkOrderService.confirmTriage(r.Work_Order__c, faultType, priority);
                action = 'Dispatcher set ' + faultType + ', ' + priority;
            }
        } else if (approve) {
            String text = String.isBlank(editedText) ? r.Recommendation__c : editedText;
            if (text != r.Recommendation__c) decision = 'Edited';
            if (r.Recommendation_Type__c == 'Job Summary') {
                update new WorkOrder(Id = r.Work_Order__c, Completion_Notes__c = text);
                action = 'Saved to completion notes';
            } else if (r.Recommendation_Type__c == 'Customer Update') {
                update new WorkOrder(Id = r.Work_Order__c, Customer_Update__c = text);
                action = 'Saved as customer update. Not sent.';
            } else if (r.Recommendation_Type__c == 'Parts Replenishment') {
                insert new Task(Subject = 'Request stock replenishment', Description = text, WhatId = r.Work_Order__c, OwnerId = UserInfo.getUserId(), Priority = 'Normal', Status = 'Not Started', ActivityDate = Date.today());
                action = 'Task created. Nothing was ordered.';
            } else {
                action = 'Acknowledged';
            }
            r.Recommendation__c = text;
        }
        r.Status__c = approve ? 'Approved' : 'Rejected';
        r.Approved_By__c = UserInfo.getUserId();
        r.Reviewed_At__c = System.now();
        r.Decision_Reason__c = reason == null ? null : reason.left(255);
        update r;
        // The audit row keeps the original suggestion in Output Summary.
        List<SG_AI_Audit_Log__c> logs = [SELECT Id FROM SG_AI_Audit_Log__c WHERE Recommendation__c = :r.Id];
        for (SG_AI_Audit_Log__c l : logs) {
            l.User_Decision__c = decision;
            l.Decided_By__c = UserInfo.getUserId();
            l.Decided_At__c = System.now();
            l.Final_Action__c = action.left(255);
        }
        update logs;
    }
}
