/** Transparent, rules-based risk score. Every point in the score is explained in Reason. */
public without sharing class SG_RiskScoringService {
    public static final Set<String> ALERT_STATUSES = new Set<String>{ 'High Risk', 'Critical' };

    public class Evaluation {
        public Integer score = 0;
        public String status = 'Healthy';
        public String likelyFault;
        public List<String> reasons = new List<String>();
    }

    public static void score(Set<Id> assetIds) {
        Map<Id, Asset> assets = new Map<Id, Asset>([
            SELECT Id, Name, External_Asset_Id__c, Criticality__c FROM Asset WHERE Id IN :assetIds FOR UPDATE
        ]);
        Map<Id, Map<String, List<Decimal>>> values = new Map<Id, Map<String, List<Decimal>>>();
        Map<Id, Datetime> lastReading = new Map<Id, Datetime>();
        for (SG_Sensor_Reading__c r : [
            SELECT Asset__c, Metric__c, Value__c, Captured_At__c FROM SG_Sensor_Reading__c
            WHERE Asset__c IN :assetIds AND Quality_Status__c IN ('Valid', 'Late') AND Captured_At__c >= :System.now().addHours(-24)
            ORDER BY Captured_At__c DESC LIMIT 5000
        ]) {
            if (!values.containsKey(r.Asset__c)) {
                values.put(r.Asset__c, new Map<String, List<Decimal>>());
                lastReading.put(r.Asset__c, r.Captured_At__c);
            }
            Map<String, List<Decimal>> byMetric = values.get(r.Asset__c);
            if (!byMetric.containsKey(r.Metric__c)) byMetric.put(r.Metric__c, new List<Decimal>());
            if (byMetric.get(r.Metric__c).size() < 5) byMetric.get(r.Metric__c).add(r.Value__c);
        }
        Map<Id, Asset_Health__c> before = new Map<Id, Asset_Health__c>();
        for (Asset_Health__c h : [SELECT Asset__c, Health_Status__c FROM Asset_Health__c WHERE Asset__c IN :assetIds]) before.put(h.Asset__c, h);

        List<Asset_Health__c> healths = new List<Asset_Health__c>();
        List<Asset_Risk_Alert__e> alerts = new List<Asset_Risk_Alert__e>();
        for (Id assetId : values.keySet()) {
            Asset a = assets.get(assetId);
            Evaluation e = evaluate(values.get(assetId), a.Criticality__c);
            String oldStatus = before.containsKey(assetId) ? before.get(assetId).Health_Status__c : null;
            Asset_Health__c h = new Asset_Health__c(
                Asset__c = assetId, Asset_Key__c = assetId, Risk_Score__c = e.score, Health_Status__c = e.status,
                Reason__c = String.join(e.reasons, ' ').left(2000), Likely_Fault__c = e.likelyFault,
                Predicted_Failure_Window__c = window(e.status), Calculated_At__c = System.now(),
                Last_Reading_At__c = lastReading.get(assetId), Rule_Version__c = SG_Config.RULE_VERSION
            );
            if (crossed(oldStatus, e.status)) {
                h.Alerted_At__c = System.now();
                h.Acknowledged_At__c = null;
                h.Acknowledged_By__c = null;
                alerts.add(new Asset_Risk_Alert__e(
                    Asset_Id__c = assetId, Asset_Name__c = a.Name, Risk_Score__c = e.score,
                    Health_Status__c = e.status, Reason__c = h.Reason__c
                ));
            }
            healths.add(h);
        }
        upsert healths Asset_Key__c;
        for (Database.SaveResult sr : EventBus.publish(alerts)) {
            if (!sr.isSuccess()) throw new ScoringException('Alert was not published: ' + sr.getErrors()[0].getMessage());
        }
    }

    /** values: newest first, at most five for each metric. */
    public static Evaluation evaluate(Map<String, List<Decimal>> values, String criticality) {
        Evaluation e = new Evaluation();
        Integer elevated = 0;
        List<String> metrics = new List<String>(values.keySet());
        metrics.sort();
        for (String metric : metrics) {
            SG_Risk_Threshold__mdt t = SG_Config.thresholds.get(metric);
            List<Decimal> v = values.get(metric);
            if (t == null || v.isEmpty()) continue;
            Decimal s = metricScore(v[0], t);
            String reason = metric.capitalize() + ' ' + number(v[0]) + ' ' + t.Unit__c + ' ' + band(v[0], t) + '.';
            if (v.size() >= 3 && v[0] >= t.High__c && v[1] >= t.High__c && v[2] >= t.High__c) {
                s += 5;
                reason += ' Sustained over the last 3 readings (+5).';
            }
            if (s >= 40) elevated++;
            if (s > e.score) {
                e.score = s.intValue();
                e.likelyFault = s >= 40 ? t.Fault_Type__c : null;
            }
            e.reasons.add(reason);
        }
        if (e.score >= 40) {
            if (elevated > 1) {
                e.score += 5 * (elevated - 1);
                e.reasons.add(elevated + ' metrics are elevated (+' + 5 * (elevated - 1) + ').');
            }
            Integer bump = criticality == 'Critical' ? 5 : criticality == 'High' ? 3 : 0;
            if (bump > 0) {
                e.score += bump;
                e.reasons.add(criticality + ' criticality asset (+' + bump + ').');
            }
        }
        e.score = Math.min(100, e.score);
        e.status = e.score >= 90 ? 'Critical' : e.score >= 70 ? 'High Risk' : e.score >= 40 ? 'Watch' : 'Healthy';
        return e;
    }
    /** 0-39 below warning, 40-69 warning band, 70-89 high band, 90-100 critical band. */
    @TestVisible
    private static Decimal metricScore(Decimal v, SG_Risk_Threshold__mdt t) {
        if (v >= t.Critical__c) return Math.min(100, 90 + (v - t.Critical__c) / t.Critical__c * 50);
        if (v >= t.High__c) return Math.min(89, 70 + (v - t.High__c) / (t.Critical__c - t.High__c) * 20);
        if (v >= t.Warning__c) return Math.min(69, 40 + (v - t.Warning__c) / (t.High__c - t.Warning__c) * 30);
        return Math.max(0, Math.min(39, v / t.Warning__c * 40));
    }
    private static String band(Decimal v, SG_Risk_Threshold__mdt t) {
        if (v >= t.Critical__c) return 'is at or above the critical limit of ' + number(t.Critical__c);
        if (v >= t.High__c) return 'is at or above the high limit of ' + number(t.High__c);
        if (v >= t.Warning__c) return 'is at or above the warning limit of ' + number(t.Warning__c);
        return 'is within the normal range';
    }
    private static String number(Decimal d) {
        return d.stripTrailingZeros().toPlainString();
    }
    private static Boolean crossed(String oldStatus, String newStatus) {
        return ALERT_STATUSES.contains(newStatus) && oldStatus != newStatus && !(oldStatus == 'Critical' && newStatus == 'High Risk');
    }
    private static String window(String status) {
        return status == 'Critical' ? 'Within 7 days (rule estimate)'
            : status == 'High Risk' ? '7 to 30 days (rule estimate)'
            : status == 'Watch' ? '30 to 90 days (rule estimate)' : 'No failure expected (rule estimate)';
    }
    public class ScoringException extends Exception {}
}
