/** Loads made-up data: 3 customers, 5 assets, 5 technicians, 10 parts and 20 readings. Does nothing if it is already there. */
public without sharing class SG_DemoData {
    @InvocableMethod(label='Load SmartGrid Demo Data' category='SmartGrid')
    public static void run() {
        load();
    }

    public static String load() {
        if ([SELECT COUNT() FROM Asset WHERE External_Asset_Id__c = 'TX-GLA-001'] > 0) return 'The demo data is already loaded.';
        OperatingHours hours = new OperatingHours(Name = 'SmartGrid UK Weekdays', TimeZone = 'Europe/London');
        insert hours;
        List<TimeSlot> slots = new List<TimeSlot>();
        for (String day : new List<String>{ 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday' }) {
            slots.add(new TimeSlot(OperatingHoursId = hours.Id, DayOfWeek = day, StartTime = Time.newInstance(8, 0, 0, 0), EndTime = Time.newInstance(17, 0, 0, 0), Type = 'Normal'));
        }
        insert slots;
        ServiceTerritory west = new ServiceTerritory(Name = 'SmartGrid Glasgow', OperatingHoursId = hours.Id, IsActive = true);
        ServiceTerritory east = new ServiceTerritory(Name = 'SmartGrid Edinburgh', OperatingHoursId = hours.Id, IsActive = true);
        insert new List<ServiceTerritory>{ west, east };

        List<Account> accounts = new List<Account>{
            new Account(Name = 'Clydeside Water Works (Demo)'), new Account(Name = 'Lothian Data Park (Demo)'), new Account(Name = 'Kelvin Hospital Trust (Demo)')
        };
        insert accounts;
        insert new List<Contact>{
            new Contact(LastName = 'Morrison (Demo)', FirstName = 'Isla', AccountId = accounts[0].Id),
            new Contact(LastName = 'Campbell (Demo)', FirstName = 'Ross', AccountId = accounts[1].Id),
            new Contact(LastName = 'Fraser (Demo)', FirstName = 'Eilidh', AccountId = accounts[2].Id)
        };
        List<Asset> assets = new List<Asset>{
            asset('Transformer T1 Govan', 'TX-GLA-001', 'Transformer', 'Critical', 'Govan Pumping Station', 55.8620, -4.3080, accounts[0].Id, west.Id, 2012),
            asset('Transformer T2 Dalmarnock', 'TX-GLA-002', 'Transformer', 'High', 'Dalmarnock Works', 55.8420, -4.2120, accounts[0].Id, west.Id, 2016),
            asset('Switchgear SG1 Kelvin', 'SW-GLA-003', 'Switchgear', 'Critical', 'Kelvin Hospital Plant Room', 55.8820, -4.3180, accounts[2].Id, west.Id, 2018),
            asset('Substation S1 South Gyle', 'SS-EDI-001', 'Substation', 'High', 'South Gyle Data Hall', 55.9360, -3.3000, accounts[1].Id, east.Id, 2015),
            asset('Transformer T3 Leith', 'TX-EDI-002', 'Transformer', 'Medium', 'Leith Backup Site', 55.9750, -3.1700, accounts[1].Id, east.Id, 2020)
        };
        insert assets;
        insert new MaintenancePlan(
            MaintenancePlanTitle = 'Yearly transformer inspection (Demo)', AccountId = accounts[0].Id, StartDate = Date.today(),
            NextSuggestedMaintenanceDate = Date.today().addMonths(1), GenerationTimeframe = 12, GenerationTimeframeType = 'Months'
        );
        loadParts();
        Integer technicians = loadTechnicians(west.Id, east.Id);
        loadReadings();
        return 'Loaded 3 customers, 5 assets, ' + technicians + ' technicians, 10 parts and 20 readings.';
    }

    private static Asset asset(String name, String key, String type, String criticality, String site, Decimal lat, Decimal lon, Id accountId, Id territoryId, Integer year) {
        return new Asset(
            Name = name, External_Asset_Id__c = key, SerialNumber = 'SN-' + key, Equipment_Type__c = type, Criticality__c = criticality, Site__c = site,
            Site_Latitude__c = lat, Site_Longitude__c = lon, AccountId = accountId, Service_Territory__c = territoryId, Status = 'Installed',
            InstallDate = Date.newInstance(year, 6, 1), Warranty_End__c = Date.newInstance(year + 10, 6, 1)
        );
    }

    private static void loadParts() {
        Schema.Location store = new Schema.Location(Name = 'SmartGrid Glasgow Stores', LocationType = 'Warehouse', IsInventoryLocation = true);
        insert store;
        // code | name | on hand | reorder point | unit cost
        List<String> rows = new List<String>{
            'SG-FAN-01|Cooling fan assembly|6|2|180', 'SG-OIL-20|Transformer oil 20 L|12|4|95', 'SG-PAD-04|Anti-vibration pad|20|8|12',
            'SG-CT-10|Current transformer|4|1|210', 'SG-GSK-02|Gasket set|3|2|38', 'SG-BSH-11|HV bushing|1|1|640',
            'SG-SPR-07|Operating mechanism spring|2|1|75', 'SG-FUS-32|HV fuse 32 A|10|4|28', 'SG-RLY-05|Protection relay|2|1|520', 'SG-SIL-01|Silica gel breather|5|2|44'
        };
        List<Product2> products = new List<Product2>();
        for (String row : rows) {
            List<String> v = row.split('\\|');
            products.add(new Product2(ProductCode = v[0], Name = v[1], IsActive = true, Family = null, Description = 'SmartGrid demo part'));
        }
        insert products;
        List<ProductItem> stock = new List<ProductItem>();
        for (Integer i = 0; i < rows.size(); i++) {
            List<String> v = rows[i].split('\\|');
            stock.add(new ProductItem(
                Product2Id = products[i].Id, LocationId = store.Id, QuantityOnHand = Decimal.valueOf(v[2]), QuantityUnitOfMeasure = 'Each',
                Reorder_Point__c = Decimal.valueOf(v[3]), Reserved_Quantity__c = 0, Unit_Cost__c = Decimal.valueOf(v[4])
            ));
        }
        insert stock;
    }

    /**
     * Field Service needs a real user behind every technician, and a Developer org has few licences.
     * So this adds SmartGrid skills and a secondary territory to existing technicians. It changes nothing they already have.
     */
    private static Integer loadTechnicians(Id west, Id east) {
        List<ServiceResource> people = [
            SELECT Id FROM ServiceResource WHERE IsActive = true AND ResourceType = 'T' AND RelatedRecordId != null ORDER BY Name LIMIT 5
        ];
        Map<String, Id> skills = new Map<String, Id>();
        for (Skill s : [SELECT Id, DeveloperName FROM Skill]) skills.put(s.DeveloperName, s.Id);
        List<Decimal> lats = new List<Decimal>{ 55.8600, 55.8300, 55.9500, 55.8900, 55.9300 };
        List<Decimal> lons = new List<Decimal>{ -4.2500, -4.2700, -3.1900, -4.3800, -3.2700 };
        // skill:level pairs. A minus sign marks an expired certification.
        List<String> levels = new List<String>{
            'Transformer_Maintenance:5,High_Voltage:4', 'Transformer_Maintenance:3,Switchgear:4', 'Transformer_Maintenance:4,Protection_Testing:4',
            'Switchgear:5,Transformer_Maintenance:-4', 'High_Voltage:5,Protection_Testing:3,Transformer_Maintenance:2'
        };
        List<ServiceResource> updates = new List<ServiceResource>();
        List<ServiceTerritoryMember> members = new List<ServiceTerritoryMember>();
        List<ServiceResourceSkill> held = new List<ServiceResourceSkill>();
        for (Integer i = 0; i < people.size(); i++) {
            updates.add(new ServiceResource(Id = people[i].Id, SmartGrid_Technician__c = true, Home_Latitude__c = lats[i], Home_Longitude__c = lons[i]));
            members.add(new ServiceTerritoryMember(
                ServiceResourceId = people[i].Id, ServiceTerritoryId = i == 2 || i == 4 ? east : west, TerritoryType = 'S', EffectiveStartDate = System.now().addDays(-1)
            ));
            for (String pair : levels[i].split(',')) {
                Id skillId = skills.get(pair.split(':')[0]);
                Integer level = Integer.valueOf(pair.split(':')[1]);
                if (skillId == null) continue;
                held.add(new ServiceResourceSkill(
                    ServiceResourceId = people[i].Id, SkillId = skillId, SkillLevel = Math.abs(level), EffectiveStartDate = System.now().addYears(-1),
                    EffectiveEndDate = level < 0 ? System.now().addDays(-10) : System.now().addYears(1)
                ));
            }
        }
        update updates;
        insert members;
        insert held;
        return people.size();
    }

    /** 20 normal readings, four for each asset. The demo then raises the temperature by hand. */
    private static void loadReadings() {
        List<Object> readings = new List<Object>();
        List<String> keys = new List<String>{ 'TX-GLA-001', 'TX-GLA-002', 'SW-GLA-003', 'SS-EDI-001', 'TX-EDI-002' };
        for (Integer a = 0; a < keys.size(); a++) {
            for (Integer i = 0; i < 4; i++) {
                readings.add(new Map<String, Object>{
                    'assetExternalId' => keys[a], 'metric' => i == 3 ? 'vibration' : 'temperature', 'value' => i == 3 ? 2.1 + a * 0.3 : 58.0 + a * 2 + i * 1.5,
                    'capturedAt' => System.now().addMinutes(-(60 - i * 15)).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''), 'source' => 'demo-seed', 'eventId' => 'seed-' + keys[a] + '-' + i
                });
            }
        }
        SG_ReadingService.ingest(readings);
    }
}
