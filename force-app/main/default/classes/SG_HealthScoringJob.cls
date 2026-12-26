/** Recalculates asset health after new readings, away from the request that stored them. */
public without sharing class SG_HealthScoringJob implements Queueable {
    private static final Integer MAX_ATTEMPTS = 3;
    private final Set<Id> assetIds;
    private final Integer attempt;

    public SG_HealthScoringJob(Set<Id> assetIds, Integer attempt) {
        this.assetIds = assetIds;
        this.attempt = attempt;
    }
    public static void enqueueFor(List<SG_Sensor_Reading__c> readings) {
        Set<Id> ids = new Set<Id>();
        for (SG_Sensor_Reading__c r : readings) {
            if (r.Asset__c != null && r.Quality_Status__c != 'Suspect') ids.add(r.Asset__c);
        }
        if (ids.isEmpty()) return;
        if (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) System.enqueueJob(new SG_HealthScoringJob(ids, 1));
        else SG_RiskScoringService.score(ids);
    }
    public void execute(QueueableContext context) {
        Savepoint sp = Database.setSavepoint();
        try {
            SG_RiskScoringService.score(assetIds);
        } catch (Exception e) {
            Database.rollback(sp);
            handleFailure(e);
        }
    }
    @TestVisible
    private void handleFailure(Exception e) {
        if (attempt < MAX_ATTEMPTS && !Test.isRunningTest()) {
            System.enqueueJob(new SG_HealthScoringJob(assetIds, attempt + 1), attempt);
        } else {
            SG_ErrorLog.log('Health scoring', e.getTypeName() + ': ' + e.getMessage(), JSON.serialize(assetIds), 'Dead Letter', attempt);
        }
    }
}
