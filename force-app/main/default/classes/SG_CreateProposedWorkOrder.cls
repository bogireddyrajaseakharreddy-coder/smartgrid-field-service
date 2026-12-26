/** Called by the SG_Case_To_Work_Order flow. */
public with sharing class SG_CreateProposedWorkOrder {
    public class Input {
        @InvocableVariable(label='Case ID' required=true) public Id caseId;
    }
    @InvocableMethod(label='Create Proposed SmartGrid Work Order' category='SmartGrid')
    public static void run(List<Input> inputs) {
        Set<Id> ids = new Set<Id>();
        for (Input i : inputs) ids.add(i.caseId);
        SG_WorkOrderService.createProposed(ids);
    }
}
