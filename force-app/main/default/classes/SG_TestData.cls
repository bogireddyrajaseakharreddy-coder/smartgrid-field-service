@IsTest
public class SG_TestData {
    /** Gives the running user both permission sets, adds technicians on existing users, and loads the demo data. */
    public static void setup() {
        User me = new User(Id = UserInfo.getUserId());
        System.runAs(me) {
            assign(me.Id, new Set<String>{ 'SG_Dispatcher', 'SG_Technician', 'SG_Sensor_Integration' });
        }
        List<ServiceResource> people = new List<ServiceResource>{
            new ServiceResource(Name = 'Tech 0', RelatedRecordId = me.Id, ResourceType = 'T', IsActive = true)
        };
        for (User u : [SELECT Id FROM User WHERE IsActive = true AND UserType = 'Standard' AND Id != :me.Id ORDER BY CreatedDate LIMIT 20]) {
            people.add(new ServiceResource(Name = 'Tech ' + people.size(), RelatedRecordId = u.Id, ResourceType = 'T', IsActive = true));
        }
        // Some system users cannot be technicians, so partial success is expected.
        Database.insert(people, false);
        SG_DemoData.load();
    }
    /** Running as the same user again makes permissions given in setup take effect. */
    public static User me() {
        return [SELECT Id FROM User WHERE Id = :UserInfo.getUserId()];
    }
    public static void assign(Id userId, Set<String> names) {
        Set<Id> already = new Set<Id>();
        for (PermissionSetAssignment p : [SELECT PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId = :userId]) already.add(p.PermissionSetId);
        List<PermissionSetAssignment> rows = new List<PermissionSetAssignment>();
        for (PermissionSet p : [SELECT Id FROM PermissionSet WHERE Name IN :names]) {
            if (!already.contains(p.Id)) rows.add(new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = p.Id));
        }
        insert rows;
    }
    public static User plainUser() {
        return new User(
            LastName = 'Plain', Alias = 'plain', Email = 'plain@example.com', Username = 'plain' + System.currentTimeMillis() + '@example.com.sgtest',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User'].Id, TimeZoneSidKey = 'Europe/London', LocaleSidKey = 'en_GB',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'
        );
    }
    public static Map<String, Object> reading(String asset, String metric, Object value, Integer minutesAgo) {
        return new Map<String, Object>{
            'assetExternalId' => asset, 'metric' => metric, 'value' => value, 'source' => 'test',
            'capturedAt' => System.now().addMinutes(-minutesAgo).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'')
        };
    }
    /** A job in triage, made through the same case and flow path that people use. */
    public static WorkOrder job(String assetKey, String subject, String details, String priority) {
        Asset a = [SELECT Id FROM Asset WHERE External_Asset_Id__c = :assetKey];
        SG_ConsoleController.createServiceRequest(a.Id, subject, details, priority);
        return [SELECT Id, Status, Priority, Fault_Type__c, SLA_Due__c, CaseId, CreatedDate, Estimated_Cost__c FROM WorkOrder WHERE AssetId = :a.Id AND SmartGrid_Job__c = true ORDER BY CreatedDate DESC LIMIT 1];
    }
    public static AI_Recommendation__c pending(Id jobId, String type) {
        return [SELECT Id, Recommendation__c, Confidence__c, Model__c, Payload__c FROM AI_Recommendation__c WHERE Work_Order__c = :jobId AND Recommendation_Type__c = :type AND Status__c = 'Pending' LIMIT 1];
    }
}
