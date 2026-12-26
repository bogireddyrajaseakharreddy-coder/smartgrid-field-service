/** Stores rejected payloads and failed jobs so that support can find and replay them. */
public without sharing class SG_ErrorLog {
    public static SG_Integration_Error__c build(String source, String message, String payload, String status, Integer attempts) {
        return new SG_Integration_Error__c(
            Source__c = source, Message__c = left(message, 4000), Payload__c = left(payload, 32000),
            Status__c = status, Attempts__c = attempts
        );
    }
    public static void log(String source, String message, String payload, String status, Integer attempts) {
        insert build(source, message, payload, status, attempts);
    }
    private static String left(String s, Integer n) {
        return s == null ? null : s.left(n);
    }
}
