/** Runs an external AI request in the background, so that nobody waits on a slow service. */
public without sharing class SG_AIJob implements Queueable, Database.AllowsCallouts {
    private final Id workOrderId;
    private final String taskType;
    private final String notes;
    public SG_AIJob(Id workOrderId, String taskType, String notes) {
        this.workOrderId = workOrderId;
        this.taskType = taskType;
        this.notes = notes;
    }
    public void execute(QueueableContext context) {
        SG_AIService.draft(workOrderId, taskType, notes);
    }
}
