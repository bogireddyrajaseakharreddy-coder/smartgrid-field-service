@IsTest
private class SG_DispatchTest {
    @TestSetup static void setup() { SG_TestData.setup(); }

    private static WorkOrder awaitingApproval(String asset) {
        WorkOrder w = SG_TestData.job(asset, 'Transformer is overheating', 'Very hot casing and high temperature', 'High');
        SG_WorkspaceController.decide(SG_TestData.pending(w.Id, 'Fault Triage').Id, true, null, null, null, null);
        return w;
    }
    private static SG_TechnicianMatcher.Candidate top(Id jobId) {
        return SG_WorkspaceController.getAssignment(jobId).candidates[0];
    }

    @IsTest static void fullLifecycle() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = awaitingApproval('TX-GLA-001');
            Assert.areEqual('Awaiting Approval', [SELECT Status FROM WorkOrder WHERE Id = :w.Id].Status);
            List<SG_PartsService.PartLine> parts = SG_WorkspaceController.getParts(w.Id);
            Assert.areEqual(2, parts.size());
            Assert.areEqual('Available', parts[0].status);
            Assert.areEqual(0, SG_WorkspaceController.reserveParts(w.Id).size());
            Assert.areEqual(0, SG_WorkspaceController.reserveParts(w.Id).size(), 'Reserving twice must be safe');
            Assert.areEqual(1, [SELECT Reserved_Quantity__c FROM ProductItem WHERE Product2.ProductCode = 'SG-FAN-01'].Reserved_Quantity__c);

            Test.startTest();
            SG_WorkspaceController.assignTechnician(w.Id, top(w.Id).resourceId, null);
            WorkOrder now = [SELECT Status, Approved_By__c FROM WorkOrder WHERE Id = :w.Id];
            Assert.areEqual('Scheduled', now.Status);
            Assert.areEqual(UserInfo.getUserId(), now.Approved_By__c);
            Assert.areEqual(1, [SELECT COUNT() FROM AssignedResource WHERE ServiceAppointment.ParentRecordId = :w.Id]);
            SG_WorkspaceController.changeStatus(w.Id, 'dispatch');
            try {
                SG_TechnicianController.startJob(w.Id, new List<String>{ SG_Config.SAFETY_CHECKLIST[0] });
                Assert.fail('Work must not start with an unfinished safety checklist');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('safety')); }
            SG_TechnicianController.startJob(w.Id, SG_Config.SAFETY_CHECKLIST);
            SG_TechnicianController.saveNotes(w.Id, 'Replaced fan.');
            try {
                SG_TechnicianController.completeJob(w.Id, ' ', 5);
                Assert.fail('Notes are required');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('notes')); }
            SG_TechnicianController.completeJob(w.Id, 'Replaced failed cooling fan and topped up oil.', 12);
            Test.stopTest();

            now = [SELECT Status, Completed_At__c, SLA_Breached__c FROM WorkOrder WHERE Id = :w.Id];
            Assert.areEqual('Completed', now.Status);
            Assert.isNotNull(now.Completed_At__c);
            Assert.isFalse(now.SLA_Breached__c);
            ProductItem fan = [SELECT QuantityOnHand, Reserved_Quantity__c FROM ProductItem WHERE Product2.ProductCode = 'SG-FAN-01'];
            Assert.areEqual(5, fan.QuantityOnHand);
            Assert.areEqual(0, fan.Reserved_Quantity__c);
            Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :w.Id AND Subject LIKE 'Review summary%']);
            SG_WorkspaceController.changeStatus(w.Id, 'close');
            Assert.isTrue(SG_WorkspaceController.getTimeline(w.Id).size() >= 5);
            SG_ConsoleController.Management m = SG_ConsoleController.getManagement();
            Assert.areEqual(1, m.completed);
            Assert.areEqual(100, m.slaAttainment);
            Assert.areEqual(12, m.minutesWithoutAI);
        }
    }

    @IsTest static void lifecycleRulesBlockShortcuts() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('TX-GLA-002', 'Oil leak', 'Oil puddle under the radiator', 'Medium');
            Assert.areEqual('Triage', w.Status);
            Assert.areEqual('Oil Leak', w.Fault_Type__c);
            for (String bad : new List<String>{ 'Completed', 'Closed', 'Dispatched', 'New' }) {
                Database.SaveResult r = Database.update(new WorkOrder(Id = w.Id, Status = bad), false);
                Assert.isFalse(r.isSuccess(), 'Triage to ' + bad + ' must fail');
            }
            SG_WorkspaceController.decide(SG_TestData.pending(w.Id, 'Fault Triage').Id, true, null, null, null, null);
            Assert.isFalse(Database.update(new WorkOrder(Id = w.Id, Status = 'Scheduled'), false).isSuccess(), 'Scheduling needs an approver');
            // Other work orders in the org keep their usual freedom.
            WorkOrder other = new WorkOrder(Subject = 'Not SmartGrid');
            insert other;
            Assert.isTrue(Database.update(new WorkOrder(Id = other.Id, Status = 'Completed'), false).isSuccess());
        }
    }

    @IsTest static void matcherExplainsAndEnforcesSkills() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = awaitingApproval('TX-GLA-001');
            List<SG_TechnicianMatcher.Candidate> list1 = SG_TechnicianMatcher.rank(w.Id);
            Assert.areEqual(5, list1.size());
            Assert.isTrue(list1[0].eligible);
            Assert.isTrue(list1[0].score >= list1[1].score);
            String all = JSON.serialize(list1);
            Assert.isTrue(all.contains('expired'), all);
            Assert.isTrue(all.contains('needs 3'), all);
            SG_TechnicianMatcher.Candidate unfit = list1[4];
            Assert.isFalse(unfit.eligible);
            try {
                SG_WorkspaceController.assignTechnician(w.Id, unfit.resourceId, 'Trying anyway');
                Assert.fail('An ineligible technician must be refused');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('cannot take this job')); }
            try {
                SG_WorkspaceController.assignTechnician(w.Id, list1[1].resourceId, null);
                Assert.fail('An override needs a reason');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('Say why')); }
            Test.startTest();
            SG_WorkspaceController.assignTechnician(w.Id, list1[1].resourceId, 'Knows the site');
            Test.stopTest();
            SG_AI_Audit_Log__c log = [SELECT User_Decision__c FROM SG_AI_Audit_Log__c WHERE Task_Type__c = 'Technician'];
            Assert.areEqual('Edited', log.User_Decision__c);
        }
    }

    @IsTest static void lateJobsAreMarkedOnce() {
        System.runAs(SG_TestData.me()) {
            WorkOrder late = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            WorkOrder onTime = SG_TestData.job('TX-GLA-002', 'Oil leak', 'Oil puddle', 'Medium');
            WorkOrder other = new WorkOrder(Subject = 'Not SmartGrid', SLA_Due__c = System.now().addDays(-1));
            insert other;
            update new WorkOrder(Id = late.Id, SLA_Due__c = System.now().addHours(-1));
            Test.startTest();
            Assert.areEqual(1, SG_MarkLateJobs.mark());
            Assert.areEqual(0, SG_MarkLateJobs.mark(), 'A second run changes nothing');
            SG_MarkLateJobs.run();
            Test.stopTest();
            Assert.isTrue([SELECT SLA_Breached__c FROM WorkOrder WHERE Id = :late.Id].SLA_Breached__c);
            Assert.isFalse([SELECT SLA_Breached__c FROM WorkOrder WHERE Id = :onTime.Id].SLA_Breached__c);
            Assert.isFalse([SELECT SLA_Breached__c FROM WorkOrder WHERE Id = :other.Id].SLA_Breached__c);
        }
    }

    @IsTest static void workingHours() {
        // 26 December 2026 is a Saturday. The result must not depend on the time zone of the running user.
        TimeZone uk = TimeZone.getTimeZone('Europe/London');
        Datetime saturday = Datetime.newInstanceGmt(2026, 12, 26, 10, 20, 0);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 12, 28, 8, 0, 0), SG_TechnicianMatcher.firstSlot('High', saturday, uk));
        Assert.areEqual(Datetime.newInstanceGmt(2026, 12, 26, 11, 0, 0), SG_TechnicianMatcher.firstSlot('Critical', saturday, uk));
        // In summer, 08:00 in the UK is 07:00 GMT. 1 July 2026 is a Wednesday.
        Assert.areEqual(Datetime.newInstanceGmt(2026, 7, 2, 7, 0, 0), SG_TechnicianMatcher.firstSlot('High', Datetime.newInstanceGmt(2026, 7, 1, 17, 0, 0), uk));
        Assert.areEqual(Datetime.newInstanceGmt(2026, 7, 1, 10, 0, 0), SG_TechnicianMatcher.firstSlot('High', Datetime.newInstanceGmt(2026, 7, 1, 9, 30, 0), uk));
    }

    @IsTest static void shortStockIsFlaggedNotOrdered() {
        System.runAs(SG_TestData.me()) {
            ProductItem fan = [SELECT Id FROM ProductItem WHERE Product2.ProductCode = 'SG-FAN-01'];
            fan.Reserved_Quantity__c = 6;
            update fan;
            WorkOrder w = awaitingApproval('TX-GLA-001');
            List<String> shortages = SG_WorkspaceController.reserveParts(w.Id);
            Assert.areEqual(new List<String>{ 'Cooling fan assembly' }, shortages);
            AI_Recommendation__c r = SG_TestData.pending(w.Id, 'Parts Replenishment');
            SG_WorkspaceController.decide(r.Id, true, null, null, null, null);
            Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :w.Id AND Subject = 'Request stock replenishment']);
            SG_WorkspaceController.changeStatus(w.Id, 'cancel');
            Assert.areEqual(0, [SELECT Reserved_Quantity__c FROM ProductItem WHERE Product2.ProductCode = 'SG-OIL-20'].Reserved_Quantity__c);
        }
    }

    @IsTest static void otherPeopleCannotSeeOrChangeTheJob() {
        WorkOrder w;
        System.runAs(SG_TestData.me()) { w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot', 'High'); }
        User u = SG_TestData.plainUser();
        insert u;
        System.runAs(new User(Id = UserInfo.getUserId())) { SG_TestData.assign(u.Id, new Set<String>{ 'SG_Technician' }); }
        System.runAs(u) {
            Integer refused = 0;
            try { SG_WorkspaceController.getTimeline(w.Id); } catch (AuraHandledException e) { refused++; }
            try { SG_WorkspaceController.getHealth(w.Id); } catch (AuraHandledException e) { refused++; }
            try { SG_TechnicianController.startJob(w.Id, SG_Config.SAFETY_CHECKLIST); } catch (AuraHandledException e) { refused++; }
            try { SG_WorkspaceController.assignTechnician(w.Id, w.Id, null); } catch (AuraHandledException e) { refused++; }
            try { SG_ConsoleController.getTower(); } catch (AuraHandledException e) { refused++; }
            try { SG_WorkspaceController.getRecommendations(null); } catch (AuraHandledException e) { refused++; }
            Assert.areEqual(6, refused);
            Assert.areEqual(0, SG_TechnicianController.getWorkbench(null).jobs.size());
            Assert.areEqual(0, [SELECT COUNT() FROM WorkOrder WHERE Id = :w.Id], 'Record sharing also hides the job');
        }
    }

    @IsTest static void technicianWorksOnlyOnTheirOwnJob() {
        User u = SG_TestData.plainUser();
        insert u;
        WorkOrder w;
        System.runAs(SG_TestData.me()) {
            SG_TestData.assign(u.Id, new Set<String>{ 'SG_Technician' });
            // Hand an existing technician record's skills to a new user, so that a real non-admin does the work.
            ServiceResource r = new ServiceResource(Name = 'Field Tech', RelatedRecordId = u.Id, ResourceType = 'T', IsActive = true, SmartGrid_Technician__c = true);
            insert r;
            insert new ServiceResourceSkill(ServiceResourceId = r.Id, SkillId = [SELECT Id FROM Skill WHERE DeveloperName = 'Transformer_Maintenance'].Id, SkillLevel = 5, EffectiveStartDate = System.now().addDays(-1));
            w = awaitingApproval('TX-GLA-001');
            try {
                SG_WorkspaceController.assignTechnician(w.Id, r.Id, 'Test override');
                Assert.fail('A technician without a territory cannot be scheduled');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('territory'), e.getMessage()); }
            insert new ServiceTerritoryMember(
                ServiceResourceId = r.Id, ServiceTerritoryId = [SELECT Id FROM ServiceTerritory WHERE Name = 'SmartGrid Glasgow'].Id,
                TerritoryType = 'P', EffectiveStartDate = System.now().addDays(-1));
            Test.startTest();
            SG_WorkspaceController.assignTechnician(w.Id, r.Id, 'Test override');
            SG_WorkspaceController.changeStatus(w.Id, 'dispatch');
        }
        System.runAs(u) {
            SG_TechnicianController.Workbench b = SG_TechnicianController.getWorkbench(null);
            Assert.isFalse(b.isDispatcher);
            Assert.areEqual(1, b.jobs.size());
            Assert.areEqual(w.Id, b.jobs[0].workOrderId);
            Assert.areEqual('Dispatched', b.jobs[0].status);
            Assert.areEqual(5, b.safetyChecklist.size());
            SG_TechnicianController.startJob(w.Id, SG_Config.SAFETY_CHECKLIST);
            SG_WorkspaceController.requestDraft(w.Id, 'Job Summary', 'Changed the fan.');
            Id assetId = SG_WorkspaceController.getHealth(w.Id).assetId;
            Assert.isNotNull(SG_WorkspaceController.getHealth(assetId).assetId, 'The asset of an assigned job is visible');
            try {
                SG_WorkspaceController.reserveParts(w.Id);
                Assert.fail('Only dispatchers reserve parts');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('Dispatcher')); }
        }
        Test.stopTest();
        Assert.areEqual('In Progress', [SELECT Status FROM WorkOrder WHERE Id = :w.Id].Status);
    }

    @IsTest static void consoleShowsTheWork() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('SW-GLA-003', 'Breaker panel sparks', 'Sparks seen at the switchgear panel', 'Medium');
            Assert.areEqual('Critical', w.Priority, 'Danger words raise the priority');
            SG_ConsoleController.Tower t = SG_ConsoleController.getTower();
            Assert.areEqual(1, t.openJobs);
            Assert.areEqual(1, t.unassignedHigh);
            Assert.areEqual(5, t.technicians.size());
            Assert.isTrue(t.hasData);
            Assert.areEqual('Stored as Valid.', SG_ConsoleController.simulateReading('TX-GLA-001', 'temperature', 60));
            SG_ConsoleController.Management m = SG_ConsoleController.getManagement();
            Assert.isNull(m.slaAttainment, 'No completed jobs means no percentage');
            Assert.areEqual(1, m.tasks.size());
            Assert.areEqual('The demo data is already loaded.', SG_ConsoleController.loadDemoData());

            Asset a = [SELECT Id FROM Asset WHERE External_Asset_Id__c = 'TX-GLA-001'];
            Asset_Health__c h = new Asset_Health__c(Asset__c = a.Id, Asset_Key__c = a.Id, Risk_Score__c = 80, Health_Status__c = 'High Risk');
            upsert h Asset_Key__c;
            Assert.areEqual(1, SG_ConsoleController.getAlerts().size());
            SG_ConsoleController.acknowledge(h.Id);
            Assert.areEqual(0, SG_ConsoleController.getAlerts().size());
            Assert.areEqual(80, SG_WorkspaceController.getHealth(a.Id).record.Risk_Score__c);
            Assert.areEqual(2, SG_WorkspaceController.getTrend(a.Id).size());
            Assert.areEqual(7, SG_WorkspaceController.getFaultTypes().size());
            String agent = SG_AgentGetAssetHealth.run(new List<SG_AgentGetAssetHealth.Input>{ agentInput('TX-GLA-001') })[0].summary;
            Assert.isTrue(agent.contains('score 80'), agent);
            SG_AgentRecommendTechnician.Input i = new SG_AgentRecommendTechnician.Input();
            i.workOrderId = w.Id;
            Assert.isTrue(SG_AgentRecommendTechnician.run(new List<SG_AgentRecommendTechnician.Input>{ i })[0].recommendation.contains('must approve'));
            Assert.areEqual('Triage', [SELECT Status FROM WorkOrder WHERE Id = :w.Id].Status, 'The agent action must not assign anyone');
        }
    }
    private static SG_AgentGetAssetHealth.Input agentInput(String key) {
        SG_AgentGetAssetHealth.Input i = new SG_AgentGetAssetHealth.Input();
        i.assetExternalId = key;
        return i;
    }
}
