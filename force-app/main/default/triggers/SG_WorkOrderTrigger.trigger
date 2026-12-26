trigger SG_WorkOrderTrigger on WorkOrder (before update, after update) {
    if (Trigger.isBefore) SG_WorkOrderTriggerHandler.beforeUpdate(Trigger.new, Trigger.oldMap);
    else SG_WorkOrderTriggerHandler.afterUpdate(Trigger.new, Trigger.oldMap);
}
