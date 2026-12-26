/** Permission checks shared by every controller. */
public with sharing class SG_Access {
    public static Boolean isDispatcher() {
        return FeatureManagement.checkPermission('SG_Dispatch');
    }
    public static Boolean isTechnician() {
        return FeatureManagement.checkPermission('SG_Field_Work');
    }
    public static void requireDispatcher() {
        if (!isDispatcher()) throw error('You need the SmartGrid Dispatcher permission set to do this.');
    }
    /** Dispatchers may open any job. Technicians may open only jobs assigned to them. */
    public static void requireJobAccess(Id workOrderId) {
        if (isDispatcher()) return;
        if (isTechnician() && isAssigned(workOrderId, UserInfo.getUserId())) return;
        throw error('This job is not assigned to you.');
    }
    public static Boolean isAssigned(Id workOrderId, Id userId) {
        return SG_AssignmentReader.isAssigned(workOrderId, userId);
    }
    public static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}
