trigger SG_SensorReadingTrigger on SG_Sensor_Reading__c (after insert) {
    SG_HealthScoringJob.enqueueFor(Trigger.new);
}
