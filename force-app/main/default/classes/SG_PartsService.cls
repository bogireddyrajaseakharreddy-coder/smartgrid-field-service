/** Checks, reserves, uses and releases parts. It never orders stock. */
public without sharing class SG_PartsService {
    public class PartLine {
        @AuraEnabled public Id id;
        @AuraEnabled public String partName;
        @AuraEnabled public String code;
        @AuraEnabled public String warehouse;
        @AuraEnabled public Decimal required;
        @AuraEnabled public Decimal onHand;
        @AuraEnabled public Decimal reservedForOthers;
        @AuraEnabled public Decimal reservedHere;
        @AuraEnabled public Decimal available;
        @AuraEnabled public String status; // Reserved, Available, Short
    }

    public static List<PartLine> lines(Id workOrderId) {
        List<ProductRequired> needs = needs(new Set<Id>{ workOrderId });
        Map<Id, List<ProductItem>> stock = stock(needs, false);
        List<PartLine> result = new List<PartLine>();
        for (ProductRequired n : needs) {
            PartLine l = new PartLine();
            l.id = n.Id;
            l.partName = n.Product2.Name;
            l.code = n.Product2.ProductCode;
            l.required = n.QuantityRequired;
            l.reservedHere = nz(n.Reserved_Quantity__c);
            ProductItem item = pick(stock.get(n.Product2Id), n.Reserved_From__c);
            l.warehouse = item == null ? 'No stock record' : item.Location.Name;
            l.onHand = item == null ? 0 : item.QuantityOnHand;
            l.reservedForOthers = item == null ? 0 : Math.max(0, nz(item.Reserved_Quantity__c) - l.reservedHere);
            l.available = l.onHand - l.reservedForOthers - l.reservedHere;
            l.status = l.reservedHere >= l.required ? 'Reserved' : l.available >= l.required ? 'Available' : 'Short';
            result.add(l);
        }
        return result;
    }

    /** Reserves what is in stock. Returns the names of parts that are short. */
    public static List<String> reserve(Id workOrderId) {
        List<ProductRequired> needs = needs(new Set<Id>{ workOrderId });
        Map<Id, List<ProductItem>> stock = stock(needs, true);
        Map<Id, ProductItem> changed = new Map<Id, ProductItem>();
        List<ProductRequired> updates = new List<ProductRequired>();
        List<String> shortages = new List<String>();
        Map<Id, String> replenish = new Map<Id, String>();
        Map<Id, ProductItem> replenishItems = new Map<Id, ProductItem>();
        for (ProductRequired n : needs) {
            if (nz(n.Reserved_Quantity__c) >= n.QuantityRequired) continue;
            ProductItem item = pick(stock.get(n.Product2Id), null);
            if (item == null) { shortages.add(n.Product2.Name); continue; }
            Decimal free = item.QuantityOnHand - nz(item.Reserved_Quantity__c);
            if (free < n.QuantityRequired) {
                shortages.add(n.Product2.Name);
                replenish.put(item.Id, 'Needs ' + n.QuantityRequired.intValue() + ', only ' + free.intValue() + ' free.');
                replenishItems.put(item.Id, item);
                continue;
            }
            item.Reserved_Quantity__c = nz(item.Reserved_Quantity__c) + n.QuantityRequired;
            changed.put(item.Id, item);
            updates.add(new ProductRequired(Id = n.Id, Reserved_Quantity__c = n.QuantityRequired, Reserved_From__c = item.Id));
            Decimal left = free - n.QuantityRequired;
            if (item.Reorder_Point__c != null && left <= item.Reorder_Point__c) {
                replenish.put(item.Id, left.intValue() + ' free after this reservation. Reorder point is ' + item.Reorder_Point__c.intValue() + '.');
                replenishItems.put(item.Id, item);
            }
        }
        update changed.values();
        update updates;
        recommendReplenishment(workOrderId, replenish, replenishItems);
        return shortages;
    }

    private static void recommendReplenishment(Id workOrderId, Map<Id, String> reasons, Map<Id, ProductItem> items) {
        Set<String> pending = new Set<String>();
        for (AI_Recommendation__c r : [
            SELECT Related_Record_Id__c FROM AI_Recommendation__c
            WHERE Recommendation_Type__c = 'Parts Replenishment' AND Status__c = 'Pending' AND Related_Record_Id__c IN :reasons.keySet()
        ]) pending.add(r.Related_Record_Id__c);
        List<SG_AIService.Draft> drafts = new List<SG_AIService.Draft>();
        for (Id itemId : reasons.keySet()) {
            if (pending.contains(itemId)) continue;
            ProductItem item = items.get(itemId);
            Integer quantity = Math.max(5, nz(item.Reorder_Point__c).intValue() * 2);
            SG_AIResult r = new SG_AIResult();
            r.model = SG_Config.RULE_VERSION;
            r.text = 'Ask stores to replenish ' + item.Product2.Name + ' at ' + item.Location.Name + '. Suggested quantity: ' + quantity + '.';
            r.explanation = reasons.get(itemId) + ' Suggested quantity is twice the reorder point, at least 5.';
            r.evidence = 'Stock record ' + item.ProductItemNumber;
            r.confidence = 90;
            SG_AIService.Draft d = new SG_AIService.Draft(workOrderId, null, 'Parts Replenishment', r);
            d.relatedId = itemId;
            drafts.add(d);
        }
        SG_AIService.save(drafts);
    }

    public static void consume(Set<Id> workOrderIds) {
        settle(workOrderIds, true);
    }
    public static void release(Set<Id> workOrderIds) {
        settle(workOrderIds, false);
    }
    private static void settle(Set<Id> workOrderIds, Boolean used) {
        List<ProductRequired> needs = needs(workOrderIds);
        Set<Id> itemIds = new Set<Id>();
        for (ProductRequired n : needs) if (nz(n.Reserved_Quantity__c) > 0 && n.Reserved_From__c != null) itemIds.add(n.Reserved_From__c);
        if (itemIds.isEmpty()) return;
        Map<Id, ProductItem> items = new Map<Id, ProductItem>([SELECT Id, Reserved_Quantity__c FROM ProductItem WHERE Id IN :itemIds FOR UPDATE]);
        List<ProductConsumed> consumed = new List<ProductConsumed>();
        List<ProductRequired> cleared = new List<ProductRequired>();
        for (ProductRequired n : needs) {
            ProductItem item = n.Reserved_From__c == null ? null : items.get(n.Reserved_From__c);
            if (item == null || nz(n.Reserved_Quantity__c) == 0) continue;
            item.Reserved_Quantity__c = Math.max(0, nz(item.Reserved_Quantity__c) - n.Reserved_Quantity__c);
            // Field Service lowers the quantity on hand when a Product Consumed record is added.
            if (used) consumed.add(new ProductConsumed(WorkOrderId = n.ParentRecordId, ProductItemId = item.Id, QuantityConsumed = n.Reserved_Quantity__c));
            cleared.add(new ProductRequired(Id = n.Id, Reserved_Quantity__c = 0, Reserved_From__c = null));
        }
        update items.values();
        insert consumed;
        update cleared;
    }

    private static List<ProductRequired> needs(Set<Id> workOrderIds) {
        return [
            SELECT Id, ParentRecordId, Product2Id, Product2.Name, Product2.ProductCode, QuantityRequired, Reserved_Quantity__c, Reserved_From__c
            FROM ProductRequired WHERE ParentRecordId IN :workOrderIds ORDER BY Product2.Name
        ];
    }
    private static Map<Id, List<ProductItem>> stock(List<ProductRequired> needs, Boolean lockRows) {
        Set<Id> productIds = new Set<Id>();
        for (ProductRequired n : needs) productIds.add(n.Product2Id);
        if (lockRows) {
            List<ProductItem> locked = [SELECT Id FROM ProductItem WHERE Product2Id IN :productIds FOR UPDATE];
        }
        Map<Id, List<ProductItem>> result = new Map<Id, List<ProductItem>>();
        for (ProductItem i : [
            SELECT Id, ProductItemNumber, Product2Id, Product2.Name, Location.Name, QuantityOnHand, Reserved_Quantity__c, Reorder_Point__c
            FROM ProductItem WHERE Product2Id IN :productIds
        ]) {
            if (!result.containsKey(i.Product2Id)) result.put(i.Product2Id, new List<ProductItem>());
            result.get(i.Product2Id).add(i);
        }
        return result;
    }
    /** The reserved record if there is one, otherwise the record with the most free stock. */
    private static ProductItem pick(List<ProductItem> items, String reservedFrom) {
        ProductItem best;
        if (items == null) return null;
        for (ProductItem i : items) {
            if (reservedFrom != null && String.valueOf(i.Id) == reservedFrom) return i;
            if (best == null || i.QuantityOnHand - nz(i.Reserved_Quantity__c) > best.QuantityOnHand - nz(best.Reserved_Quantity__c)) best = i;
        }
        return best;
    }
    private static Decimal nz(Decimal d) {
        return d == null ? 0 : d;
    }
}
