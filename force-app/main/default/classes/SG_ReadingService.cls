/** Validates and stores sensor readings. Safe to call again with the same payload. */
public without sharing class SG_ReadingService {
    public static final Integer MAX_READINGS = 100;

    public class Result {
        @AuraEnabled public Integer index;
        @AuraEnabled public String status; // accepted, duplicate, rejected
        @AuraEnabled public String message;
        @AuraEnabled public String eventId;
        @AuraEnabled public Id readingId;
    }

    public static List<Result> ingest(List<Object> items) {
        List<Result> results = new List<Result>();
        List<SG_Sensor_Reading__c> parsed = new List<SG_Sensor_Reading__c>();
        List<SG_Integration_Error__c> errors = new List<SG_Integration_Error__c>();
        Set<String> assetKeys = new Set<String>();
        for (Object item : items) {
            if (item instanceof Map<String, Object>) assetKeys.add(text((Map<String, Object>) item, 'assetExternalId'));
        }
        assetKeys.remove(null);
        Map<String, Asset> assets = new Map<String, Asset>();
        for (Asset a : [SELECT Id, External_Asset_Id__c FROM Asset WHERE External_Asset_Id__c IN :assetKeys]) {
            assets.put(a.External_Asset_Id__c.toUpperCase(), a);
        }

        for (Integer i = 0; i < items.size(); i++) {
            Result r = new Result();
            r.index = i;
            SG_Sensor_Reading__c reading = null;
            try {
                reading = parse(items[i], assets);
                r.eventId = reading.Event_Id__c;
            } catch (ReadingException e) {
                r.status = 'rejected';
                r.message = e.getMessage();
                errors.add(SG_ErrorLog.build('Sensor API', e.getMessage(), JSON.serialize(items[i]), 'Rejected', 1));
            }
            results.add(r);
            parsed.add(reading);
        }

        Set<String> eventIds = new Set<String>();
        Set<Id> assetIds = new Set<Id>();
        for (SG_Sensor_Reading__c s : parsed) {
            if (s != null) { eventIds.add(s.Event_Id__c); assetIds.add(s.Asset__c); }
        }
        Set<String> seen = new Set<String>();
        for (SG_Sensor_Reading__c s : [SELECT Event_Id__c FROM SG_Sensor_Reading__c WHERE Event_Id__c IN :eventIds]) {
            seen.add(s.Event_Id__c.toLowerCase());
        }
        Map<String, Datetime> latest = new Map<String, Datetime>();
        for (AggregateResult ar : [
            SELECT Asset__c a, Metric__c m, MAX(Captured_At__c) t FROM SG_Sensor_Reading__c
            WHERE Asset__c IN :assetIds GROUP BY Asset__c, Metric__c
        ]) latest.put(ar.get('a') + '|' + ar.get('m'), (Datetime) ar.get('t'));

        List<SG_Sensor_Reading__c> toInsert = new List<SG_Sensor_Reading__c>();
        List<Integer> positions = new List<Integer>();
        for (Integer i = 0; i < parsed.size(); i++) {
            SG_Sensor_Reading__c s = parsed[i];
            if (s == null) continue;
            if (!seen.add(s.Event_Id__c.toLowerCase())) {
                results[i].status = 'duplicate';
                results[i].message = 'This event was already stored.';
                continue;
            }
            SG_Risk_Threshold__mdt t = SG_Config.thresholds.get(s.Metric__c);
            String key = s.Asset__c + '|' + s.Metric__c;
            Datetime newest = latest.get(key);
            if (s.Value__c < t.Min_Valid__c || s.Value__c > t.Max_Valid__c) s.Quality_Status__c = 'Suspect';
            else if (newest != null && s.Captured_At__c < newest) s.Quality_Status__c = 'Late';
            else s.Quality_Status__c = 'Valid';
            if (newest == null || s.Captured_At__c > newest) latest.put(key, s.Captured_At__c);
            toInsert.add(s);
            positions.add(i);
        }

        List<Database.SaveResult> saves = Database.insert(toInsert, false);
        for (Integer i = 0; i < saves.size(); i++) {
            Result r = results[positions[i]];
            if (saves[i].isSuccess()) {
                r.status = 'accepted';
                r.readingId = saves[i].getId();
                r.message = 'Stored as ' + toInsert[i].Quality_Status__c + '.';
            } else if (saves[i].getErrors()[0].getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                r.status = 'duplicate';
                r.message = 'This event was already stored.';
            } else {
                r.status = 'rejected';
                r.message = saves[i].getErrors()[0].getMessage();
                errors.add(SG_ErrorLog.build('Sensor API', r.message, JSON.serialize(items[positions[i]]), 'Rejected', 1));
            }
        }
        insert errors;
        return results;
    }

    private static SG_Sensor_Reading__c parse(Object item, Map<String, Asset> assets) {
        if (!(item instanceof Map<String, Object>)) throw new ReadingException('Each reading must be a JSON object.');
        Map<String, Object> m = (Map<String, Object>) item;
        String assetKey = text(m, 'assetExternalId');
        if (String.isBlank(assetKey)) throw new ReadingException('assetExternalId is required.');
        Asset a = assets.get(assetKey.toUpperCase());
        if (a == null) throw new ReadingException('Unknown asset: ' + assetKey.left(80));

        String metric = text(m, 'metric');
        metric = metric == null ? null : metric.toLowerCase();
        SG_Risk_Threshold__mdt t = SG_Config.thresholds.get(metric);
        if (t == null) throw new ReadingException('metric must be one of: ' + String.join(new List<String>(SG_Config.thresholds.keySet()), ', '));

        Object raw = m.get('value');
        if (!(raw instanceof Decimal || raw instanceof Double || raw instanceof Integer || raw instanceof Long)) {
            throw new ReadingException('value must be a number.');
        }
        Decimal value = Decimal.valueOf(String.valueOf(raw));
        if (Math.abs(value) > 99999999) throw new ReadingException('value is too large.');
        String unit = text(m, 'unit');
        if (unit != null && !unit.equalsIgnoreCase(t.Unit__c)) throw new ReadingException('unit for ' + metric + ' must be ' + t.Unit__c + '.');

        Datetime captured = parseTime(text(m, 'capturedAt'));
        if (captured > System.now().addMinutes(5)) throw new ReadingException('capturedAt is in the future.');

        String source = text(m, 'source');
        if (source != null && source.length() > 80) throw new ReadingException('source is longer than 80 characters.');
        String eventId = text(m, 'eventId');
        if (eventId != null && eventId.length() > 80) throw new ReadingException('eventId is longer than 80 characters.');
        if (String.isBlank(eventId)) {
            // The same reading sent twice gives the same ID, so a retry is still recognised.
            eventId = EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',
                Blob.valueOf(assetKey.toUpperCase() + '|' + metric + '|' + captured.getTime() + '|' + source)));
        }
        return new SG_Sensor_Reading__c(
            Asset__c = a.Id, Metric__c = metric, Value__c = value, Unit__c = t.Unit__c,
            Captured_At__c = captured, Source__c = source, Event_Id__c = eventId
        );
    }

    private static Datetime parseTime(String s) {
        if (String.isBlank(s)) throw new ReadingException('capturedAt is required.');
        try {
            return (Datetime) JSON.deserialize(JSON.serialize(s), Datetime.class);
        } catch (Exception e) {
            throw new ReadingException('capturedAt must be an ISO 8601 time, for example 2026-12-26T10:15:00Z.');
        }
    }
    private static String text(Map<String, Object> m, String key) {
        Object v = m.get(key);
        return v == null ? null : String.valueOf(v).trim();
    }
    public class ReadingException extends Exception {}
}
