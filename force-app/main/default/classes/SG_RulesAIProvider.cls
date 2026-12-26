/** Works offline at no cost. Uses only the facts in the request, so it cannot invent any. */
public with sharing class SG_RulesAIProvider implements SG_AIProvider {
    private static final List<String> DANGER_WORDS = new List<String>{ 'smoke', 'fire', 'sparks', 'sparking', 'arcing', 'explosion', 'electric shock' };

    public SG_AIResult run(SG_AIRequest q) {
        SG_AIResult r = new SG_AIResult();
        r.model = SG_Config.RULE_VERSION;
        if (q.taskType == 'Fault Triage') triage(q, r);
        else if (q.taskType == 'Diagnostic Checks') checks(q, r);
        else if (q.taskType == 'Job Summary') summary(q, r);
        else if (q.taskType == 'Customer Update') customerUpdate(q, r);
        else if (q.taskType == 'Visual Inspection') {
            r.text = 'No automatic image check is available. Inspect the equipment in person and record what you see.';
            r.explanation = 'Rules cannot read images. This needs the external AI mode.';
            r.confidence = 0;
        } else throw new IllegalArgumentException('Unknown task: ' + q.taskType);
        return r;
    }

    private void triage(SG_AIRequest q, SG_AIResult r) {
        String text = ' ' + (q.reportText == null ? '' : q.reportText.toLowerCase().replaceAll('[^a-z ]', ' ').replaceAll(' +', ' ')) + ' ';
        String best = 'General Inspection';
        Integer bestScore = 0, second = 0;
        List<String> bestHits = new List<String>();
        for (String fault : SG_Config.faultRules.keySet()) {
            SG_Fault_Rule__mdt rule = SG_Config.faultRules.get(fault);
            if (rule.Keywords__c == null) continue;
            List<String> hits = new List<String>();
            for (String word : rule.Keywords__c.split(',')) if (text.contains(' ' + word.trim())) hits.add(word.trim());
            Integer points = hits.size();
            if (q.health != null && q.health.Likely_Fault__c == fault) points += 2;
            if (q.faultHint == fault) points += 2;
            if (points > bestScore) { second = bestScore; bestScore = points; best = fault; bestHits = hits; }
            else if (points > second) second = points;
        }
        Boolean unclear = bestScore == 0 || bestScore == second;
        String danger;
        for (String word : DANGER_WORDS) if (text.contains(' ' + word)) danger = word;
        String priority;
        if (danger != null || (q.health != null && q.health.Health_Status__c == 'Critical')) priority = 'Critical';
        else if (q.casePriority == 'High' || (q.health != null && q.health.Health_Status__c == 'High Risk')) priority = 'High';
        else priority = q.casePriority == 'Low' ? 'Low' : 'Medium';

        r.confidence = unclear ? 30 : Math.min(90, 50 + 10 * (bestScore - second) + 5 * bestScore);
        r.text = 'Fault type: ' + best + '. Priority: ' + priority + '.' + (unclear ? ' The report is unclear, so check it yourself.' : '');
        r.explanation = (bestHits.isEmpty() ? 'No fault words in the report.' : 'Words found: ' + String.join(bestHits, ', ') + '.')
            + (q.health == null ? ' No sensor score for this asset.' : ' Sensor score ' + q.health.Risk_Score__c + ' (' + q.health.Health_Status__c + ').')
            + (danger == null ? '' : ' Priority raised because the report mentions "' + danger + '".');
        r.evidence = q.facts();
        r.payload = JSON.serialize(new Map<String, Object>{ 'faultType' => best, 'priority' => priority });
    }
    private void checks(SG_AIRequest q, SG_AIResult r) {
        SG_Fault_Rule__mdt rule = SG_Config.faultRule(q.job.Fault_Type__c);
        r.text = rule.Checks__c;
        r.explanation = 'Standard checks for ' + rule.MasterLabel + '. Follow the approved site procedure first.';
        r.evidence = q.facts();
        r.confidence = 80;
    }
    private void summary(SG_AIRequest q, SG_AIResult r) {
        Boolean noNotes = String.isBlank(q.notes);
        r.text = noNotes
            ? 'There are no technician notes yet, so no summary can be drafted.'
            : 'Fault: ' + q.job.Fault_Type__c + ' on ' + q.asset.Name + '.\nWork recorded by the technician: ' + q.notes.trim()
                + (q.health == null ? '' : '\nSensor status when drafted: ' + q.health.Health_Status__c + ', score ' + q.health.Risk_Score__c + '.');
        r.explanation = 'Built from the technician notes and the job record. Nothing was added.';
        r.evidence = q.facts();
        r.confidence = noNotes ? 0 : 85;
    }
    private void customerUpdate(SG_AIRequest q, SG_AIResult r) {
        String state = q.job.Status == 'Completed' || q.job.Status == 'Closed' ? 'Our engineer has completed the visit.'
            : q.job.Status == 'In Progress' ? 'Our engineer is on site now.'
            : q.job.Status == 'Scheduled' || q.job.Status == 'Dispatched' ? 'An engineer has been assigned.'
            : 'We are reviewing the report and will assign an engineer.';
        r.text = 'Hello,\n\nThis is an update on work order ' + q.job.WorkOrderNumber + ' for ' + q.asset.Name + '. ' + state
            + (String.isBlank(q.notes) ? '' : '\n\nWork carried out: ' + q.notes.trim()) + '\n\nSmartGrid Services UK';
        r.explanation = 'Built from the job status and notes. Check it before you send it.';
        r.evidence = q.facts();
        r.confidence = 80;
    }
}
