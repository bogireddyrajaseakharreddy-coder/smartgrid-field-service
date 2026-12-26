/** Called every morning by the SG_SLA_Watch flow. Marks open SmartGrid jobs that are past their SLA. */
public without sharing class SG_MarkLateJobs {
    @InvocableMethod(label='Mark Late SmartGrid Jobs' category='SmartGrid')
    public static void run() {
        mark();
    }
    public static Integer mark() {
        List<WorkOrder> late = [
            SELECT Id FROM WorkOrder
            WHERE SmartGrid_Job__c = true AND SLA_Breached__c = false AND SLA_Due__c < :System.now()
                AND Status NOT IN :SG_Config.CLOSED_STATUSES LIMIT 5000
        ];
        for (WorkOrder w : late) w.SLA_Breached__c = true;
        update late;
        return late.size();
    }
}
