/** Ranks technicians on skill (35), territory (20), availability (20), workload (15) and travel (10). */
public without sharing class SG_TechnicianMatcher {
    public class Candidate implements Comparable {
        @AuraEnabled public Id resourceId;
        @AuraEnabled public String name;
        @AuraEnabled public Boolean eligible = true;
        @AuraEnabled public Integer score = 0;
        @AuraEnabled public List<String> reasons = new List<String>();
        @AuraEnabled public Datetime start;
        @AuraEnabled public Integer openJobs = 0;
        @AuraEnabled public Integer travelMinutes;
        public Integer compareTo(Object other) {
            Candidate o = (Candidate) other;
            if (eligible != o.eligible) return eligible ? -1 : 1;
            if (score != o.score) return score > o.score ? -1 : 1;
            return name.compareTo(o.name);
        }
    }
    private class Slot {
        Datetime startsAt;
        Datetime endsAt;
        Slot(Datetime a, Datetime b) { startsAt = a; endsAt = b; }
    }

    public static List<Candidate> rank(Id workOrderId) {
        WorkOrder w = [
            SELECT Id, Priority, Fault_Type__c, ServiceTerritoryId, ServiceTerritory.Name, ServiceTerritory.OperatingHours.TimeZone, Asset.Site_Latitude__c, Asset.Site_Longitude__c
            FROM WorkOrder WHERE Id = :workOrderId
        ];
        SkillRequirement need;
        for (SkillRequirement s : [SELECT SkillId, Skill.MasterLabel, SkillLevel FROM SkillRequirement WHERE RelatedRecordId = :workOrderId LIMIT 1]) need = s;
        Integer minutes = duration(w.Fault_Type__c);
        // Working hours follow the territory's time zone, not the time zone of the person looking.
        String zone = w.ServiceTerritory.OperatingHours.TimeZone;
        TimeZone tz = TimeZone.getTimeZone(zone == null ? 'Europe/London' : zone);
        Datetime firstSlot = firstSlot(w.Priority, System.now(), tz);

        Map<Id, ServiceResource> techs = new Map<Id, ServiceResource>([
            SELECT Id, Name, Home_Latitude__c, Home_Longitude__c,
                (SELECT SkillId, SkillLevel, EffectiveEndDate FROM ServiceResourceSkills),
                (SELECT ServiceTerritoryId FROM ServiceTerritories WHERE EffectiveEndDate = null OR EffectiveEndDate > :System.now())
            FROM ServiceResource WHERE SmartGrid_Technician__c = true AND IsActive = true
        ]);
        Map<Id, List<Slot>> busy = new Map<Id, List<Slot>>();
        Map<Id, Integer> workload = new Map<Id, Integer>();
        for (Id t : techs.keySet()) { busy.put(t, new List<Slot>()); workload.put(t, 0); }
        for (AssignedResource a : [
            SELECT ServiceResourceId, ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime FROM AssignedResource
            WHERE ServiceResourceId IN :techs.keySet() AND ServiceAppointment.Status NOT IN ('Canceled', 'Completed', 'Cannot Complete')
                AND ServiceAppointment.SchedEndTime >= :System.now()
            ORDER BY ServiceAppointment.SchedStartTime
        ]) {
            workload.put(a.ServiceResourceId, workload.get(a.ServiceResourceId) + 1);
            busy.get(a.ServiceResourceId).add(new Slot(a.ServiceAppointment.SchedStartTime, a.ServiceAppointment.SchedEndTime));
        }
        for (ResourceAbsence a : [
            SELECT ResourceId, Start, End FROM ResourceAbsence WHERE ResourceId IN :techs.keySet() AND End >= :System.now()
        ]) busy.get(a.ResourceId).add(new Slot(a.Start, a.End));

        List<Candidate> result = new List<Candidate>();
        for (ServiceResource t : techs.values()) {
            Candidate c = new Candidate();
            c.resourceId = t.Id;
            c.name = t.Name;
            c.openJobs = workload.get(t.Id);
            scoreSkill(c, t, need);
            if (t.ServiceTerritories.isEmpty()) {
                // Field Service refuses to schedule someone who belongs to no territory.
                c.eligible = false;
                c.reasons.add(0, 'Not a member of any service territory');
            }
            Boolean sameArea = false;
            for (ServiceTerritoryMember m : t.ServiceTerritories) if (m.ServiceTerritoryId == w.ServiceTerritoryId) sameArea = true;
            c.score += sameArea ? 20 : 5;
            c.reasons.add(sameArea ? 'Works in ' + w.ServiceTerritory.Name : 'Outside the job territory');
            c.start = findStart(firstSlot, minutes, busy.get(t.Id), w.Priority, tz);
            Decimal wait = (c.start.getTime() - firstSlot.getTime()) / 3600000.0;
            c.score += (20 * (1 - Math.min(48, wait) / 48)).intValue();
            c.reasons.add(wait < 1 ? 'Free at the first suitable time' : 'Free about ' + wait.intValue() + ' h after the first suitable time');
            c.score += Math.max(0, 15 - 3 * c.openJobs);
            c.reasons.add(c.openJobs + (c.openJobs == 1 ? ' open job' : ' open jobs'));
            Decimal km = distance(t.Home_Latitude__c, t.Home_Longitude__c, w.Asset.Site_Latitude__c, w.Asset.Site_Longitude__c);
            if (km != null) {
                // Straight-line distance x 1.3 for roads, at 45 km/h. A routing service would replace this.
                c.travelMinutes = (km * 1.3 / 45 * 60).intValue();
                c.score += Math.max(0, 10 - c.travelMinutes / 12);
                c.reasons.add('About ' + c.travelMinutes + ' min travel (estimate)');
            }
            if (!c.eligible) c.score = 0;
            result.add(c);
        }
        result.sort();
        return result;
    }

    private static void scoreSkill(Candidate c, ServiceResource t, SkillRequirement need) {
        if (need == null) { c.score += 20; c.reasons.add('No specific skill required'); return; }
        String label = need.Skill.MasterLabel;
        for (ServiceResourceSkill s : t.ServiceResourceSkills) {
            if (s.SkillId != need.SkillId) continue;
            if (s.EffectiveEndDate != null && s.EffectiveEndDate < System.now()) {
                c.eligible = false;
                c.reasons.add(label + ' certification has expired');
                return;
            }
            if (s.SkillLevel < need.SkillLevel) {
                c.eligible = false;
                c.reasons.add(label + ' level ' + s.SkillLevel.intValue() + ', needs ' + need.SkillLevel.intValue());
                return;
            }
            c.score += Math.min(35, 25 + 5 * (s.SkillLevel - need.SkillLevel).intValue());
            c.reasons.add(label + ' level ' + s.SkillLevel.intValue() + ' (needs ' + need.SkillLevel.intValue() + ')');
            return;
        }
        c.eligible = false;
        c.reasons.add('Does not hold ' + label);
    }

    /** Critical jobs start within about an hour at any time. Others start in working hours on weekdays. */
    @TestVisible
    private static Datetime firstSlot(String priority, Datetime fromTime, TimeZone tz) {
        Datetime t = Datetime.newInstanceGmt(fromTime.yearGmt(), fromTime.monthGmt(), fromTime.dayGmt(), fromTime.hourGmt(), 0, 0).addHours(1);
        return priority == 'Critical' ? t : workingTime(t, tz);
    }
    private static Datetime workingTime(Datetime t, TimeZone tz) {
        // Local holds the wall-clock time of the territory in its GMT fields.
        Datetime local = t.addSeconds(tz.getOffset(t) / 1000);
        Date day = local.dateGmt();
        if (local.hourGmt() >= 8 && local.hourGmt() < 16 && !isWeekend(day)) return t;
        if (local.hourGmt() >= 16) day = day.addDays(1);
        while (isWeekend(day)) day = day.addDays(1);
        Datetime opening = Datetime.newInstanceGmt(day, Time.newInstance(8, 0, 0, 0));
        return opening.addSeconds(-tz.getOffset(opening) / 1000);
    }
    private static Boolean isWeekend(Date day) {
        Integer weekday = Math.mod(Date.newInstance(1900, 1, 7).daysBetween(day), 7); // 0 is Sunday
        return weekday == 0 || weekday == 6;
    }
    private static Datetime findStart(Datetime start, Integer minutes, List<Slot> busy, String priority, TimeZone tz) {
        for (Integer i = 0; i < 50; i++) {
            Slot clash;
            for (Slot s : busy) if (s.startsAt < start.addMinutes(minutes) && s.endsAt > start) { clash = s; break; }
            if (clash == null) return start;
            start = priority == 'Critical' ? clash.endsAt : workingTime(clash.endsAt, tz);
        }
        return start;
    }
    public static Integer duration(String faultType) {
        return (SG_Config.faultRule(faultType).Estimated_Hours__c * 60).intValue();
    }
    private static Decimal distance(Decimal lat1, Decimal lon1, Decimal lat2, Decimal lon2) {
        if (lat1 == null || lon1 == null || lat2 == null || lon2 == null) return null;
        return System.Location.newInstance(lat1, lon1).getDistance(System.Location.newInstance(lat2, lon2), 'km');
    }

    /** Books the approved technician. The caller has checked the dispatcher permission. */
    public static Id assign(Id workOrderId, Id resourceId, String overrideReason) {
        WorkOrder w = [
            SELECT Id, Status, Fault_Type__c, AssetId, ServiceTerritoryId, SLA_Due__c FROM WorkOrder
            WHERE Id = :workOrderId AND SmartGrid_Job__c = true FOR UPDATE
        ];
        if (w.Status != 'Awaiting Approval') throw SG_Access.error('Confirm the triage first. Only jobs awaiting approval can be assigned.');
        // Locking the technician stops two dispatchers booking the same hour.
        List<ServiceResource> locked = [SELECT Id FROM ServiceResource WHERE Id = :resourceId FOR UPDATE];
        List<Candidate> ranked = rank(workOrderId);
        Candidate chosen;
        for (Candidate c : ranked) if (c.resourceId == resourceId) chosen = c;
        if (chosen == null) throw SG_Access.error('This technician is not active for SmartGrid jobs.');
        if (!chosen.eligible) throw SG_Access.error(chosen.name + ' cannot take this job: ' + chosen.reasons[0] + '.');
        Boolean top = ranked[0].resourceId == resourceId;
        if (!top && String.isBlank(overrideReason)) throw SG_Access.error('Say why you chose someone other than the top recommendation.');

        Datetime finish = chosen.start.addMinutes(duration(w.Fault_Type__c));
        ServiceAppointment sa = new ServiceAppointment(
            ParentRecordId = w.Id, ServiceTerritoryId = w.ServiceTerritoryId, Status = 'None', EarliestStartTime = System.now(),
            DueDate = w.SLA_Due__c > finish ? w.SLA_Due__c : finish, SchedStartTime = chosen.start, SchedEndTime = finish,
            Duration = duration(w.Fault_Type__c), DurationType = 'Minutes'
        );
        insert sa;
        insert new AssignedResource(ServiceAppointmentId = sa.Id, ServiceResourceId = resourceId, EstimatedTravelTime = chosen.travelMinutes);
        update new ServiceAppointment(Id = sa.Id, Status = 'Scheduled');
        update new WorkOrder(Id = w.Id, Approved_By__c = UserInfo.getUserId(), Approved_At__c = System.now(), Status = 'Scheduled');

        SG_AIResult r = new SG_AIResult();
        r.model = SG_Config.RULE_VERSION;
        r.text = 'Recommended: ' + ranked[0].name + ' (' + ranked[0].score + '/100). Assigned: ' + chosen.name + ' (' + chosen.score + '/100).';
        r.explanation = String.join(chosen.reasons, '. ') + '.';
        r.evidence = ranked.size() + ' technicians compared on skill, territory, availability, workload and travel.';
        r.confidence = ranked[0].score;
        SG_AIService.Draft d = new SG_AIService.Draft(w.Id, w.AssetId, 'Technician', r);
        d.relatedId = resourceId;
        d.decision = top ? 'Approved' : 'Edited';
        d.reason = overrideReason;
        SG_AIService.save(new List<SG_AIService.Draft>{ d });
        return sa.Id;
    }
}
