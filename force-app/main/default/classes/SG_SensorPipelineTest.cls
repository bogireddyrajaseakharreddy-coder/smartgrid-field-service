@IsTest
private class SG_SensorPipelineTest {
    @TestSetup static void setup() { SG_TestData.setup(); }

    private static Map<String, Object> post(String body) {
        RestContext.request = new RestRequest();
        RestContext.response = new RestResponse();
        RestContext.request.requestBody = body == null ? null : Blob.valueOf(body);
        SG_ReadingApi.post();
        return (Map<String, Object>) JSON.deserializeUntyped(RestContext.response.responseBody.toString());
    }

    @IsTest static void demoDataMatchesTheBlueprint() {
        System.runAs(SG_TestData.me()) {
            Assert.areEqual(3, [SELECT COUNT() FROM Account WHERE Name LIKE '%(Demo)']);
            Assert.areEqual(5, [SELECT COUNT() FROM Asset WHERE External_Asset_Id__c != null]);
            Assert.areEqual(10, [SELECT COUNT() FROM ProductItem]);
            Assert.areEqual(20, [SELECT COUNT() FROM SG_Sensor_Reading__c]);
            Assert.areEqual(5, [SELECT COUNT() FROM ServiceResource WHERE SmartGrid_Technician__c = true]);
            Assert.areEqual('The demo data is already loaded.', SG_DemoData.load());
        }
    }

    @IsTest static void apiStoresOneReadingAndIgnoresTheRetry() {
        System.runAs(SG_TestData.me()) {
            String body = JSON.serialize(SG_TestData.reading('TX-GLA-001', 'temperature', 61.5, 1));
            Map<String, Object> first = post(body);
            Assert.areEqual(201, RestContext.response.statusCode);
            Assert.areEqual(1, first.get('accepted'));
            Map<String, Object> again = post(body);
            Assert.areEqual(200, RestContext.response.statusCode);
            Assert.areEqual(1, again.get('duplicates'));
            Assert.areEqual(21, [SELECT COUNT() FROM SG_Sensor_Reading__c]);
        }
    }

    @IsTest static void apiRejectsBadRequests() {
        System.runAs(SG_TestData.me()) {
            post(null);
            Assert.areEqual(400, RestContext.response.statusCode);
            post('{not json');
            Assert.areEqual(400, RestContext.response.statusCode);
            post('[]');
            Assert.areEqual(400, RestContext.response.statusCode);
            post('"' + 'x'.repeat(100001) + '"');
            Assert.areEqual(413, RestContext.response.statusCode);
        }
    }

    @IsTest static void eachBadFieldGivesAUsefulMessage() {
        System.runAs(SG_TestData.me()) {
            Map<String, Object> noAsset = SG_TestData.reading(null, 'temperature', 1, 1);
            Map<String, Object> badTime = SG_TestData.reading('TX-GLA-001', 'temperature', 1, 1);
            badTime.put('capturedAt', 'yesterday');
            Map<String, Object> badUnit = SG_TestData.reading('TX-GLA-001', 'temperature', 1, 1);
            badUnit.put('unit', 'F');
            List<SG_ReadingService.Result> r = SG_ReadingService.ingest(new List<Object>{
                'text', noAsset, SG_TestData.reading('NOPE', 'temperature', 1, 1), SG_TestData.reading('TX-GLA-001', 'smell', 1, 1),
                SG_TestData.reading('TX-GLA-001', 'temperature', 'hot', 1), badTime, badUnit, SG_TestData.reading('TX-GLA-001', 'temperature', 1, -60)
            });
            List<String> expected = new List<String>{ 'JSON object', 'assetExternalId', 'Unknown asset', 'metric must', 'must be a number', 'ISO 8601', 'must be C', 'future' };
            for (Integer i = 0; i < expected.size(); i++) {
                Assert.areEqual('rejected', r[i].status);
                Assert.isTrue(r[i].message.contains(expected[i]), r[i].message);
            }
            Assert.areEqual(8, [SELECT COUNT() FROM SG_Integration_Error__c WHERE Status__c = 'Rejected']);
        }
    }

    @IsTest static void marksLateAndSuspectReadings() {
        System.runAs(SG_TestData.me()) {
            List<SG_ReadingService.Result> r = SG_ReadingService.ingest(new List<Object>{
                SG_TestData.reading('TX-GLA-001', 'temperature', 60, 1), SG_TestData.reading('TX-GLA-001', 'temperature', 59, 10), SG_TestData.reading('TX-GLA-001', 'temperature', 900, 0)
            });
            Map<Id, SG_Sensor_Reading__c> stored = new Map<Id, SG_Sensor_Reading__c>([SELECT Quality_Status__c FROM SG_Sensor_Reading__c]);
            Assert.areEqual('Valid', stored.get(r[0].readingId).Quality_Status__c);
            Assert.areEqual('Late', stored.get(r[1].readingId).Quality_Status__c);
            Assert.areEqual('Suspect', stored.get(r[2].readingId).Quality_Status__c);
        }
    }

    @IsTest static void scoringBoundaries() {
        SG_Risk_Threshold__mdt t = SG_Config.thresholds.get('temperature');
        Assert.areEqual(39, SG_RiskScoringService.metricScore(t.Warning__c - 0.01, t).intValue());
        Assert.areEqual(40, SG_RiskScoringService.metricScore(t.Warning__c, t).intValue());
        Assert.areEqual(70, SG_RiskScoringService.metricScore(t.High__c, t).intValue());
        Assert.areEqual(90, SG_RiskScoringService.metricScore(t.Critical__c, t).intValue());
        Assert.areEqual(100, SG_RiskScoringService.metricScore(400, t).intValue());
        Assert.areEqual(0, SG_RiskScoringService.metricScore(-10, t).intValue());

        SG_RiskScoringService.Evaluation one = SG_RiskScoringService.evaluate(new Map<String, List<Decimal>>{ 'temperature' => new List<Decimal>{ 91.5 } }, 'Low');
        Assert.areEqual('High Risk', one.status);
        Assert.areEqual('Overheating', one.likelyFault);
        SG_RiskScoringService.Evaluation sustained = SG_RiskScoringService.evaluate(new Map<String, List<Decimal>>{ 'temperature' => new List<Decimal>{ 91.5, 91, 90.5 } }, 'Low');
        Assert.areEqual(one.score + 5, sustained.score);
        SG_RiskScoringService.Evaluation calm = SG_RiskScoringService.evaluate(new Map<String, List<Decimal>>{ 'temperature' => new List<Decimal>{ 50 } }, 'Critical');
        Assert.areEqual('Healthy', calm.status);
        Assert.isNull(calm.likelyFault);
    }

    @IsTest static void highReadingCreatesOneCaseOneJobAndOneTask() {
        System.runAs(SG_TestData.me()) {
            Test.startTest();
            SG_ReadingService.ingest(new List<Object>{
                SG_TestData.reading('TX-GLA-001', 'temperature', 92, 3), SG_TestData.reading('TX-GLA-001', 'temperature', 93, 2), SG_TestData.reading('TX-GLA-001', 'temperature', 94, 1)
            });
            Test.stopTest();
            Asset_Health__c h = [SELECT Asset__c, Risk_Score__c, Health_Status__c, Reason__c, Alerted_At__c, Data_Status__c FROM Asset_Health__c WHERE Asset__r.External_Asset_Id__c = 'TX-GLA-001'];
            Assert.areEqual('High Risk', h.Health_Status__c, h.Reason__c);
            Assert.isNotNull(h.Alerted_At__c);
            Assert.areEqual('Current', h.Data_Status__c);
            Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :h.Asset__c AND Subject LIKE 'Triage%']);
            Test.getEventBus().deliver();

            Assert.areEqual(1, [SELECT COUNT() FROM Case WHERE SmartGrid_Case__c = true AND AssetId = :h.Asset__c]);
            WorkOrder w = [SELECT Status, Priority, Fault_Type__c, Risk_Score__c, SLA_Due__c, ServiceTerritoryId, Estimated_Cost__c FROM WorkOrder WHERE SmartGrid_Job__c = true];
            Assert.areEqual('Triage', w.Status);
            Assert.areEqual('High', w.Priority);
            Assert.areEqual('Overheating', w.Fault_Type__c);
            Assert.areEqual(h.Risk_Score__c, w.Risk_Score__c);
            Assert.isNotNull(w.ServiceTerritoryId);
            Assert.areEqual(3 * 65 + 180 + 2 * 95, w.Estimated_Cost__c);
            Assert.areEqual(1, [SELECT COUNT() FROM AI_Recommendation__c WHERE Work_Order__c = :w.Id AND Recommendation_Type__c = 'Fault Triage' AND Status__c = 'Pending']);

            // A second alert for the same asset flags the open job and creates nothing new.
            EventBus.publish(new Asset_Risk_Alert__e(Asset_Id__c = h.Asset__c, Asset_Name__c = 'T1', Risk_Score__c = 95, Health_Status__c = 'Critical', Reason__c = 'Hotter'));
            Test.getEventBus().deliver();
            Assert.areEqual(1, [SELECT COUNT() FROM Case WHERE SmartGrid_Case__c = true]);
            w = [SELECT Needs_Review__c, Risk_Score__c, Review_Note__c FROM WorkOrder WHERE SmartGrid_Job__c = true];
            Assert.isTrue(w.Needs_Review__c);
            Assert.areEqual(95, w.Risk_Score__c);
        }
    }

    @IsTest static void failedScoringIsLogged() {
        System.runAs(SG_TestData.me()) {
            new SG_HealthScoringJob(new Set<Id>(), 3).handleFailure(new IllegalArgumentException('boom'));
            SG_Integration_Error__c e = [SELECT Status__c, Attempts__c, Message__c FROM SG_Integration_Error__c];
            Assert.areEqual('Dead Letter', e.Status__c);
            Assert.areEqual(3, e.Attempts__c);
            Assert.isTrue(e.Message__c.contains('boom'));
        }
    }

    @IsTest static void apiNeedsItsPermission() {
        User u = SG_TestData.plainUser();
        System.runAs(u) {
            post(JSON.serialize(SG_TestData.reading('TX-GLA-001', 'temperature', 60, 1)));
            Assert.areEqual(403, RestContext.response.statusCode);
        }
    }
}
