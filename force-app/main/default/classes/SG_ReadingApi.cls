/**
 * POST /services/apexrest/smartgrid/v1/readings
 * Body: one reading, or a list of up to 100. Callers sign in with OAuth and need the
 * SmartGrid Sensor Integration permission set.
 */
@RestResource(urlMapping='/smartgrid/v1/readings/*')
global with sharing class SG_ReadingApi {
    private static final Integer MAX_BYTES = 100000;

    @HttpPost
    global static void post() {
        if (!FeatureManagement.checkPermission('SG_Send_Readings')) {
            respond(403, new Map<String, Object>{ 'error' => 'The SmartGrid Sensor Integration permission set is required.' });
            return;
        }
        Blob body = RestContext.request.requestBody;
        if (body == null || body.size() == 0) { respond(400, new Map<String, Object>{ 'error' => 'The body is empty.' }); return; }
        if (body.size() > MAX_BYTES) { respond(413, new Map<String, Object>{ 'error' => 'The body is larger than 100 KB.' }); return; }

        List<Object> items;
        try {
            Object parsed = JSON.deserializeUntyped(body.toString());
            items = parsed instanceof List<Object> ? (List<Object>) parsed : new List<Object>{ parsed };
        } catch (Exception e) {
            respond(400, new Map<String, Object>{ 'error' => 'The body is not valid JSON.' });
            return;
        }
        if (items.isEmpty() || items.size() > SG_ReadingService.MAX_READINGS) {
            respond(400, new Map<String, Object>{ 'error' => 'Send between 1 and 100 readings.' });
            return;
        }
        List<SG_ReadingService.Result> results = SG_ReadingService.ingest(items);
        Integer accepted = 0, duplicates = 0, rejected = 0;
        for (SG_ReadingService.Result r : results) {
            if (r.status == 'accepted') accepted++;
            else if (r.status == 'duplicate') duplicates++;
            else rejected++;
        }
        Integer code = rejected == results.size() ? 400 : accepted > 0 ? 201 : 200;
        respond(code, new Map<String, Object>{
            'accepted' => accepted, 'duplicates' => duplicates, 'rejected' => rejected, 'results' => results
        });
    }
    private static void respond(Integer code, Map<String, Object> body) {
        RestContext.response.statusCode = code;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(body, true));
    }
}
