/** Reads thresholds, fault rules and settings from custom metadata. */
public with sharing class SG_Config {
    public static final String RULE_VERSION = 'rules-1.0';
    public static final Set<String> CLOSED_STATUSES = new Set<String>{ 'Completed', 'Closed', 'Canceled', 'Cannot Complete' };
    /** Safety steps are fixed text. They never come from AI. */
    public static final List<String> SAFETY_CHECKLIST = new List<String>{
        'Permit to work received and understood',
        'Isolation confirmed by an authorised person',
        'Equipment proved dead where required',
        'Correct PPE worn',
        'Work area barriers and signs in place'
    };

    public static SG_Setting__mdt settings {
        get {
            if (settings == null) settings = SG_Setting__mdt.getInstance('Default');
            return settings;
        }
        private set;
    }
    public static Map<String, SG_Risk_Threshold__mdt> thresholds {
        get {
            if (thresholds == null) {
                thresholds = new Map<String, SG_Risk_Threshold__mdt>();
                for (SG_Risk_Threshold__mdt t : SG_Risk_Threshold__mdt.getAll().values()) thresholds.put(t.Metric__c, t);
            }
            return thresholds;
        }
        private set;
    }
    public static Map<String, SG_Fault_Rule__mdt> faultRules {
        get {
            if (faultRules == null) {
                faultRules = new Map<String, SG_Fault_Rule__mdt>();
                // A query is used because getAll() shortens long text fields.
                for (SG_Fault_Rule__mdt r : [
                    SELECT MasterLabel, Keywords__c, Skill__c, Min_Skill_Level__c, Checks__c, Part_Codes__c, Estimated_Hours__c
                    FROM SG_Fault_Rule__mdt ORDER BY MasterLabel
                ]) faultRules.put(r.MasterLabel, r);
            }
            return faultRules;
        }
        private set;
    }
    public static SG_Fault_Rule__mdt faultRule(String faultType) {
        SG_Fault_Rule__mdt r = faultRules.get(faultType);
        return r == null ? faultRules.get('General Inspection') : r;
    }
    public static Integer slaHours(String priority) {
        Decimal h = priority == 'Critical' ? settings.SLA_Critical_Hours__c
            : priority == 'High' ? settings.SLA_High_Hours__c
            : priority == 'Medium' ? settings.SLA_Medium_Hours__c : settings.SLA_Low_Hours__c;
        return h.intValue();
    }
    @TestVisible
    private static void useSettings(SG_Setting__mdt s) {
        settings = s;
    }
    public static Boolean useExternalAI() {
        return settings.AI_Mode__c == 'External';
    }
}
