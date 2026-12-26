/** Reacts to Asset_Risk_Alert__e: one case for a new problem, a review flag if the asset already has an open job. */
public without sharing class SG_RiskAlertHandler {
    public static void handle(List<Asset_Risk_Alert__e> events) {
        Map<Id, Asset_Risk_Alert__e> latest = new Map<Id, Asset_Risk_Alert__e>();
        for (Asset_Risk_Alert__e e : events) {
            if (e.Asset_Id__c instanceof Id) latest.put((Id) e.Asset_Id__c, e);
        }
        // The lock stops two alerts for one asset from both creating a case.
        Map<Id, Asset> assets = new Map<Id, Asset>([SELECT Id, Name, AccountId FROM Asset WHERE Id IN :latest.keySet() FOR UPDATE]);
        Map<Id, Asset_Health__c> healths = new Map<Id, Asset_Health__c>();
        for (Asset_Health__c h : [SELECT Asset__c, Likely_Fault__c FROM Asset_Health__c WHERE Asset__c IN :assets.keySet()]) healths.put(h.Asset__c, h);
        Map<Id, WorkOrder> openJobs = SG_WorkOrderService.openJobsByAsset(assets.keySet());

        List<WorkOrder> flagged = new List<WorkOrder>();
        List<Case> cases = new List<Case>();
        for (Id assetId : assets.keySet()) {
            Asset_Risk_Alert__e e = latest.get(assetId);
            if (openJobs.containsKey(assetId)) {
                flagged.add(new WorkOrder(
                    Id = openJobs.get(assetId).Id, Needs_Review__c = true, Risk_Score__c = e.Risk_Score__c,
                    Review_Note__c = ('New ' + e.Health_Status__c + ' alert, score ' + e.Risk_Score__c.intValue() + '. ' + e.Reason__c).left(255)
                ));
                continue;
            }
            cases.add(new Case(
                SmartGrid_Case__c = true, AssetId = assetId, AccountId = assets.get(assetId).AccountId, Origin = 'Sensor',
                Subject = (e.Health_Status__c + ' alert: ' + e.Asset_Name__c).left(255), Priority = 'High',
                Fault_Type__c = healths.containsKey(assetId) ? healths.get(assetId).Likely_Fault__c : null,
                Fault_Details__c = e.Reason__c, OwnerId = e.CreatedById
            ));
        }
        update flagged;
        insert cases; // The SG_Case_To_Work_Order flow creates the proposed work orders.
        notifyDispatchers(latest.values());
    }
    private static void notifyDispatchers(List<Asset_Risk_Alert__e> alerts) {
        Set<String> userIds = new Set<String>();
        for (PermissionSetAssignment p : [
            SELECT AssigneeId FROM PermissionSetAssignment WHERE PermissionSet.Name = 'SG_Dispatcher' AND Assignee.IsActive = true LIMIT 500
        ]) userIds.add(p.AssigneeId);
        List<CustomNotificationType> types = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = 'SG_High_Risk_Alert' LIMIT 1];
        if (userIds.isEmpty() || types.isEmpty()) return;
        for (Asset_Risk_Alert__e e : alerts) {
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(types[0].Id);
            n.setTitle((e.Health_Status__c + ': ' + e.Asset_Name__c).left(250));
            n.setBody((e.Reason__c == null ? '' : e.Reason__c).left(750));
            n.setTargetId(e.Asset_Id__c);
            try {
                n.send(userIds);
            } catch (Exception ex) {
                // A failed notification must not undo the case and the work order.
                SG_ErrorLog.log('Notification', ex.getMessage(), e.Asset_Id__c, 'Dead Letter', 1);
            }
        }
    }
}
