trigger SG_RiskAlertTrigger on Asset_Risk_Alert__e (after insert) {
    SG_RiskAlertHandler.handle(Trigger.new);
}
