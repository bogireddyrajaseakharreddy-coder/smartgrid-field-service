/** Creates SmartGrid jobs and moves them through the lifecycle. Callers check permissions first. */
public without sharing class SG_WorkOrderService {
    public static Map<Id, WorkOrder> openJobsByAsset(Set<Id> assetIds) {
        Map<Id, WorkOrder> result = new Map<Id, WorkOrder>();
        for (WorkOrder w : [
            SELECT Id, AssetId, CaseId, Status FROM WorkOrder
            WHERE SmartGrid_Job__c = true AND AssetId IN :assetIds AND Status NOT IN :SG_Config.CLOSED_STATUSES ORDER BY CreatedDate
        ]) result.put(w.AssetId, w);
        return result;
    }

    public static void createProposed(Set<Id> caseIds) {
        List<Case> cases = [
            SELECT Id, Subject, Priority, Fault_Type__c, Fault_Details__c, Description, AccountId, AssetId, OwnerId, CreatedById,
                Asset.Name, Asset.AccountId, Asset.Service_Territory__c, Asset.Criticality__c, Asset.Site__c
            FROM Case WHERE Id IN :caseIds AND SmartGrid_Case__c = true AND AssetId != null
        ];
        Set<Id> assetIds = new Set<Id>();
        for (Case c : cases) assetIds.add(c.AssetId);
        Map<Id, WorkOrder> open = openJobsByAsset(assetIds);
        Map<Id, Asset_Health__c> healths = new Map<Id, Asset_Health__c>();
        for (Asset_Health__c h : [
            SELECT Asset__c, Risk_Score__c, Health_Status__c, Likely_Fault__c, Reason__c FROM Asset_Health__c WHERE Asset__c IN :assetIds
        ]) healths.put(h.Asset__c, h);
        Set<Id> recentlyFixed = new Set<Id>();
        for (WorkOrder w : [
            SELECT AssetId FROM WorkOrder
            WHERE SmartGrid_Job__c = true AND AssetId IN :assetIds AND Completed_At__c >= :System.now().addDays(-30)
        ]) recentlyFixed.add(w.AssetId);

        List<WorkOrder> jobs = new List<WorkOrder>();
        List<SG_AIResult> triages = new List<SG_AIResult>();
        Map<Id, WorkOrder> flagged = new Map<Id, WorkOrder>();
        for (Case c : cases) {
            if (open.containsKey(c.AssetId)) {
                WorkOrder existing = open.get(c.AssetId);
                if (existing.Id != null) {
                    flagged.put(existing.Id, new WorkOrder(
                        Id = existing.Id, Needs_Review__c = true, Review_Note__c = ('Another case was raised: ' + c.Subject).left(255)));
                }
                continue;
            }
            Asset_Health__c h = healths.get(c.AssetId);
            SG_AIRequest req = new SG_AIRequest('Fault Triage');
            req.asset = c.Asset;
            req.health = h;
            req.reportText = join(c.Subject, c.Fault_Details__c == null ? c.Description : c.Fault_Details__c);
            req.casePriority = c.Priority;
            req.faultHint = c.Fault_Type__c;
            SG_AIResult triage = new SG_RulesAIProvider().run(req);
            Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(triage.payload);
            String priority = (String) p.get('priority');
            WorkOrder w = new WorkOrder(
                SmartGrid_Job__c = true, Status = 'New', AccountId = c.AccountId == null ? c.Asset.AccountId : c.AccountId,
                AssetId = c.AssetId, CaseId = c.Id, Subject = c.Subject, Description = req.reportText,
                Priority = priority, Fault_Type__c = (String) p.get('faultType'), Risk_Score__c = h == null ? null : h.Risk_Score__c,
                SLA_Due__c = System.now().addHours(SG_Config.slaHours(priority)), ServiceTerritoryId = c.Asset.Service_Territory__c,
                Repeat_Visit__c = recentlyFixed.contains(c.AssetId),
                OwnerId = c.OwnerId.getSObjectType() == User.SObjectType ? c.OwnerId : c.CreatedById
            );
            jobs.add(w);
            triages.add(triage);
            open.put(c.AssetId, w);
        }
        update flagged.values();
        if (jobs.isEmpty()) return;
        insert jobs;
        addRequirements(jobs);
        List<SG_AIService.Draft> drafts = new List<SG_AIService.Draft>();
        for (Integer i = 0; i < jobs.size(); i++) {
            drafts.add(new SG_AIService.Draft(jobs[i].Id, jobs[i].AssetId, 'Fault Triage', triages[i]));
        }
        SG_AIService.save(drafts);
        List<WorkOrder> moves = new List<WorkOrder>();
        for (WorkOrder w : jobs) moves.add(new WorkOrder(Id = w.Id, Status = 'Triage'));
        update moves;
    }

    /** Required skill, parts and cost estimate, all taken from the fault rule. */
    public static void addRequirements(List<WorkOrder> jobs) {
        Set<String> skillNames = new Set<String>(), codes = new Set<String>();
        for (WorkOrder w : jobs) {
            SG_Fault_Rule__mdt r = SG_Config.faultRule(w.Fault_Type__c);
            skillNames.add(r.Skill__c);
            codes.addAll(partCodes(r).keySet());
        }
        Map<String, Id> skills = new Map<String, Id>();
        for (Skill s : [SELECT Id, DeveloperName FROM Skill WHERE DeveloperName IN :skillNames]) skills.put(s.DeveloperName, s.Id);
        Map<String, Id> products = new Map<String, Id>();
        for (Product2 p : [SELECT Id, ProductCode FROM Product2 WHERE ProductCode IN :codes AND IsActive = true]) products.put(p.ProductCode, p.Id);
        Map<Id, Decimal> cost = new Map<Id, Decimal>();
        for (ProductItem i : [SELECT Product2Id, Unit_Cost__c FROM ProductItem WHERE Product2Id IN :products.values() AND Unit_Cost__c != null]) {
            cost.put(i.Product2Id, i.Unit_Cost__c);
        }
        List<SObject> rows = new List<SObject>();
        List<ProductRequired> parts = new List<ProductRequired>();
        List<WorkOrder> estimates = new List<WorkOrder>();
        for (WorkOrder w : jobs) {
            SG_Fault_Rule__mdt r = SG_Config.faultRule(w.Fault_Type__c);
            if (skills.containsKey(r.Skill__c)) {
                rows.add(new SkillRequirement(RelatedRecordId = w.Id, SkillId = skills.get(r.Skill__c), SkillLevel = r.Min_Skill_Level__c));
            }
            Decimal total = r.Estimated_Hours__c * SG_Config.settings.Labour_Rate__c;
            Map<String, Integer> wanted = partCodes(r);
            for (String code : wanted.keySet()) {
                Id productId = products.get(code);
                if (productId == null) continue;
                parts.add(new ProductRequired(ParentRecordId = w.Id, Product2Id = productId, QuantityRequired = wanted.get(code), QuantityUnitOfMeasure = 'Each'));
                if (cost.containsKey(productId)) total += cost.get(productId) * wanted.get(code);
            }
            estimates.add(new WorkOrder(Id = w.Id, Estimated_Cost__c = total));
        }
        insert rows;
        insert parts;
        update estimates;
    }
    @TestVisible
    private static Map<String, Integer> partCodes(SG_Fault_Rule__mdt r) {
        Map<String, Integer> result = new Map<String, Integer>();
        if (String.isBlank(r.Part_Codes__c)) return result;
        for (String pair : r.Part_Codes__c.split(';')) {
            List<String> bits = pair.split(':');
            result.put(bits[0].trim(), Integer.valueOf(bits[1].trim()));
        }
        return result;
    }

    /** Applies the triage a dispatcher confirmed and sends the job for assignment approval. */
    public static void confirmTriage(Id workOrderId, String faultType, String priority) {
        WorkOrder w = [SELECT Id, Status, Fault_Type__c, CreatedDate FROM WorkOrder WHERE Id = :workOrderId AND SmartGrid_Job__c = true FOR UPDATE];
        if (w.Status != 'Triage') throw SG_Access.error('This job is no longer in triage.');
        if (!SG_Config.faultRules.containsKey(faultType)) throw SG_Access.error('Choose a valid fault type.');
        if (!new Set<String>{ 'Low', 'Medium', 'High', 'Critical' }.contains(priority)) throw SG_Access.error('Choose a valid priority.');
        Boolean changedFault = w.Fault_Type__c != faultType;
        update new WorkOrder(
            Id = w.Id, Fault_Type__c = faultType, Priority = priority, Triage_Confirmed__c = true, Status = 'Awaiting Approval',
            SLA_Due__c = w.CreatedDate.addHours(SG_Config.slaHours(priority)), Needs_Review__c = false, Review_Note__c = null
        );
        if (changedFault) {
            SG_PartsService.release(new Set<Id>{ w.Id });
            delete [SELECT Id FROM SkillRequirement WHERE RelatedRecordId = :w.Id];
            delete [SELECT Id FROM ProductRequired WHERE ParentRecordId = :w.Id];
            addRequirements(new List<WorkOrder>{ new WorkOrder(Id = w.Id, Fault_Type__c = faultType) });
        }
    }

    /** Moves the job and its live appointment together. */
    public static void move(Id workOrderId, String workStatus, String appointmentStatus) {
        update new WorkOrder(Id = workOrderId, Status = workStatus);
        if (appointmentStatus == null) return;
        List<ServiceAppointment> sas = [
            SELECT Id FROM ServiceAppointment
            WHERE ParentRecordId = :workOrderId AND Status NOT IN ('Canceled', 'Completed', 'Cannot Complete')
        ];
        for (ServiceAppointment sa : sas) {
            sa.Status = appointmentStatus;
            if (appointmentStatus == 'In Progress') sa.ActualStartTime = System.now();
            if (appointmentStatus == 'Completed') sa.ActualEndTime = System.now();
        }
        update sas;
    }
    private static String join(String a, String b) {
        return b == null ? a : a + '. ' + b;
    }
}
