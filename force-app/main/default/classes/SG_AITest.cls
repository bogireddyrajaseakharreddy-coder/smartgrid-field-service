@IsTest
private class SG_AITest {
    @TestSetup static void setup() { SG_TestData.setup(); }

    private class Mock implements HttpCalloutMock {
        Integer status; String body; Integer calls = 0;
        Mock(Integer status, String body) { this.status = status; this.body = body; }
        public HttpResponse respond(HttpRequest req) {
            calls++;
            Assert.isTrue(req.getEndpoint().startsWith('callout:SG_AI'));
            HttpResponse r = new HttpResponse();
            r.setStatusCode(status);
            r.setBody(body);
            return r;
        }
    }
    private static void external() {
        SG_Config.useSettings(new SG_Setting__mdt(
            AI_Mode__c = 'External', Model__c = 'test-model', Named_Credential__c = 'SG_AI', Labour_Rate__c = 65,
            SLA_Critical_Hours__c = 4, SLA_High_Hours__c = 24, SLA_Medium_Hours__c = 72, SLA_Low_Hours__c = 168));
    }

    /** Labelled examples. The last three are vague on purpose and must be marked as uncertain. */
    @IsTest static void triageEvaluation() {
        Map<String, String> samples = new Map<String, String>{
            'Transformer casing is very hot and temperature keeps climbing' => 'Overheating',
            'Loud humming noise and the tank is vibrating' => 'Excess Vibration',
            'Breaker tripped twice, looks like an overload' => 'Overcurrent',
            'There is oil on the ground, leaking from the radiator' => 'Oil Leak',
            'Crackling at the bushing, signs of tracking and flashover' => 'Insulation Failure',
            'Circuit breaker will not close, mechanism seems stuck' => 'Switchgear Fault',
            'Something is wrong, please send someone' => 'uncertain',
            'Not working' => 'uncertain',
            'Customer called again about the site' => 'uncertain'
        };
        for (String text : samples.keySet()) {
            SG_AIRequest q = new SG_AIRequest('Fault Triage');
            q.reportText = text;
            q.casePriority = 'Medium';
            SG_AIResult r = new SG_RulesAIProvider().run(q);
            if (samples.get(text) == 'uncertain') {
                Assert.areEqual(30, r.confidence, text);
                Assert.isTrue(r.text.contains('check it yourself'), text);
            } else {
                Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(r.payload);
                Assert.areEqual(samples.get(text), p.get('faultType'), text);
                Assert.isTrue(r.confidence > 30, text);
            }
        }
    }

    @IsTest static void summaryUsesOnlyTheNotes() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            Assert.isTrue(SG_WorkspaceController.requestDraft(w.Id, 'Job Summary', null));
            Assert.areEqual(0, SG_TestData.pending(w.Id, 'Job Summary').Confidence__c, 'No notes means no summary');
            SG_WorkspaceController.requestDraft(w.Id, 'Job Summary', 'Cleaned the radiator fins.');
            AI_Recommendation__c r = SG_TestData.pending(w.Id, 'Job Summary');
            Assert.isTrue(r.Recommendation__c.contains('Cleaned the radiator fins.'));
            Assert.isFalse(r.Recommendation__c.toLowerCase().contains('replaced'));
            Assert.isNull([SELECT Completion_Notes__c FROM WorkOrder WHERE Id = :w.Id].Completion_Notes__c, 'Nothing is saved before review');

            SG_WorkspaceController.decide(r.Id, true, 'Cleaned the radiator fins. Site tidy.', null, null, null);
            Assert.areEqual('Cleaned the radiator fins. Site tidy.', [SELECT Completion_Notes__c FROM WorkOrder WHERE Id = :w.Id].Completion_Notes__c);
            SG_AI_Audit_Log__c log = [SELECT User_Decision__c, Output_Summary__c, Decided_By__c FROM SG_AI_Audit_Log__c WHERE Recommendation__c = :r.Id];
            Assert.areEqual('Edited', log.User_Decision__c);
            Assert.isFalse(log.Output_Summary__c.contains('Site tidy'), 'The audit log keeps the original suggestion');
            try {
                SG_WorkspaceController.decide(r.Id, true, null, null, null, null);
                Assert.fail('It must not be reviewed twice');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('already reviewed')); }
        }
    }

    @IsTest static void customerUpdateIsSavedAndNeverSent() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            SG_WorkspaceController.requestDraft(w.Id, 'Customer Update', null);
            SG_WorkspaceController.requestDraft(w.Id, 'Diagnostic Checks', null);
            SG_WorkspaceController.decide(SG_TestData.pending(w.Id, 'Diagnostic Checks').Id, true, null, null, null, null);
            Integer emails = Limits.getEmailInvocations();
            SG_WorkspaceController.decide(SG_TestData.pending(w.Id, 'Customer Update').Id, true, null, null, null, null);
            Assert.areEqual(emails, Limits.getEmailInvocations());
            Assert.isTrue([SELECT Customer_Update__c FROM WorkOrder WHERE Id = :w.Id].Customer_Update__c.contains('SmartGrid Services UK'));
            try {
                SG_WorkspaceController.requestDraft(w.Id, 'Visual Inspection', null);
                Assert.fail('A photo is required');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('photo')); }
        }
    }

    @IsTest static void rejectedTriageNeedsAReasonAndACorrection() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            Id recId = SG_TestData.pending(w.Id, 'Fault Triage').Id;
            try {
                SG_WorkspaceController.decide(recId, false, null, 'Oil Leak', 'Medium', null);
                Assert.fail('A reason is required');
            } catch (AuraHandledException e) { Assert.isTrue(e.getMessage().contains('reason')); }
            SG_WorkspaceController.decide(recId, false, null, 'Oil Leak', 'Medium', 'Oil found on site');
            w = [SELECT Fault_Type__c, Priority, Status, SLA_Due__c, CreatedDate FROM WorkOrder WHERE Id = :w.Id];
            Assert.areEqual('Oil Leak', w.Fault_Type__c);
            Assert.areEqual('Awaiting Approval', w.Status);
            Assert.areEqual(w.CreatedDate.addHours(72), w.SLA_Due__c);
            Set<String> codes = new Set<String>();
            for (ProductRequired p : [SELECT Product2.ProductCode FROM ProductRequired WHERE ParentRecordId = :w.Id]) codes.add(p.Product2.ProductCode);
            Assert.areEqual(new Set<String>{ 'SG-GSK-02', 'SG-OIL-20' }, codes);
        }
    }

    @IsTest static void externalModelWorks() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            external();
            String answer = JSON.serialize(new Map<String, Object>{ 'text' => 'Check the fan.', 'confidence' => 77, 'explanation' => 'High temperature.' });
            Test.setMock(HttpCalloutMock.class, new Mock(200, JSON.serialize(new Map<String, Object>{ 'content' => new List<Object>{ new Map<String, Object>{ 'type' => 'text', 'text' => answer } } })));
            Test.startTest();
            SG_AIRequest q = new SG_AIRequest('Diagnostic Checks');
            q.reportText = 'Hot';
            q.imageBase64 = 'AAAA';
            q.imageType = 'image/png';
            SG_AIResult r = new SG_ExternalAIProvider().run(q);
            Assert.areEqual('Check the fan.', r.text);
            Assert.areEqual('test-model', r.model);
            Assert.isFalse(SG_WorkspaceController.requestDraft(w.Id, 'Diagnostic Checks', null), 'External drafts run in the background');
            Test.stopTest();
        }
    }

    @IsTest static void failedModelFallsBackToRules() {
        System.runAs(SG_TestData.me()) {
            external();
            Mock down = new Mock(503, 'busy');
            Test.setMock(HttpCalloutMock.class, down);
            Test.startTest();
            SG_AIRequest q = new SG_AIRequest('Diagnostic Checks');
            q.job = new WorkOrder(Fault_Type__c = 'Overheating');
            try {
                new SG_ExternalAIProvider().run(q);
                Assert.fail('A 503 must raise an error');
            } catch (SG_ExternalAIProvider.AIException e) { Assert.isTrue(e.getMessage().contains('503')); }
            Assert.areEqual(2, down.calls, 'It retries once');
            Test.stopTest();
            // Pending database work makes the real callout fail, which must also end in a rules draft.
            WorkOrder w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            Id recId = SG_AIService.draft(w.Id, 'Diagnostic Checks', null);
            Assert.areEqual(SG_Config.RULE_VERSION, [SELECT Model__c FROM AI_Recommendation__c WHERE Id = :recId].Model__c);
            Assert.isTrue([SELECT Fallback_Used__c FROM SG_AI_Audit_Log__c WHERE Recommendation__c = :recId].Fallback_Used__c);
            Assert.areEqual(1, [SELECT COUNT() FROM SG_Integration_Error__c WHERE Source__c = 'External AI']);
        }
    }

    @IsTest static void agentDraftWaitsForReview() {
        System.runAs(SG_TestData.me()) {
            WorkOrder w = SG_TestData.job('TX-GLA-001', 'Overheating', 'Hot casing', 'High');
            SG_AgentDraftWorkSummary.Input i = new SG_AgentDraftWorkSummary.Input();
            i.workOrderId = w.Id;
            SG_AgentDraftWorkSummary.Output o = SG_AgentDraftWorkSummary.run(new List<SG_AgentDraftWorkSummary.Input>{ i })[0];
            Assert.areEqual('Pending', [SELECT Status__c FROM AI_Recommendation__c WHERE Id = :o.recommendationId].Status__c);
        }
    }
}
