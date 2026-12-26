/** Everything a provider is allowed to see for one task. No contact details are included. */
public class SG_AIRequest {
    public String taskType;
    public Asset asset;
    public Asset_Health__c health;
    public WorkOrder job;
    public String reportText;
    public String notes;
    public String casePriority;
    public String faultHint;
    public List<String> history = new List<String>();
    public String imageBase64;
    public String imageType;
    public SG_AIRequest(String taskType) {
        this.taskType = taskType;
    }
    /** Facts given to an external model, one on each line. */
    public String facts() {
        List<String> f = new List<String>();
        if (asset != null) f.add('Asset: ' + asset.Name);
        if (health != null) f.add('Risk score: ' + health.Risk_Score__c + ' (' + health.Health_Status__c + '). ' + health.Reason__c);
        if (job != null) f.add('Job: ' + job.Subject + '. Fault type: ' + job.Fault_Type__c + '. Priority: ' + job.Priority + '. Status: ' + job.Status);
        if (reportText != null) f.add('Report: ' + reportText);
        if (notes != null) f.add('Technician notes: ' + notes);
        for (String h : history) f.add('Previous job: ' + h);
        return String.join(f, '\n');
    }
}
