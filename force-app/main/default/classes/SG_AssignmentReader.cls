/** Reads assignments in system context so that the access check itself is not limited by sharing. */
public without sharing class SG_AssignmentReader {
    public static Boolean isAssigned(Id workOrderId, Id userId) {
        Set<Id> appointmentIds = new Map<Id, ServiceAppointment>([
            SELECT Id FROM ServiceAppointment WHERE ParentRecordId = :workOrderId AND Status != 'Canceled'
        ]).keySet();
        if (appointmentIds.isEmpty()) return false;
        return ![
            SELECT Id FROM AssignedResource
            WHERE ServiceAppointmentId IN :appointmentIds AND ServiceResource.RelatedRecordId = :userId LIMIT 1
        ].isEmpty();
    }
}
