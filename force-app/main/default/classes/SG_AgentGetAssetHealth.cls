/** Agentforce-ready, read-only action. */
public with sharing class SG_AgentGetAssetHealth {
    public class Input {
        @InvocableVariable(label='External Asset ID' description='For example TX-GLA-001' required=true) public String assetExternalId;
    }
    public class Output {
        @InvocableVariable(label='Summary') public String summary;
    }
    @InvocableMethod(label='Get SmartGrid Asset Health' description='Returns the current risk score, status and reason for one asset.' category='SmartGrid')
    public static List<Output> run(List<Input> inputs) {
        SG_Access.requireDispatcher();
        Set<String> keys = new Set<String>();
        for (Input i : inputs) keys.add(i.assetExternalId);
        Map<String, Asset_Health__c> found = new Map<String, Asset_Health__c>();
        for (Asset_Health__c h : [
            SELECT Asset__r.Name, Asset__r.External_Asset_Id__c, Risk_Score__c, Health_Status__c, Reason__c, Data_Status__c
            FROM Asset_Health__c WHERE Asset__r.External_Asset_Id__c IN :keys
        ]) found.put(h.Asset__r.External_Asset_Id__c.toUpperCase(), h);
        List<Output> result = new List<Output>();
        for (Input i : inputs) {
            Asset_Health__c h = found.get(i.assetExternalId.toUpperCase());
            Output o = new Output();
            o.summary = h == null ? 'No health record for ' + i.assetExternalId + '.'
                : h.Asset__r.Name + ': ' + h.Health_Status__c + ', score ' + h.Risk_Score__c + '. Data: ' + h.Data_Status__c + '. ' + h.Reason__c;
            result.add(o);
        }
        return result;
    }
}
