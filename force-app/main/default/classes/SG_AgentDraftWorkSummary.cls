/** Agentforce-ready action. It saves a pending draft that a person must review. */
public with sharing class SG_AgentDraftWorkSummary {
    public class Input {
        @InvocableVariable(label='Work Order ID' required=true) public Id workOrderId;
    }
    public class Output {
        @InvocableVariable(label='Draft') public String draft;
        @InvocableVariable(label='Recommendation ID') public Id recommendationId;
    }
    @InvocableMethod(label='Draft SmartGrid Work Summary' description='Drafts a job summary from the technician notes and saves it for human review.' category='SmartGrid' callout=true)
    public static List<Output> run(List<Input> inputs) {
        if (inputs.size() > 1) throw new IllegalArgumentException('Draft one summary at a time.');
        SG_Access.requireJobAccess(inputs[0].workOrderId);
        Output o = new Output();
        o.recommendationId = SG_AIService.draft(inputs[0].workOrderId, 'Job Summary', null);
        o.draft = [SELECT Recommendation__c FROM AI_Recommendation__c WHERE Id = :o.recommendationId].Recommendation__c;
        return new List<Output>{ o };
    }
}
