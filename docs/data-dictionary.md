# Data dictionary

Made from the metadata in `force-app`. Standard Field Service fields are not listed.

## AI_Recommendation__c

Suggestions waiting for, or resolved by, a person.

| Field | Type | Purpose or values |
|---|---|---|
| `Approved_By__c` | Lookup to User | Reviewed By |
| `Asset__c` | Lookup to Asset | Asset |
| `Confidence__c` | Percent | Confidence |
| `Decision_Reason__c` | Text | Decision Reason |
| `Evidence__c` | LongTextArea | Evidence |
| `Explanation__c` | LongTextArea | Explanation |
| `Model__c` | Text | Model |
| `Payload__c` | LongTextArea | Payload |
| `Recommendation_Type__c` | Picklist | Values: Fault Triage, Technician, Parts Replenishment, Diagnostic Checks, Job Summary, Customer Update, Visual Inspection |
| `Recommendation__c` | LongTextArea | Recommendation |
| `Related_Record_Id__c` | Text | Related Record ID |
| `Reviewed_At__c` | DateTime | Reviewed At |
| `Status__c` | Picklist | Values: Pending, Approved, Rejected, Superseded |
| `Work_Order__c` | Lookup to WorkOrder | Work Order |

## Asset

Standard object. Only the fields added by this project are shown.

| Field | Type | Purpose or values |
|---|---|---|
| `Criticality__c` | Picklist | Values: Low, Medium, High, Critical |
| `Equipment_Type__c` | Picklist | Values: Transformer, Switchgear, Substation, Cable Circuit |
| `External_Asset_Id__c` | Text, unique | ID the sensor sends, for example TX-GLA-001. A value here marks the asset as SmartGrid-managed. |
| `Service_Territory__c` | Lookup to ServiceTerritory | Service Territory |
| `Site_Latitude__c` | Number | Site Latitude |
| `Site_Longitude__c` | Number | Site Longitude |
| `Site__c` | Text | Site |
| `Warranty_End__c` | Date | Warranty End |

## Asset_Health__c

Current calculated risk score for each asset.

| Field | Type | Purpose or values |
|---|---|---|
| `Acknowledged_At__c` | DateTime | Acknowledged At |
| `Acknowledged_By__c` | Lookup to User | Acknowledged By |
| `Alerted_At__c` | DateTime | Alerted At |
| `Asset_Key__c` | Text, unique | Asset Key |
| `Asset__c` | Lookup to Asset | Asset |
| `Calculated_At__c` | DateTime | Calculated At |
| `Data_Status__c` | Text | Data Status |
| `Health_Status__c` | Picklist | Values: Healthy, Watch, High Risk, Critical |
| `Last_Reading_At__c` | DateTime | Last Reading At |
| `Likely_Fault__c` | Picklist | Values: Overheating, Excess Vibration, Overcurrent, Oil Leak, Insulation Failure, Switchgear Fault, General Inspection |
| `Predicted_Failure_Window__c` | Text | Illustrative estimate from the risk band. Not validated against real failures. |
| `Reason__c` | LongTextArea | Reason |
| `Risk_Score__c` | Number | Risk Score |
| `Rule_Version__c` | Text | Rule Version |

## Asset_Risk_Alert__e

Raised when an asset crosses into High Risk or Critical.

| Field | Type | Purpose or values |
|---|---|---|
| `Asset_Id__c` | Text | Asset Id |
| `Asset_Name__c` | Text | Asset Name |
| `Health_Status__c` | Text | Health Status |
| `Reason__c` | LongTextArea | Reason |
| `Risk_Score__c` | Number | Risk Score |

## Case

Standard object. Only the fields added by this project are shown.

| Field | Type | Purpose or values |
|---|---|---|
| `Fault_Details__c` | LongTextArea | What the customer or the sensor reported. Kept apart from Description, so the RepairDesk classifier in the same org does not pick the case up. |
| `Fault_Type__c` | Picklist | Values: Overheating, Excess Vibration, Overcurrent, Oil Leak, Insulation Failure, Switchgear Fault, General Inspection |
| `SmartGrid_Case__c` | Checkbox | Marks cases handled by the SmartGrid Field Service app. Its flow ignores every other case. |

## ProductItem

Standard object. Only the fields added by this project are shown.

| Field | Type | Purpose or values |
|---|---|---|
| `Reorder_Point__c` | Number | Reorder Point |
| `Reserved_Quantity__c` | Number | Reserved Quantity |
| `Unit_Cost__c` | Currency | Unit Cost |

## ProductRequired

Standard object. Only the fields added by this project are shown.

| Field | Type | Purpose or values |
|---|---|---|
| `Reserved_From__c` | Text | ID of the stock record the parts are reserved from. |
| `Reserved_Quantity__c` | Number | Reserved Quantity |

## SG_AI_Audit_Log__c

One row for each AI or rules suggestion, with the human decision.

| Field | Type | Purpose or values |
|---|---|---|
| `Confidence__c` | Percent | Confidence |
| `Decided_At__c` | DateTime | Decided At |
| `Decided_By__c` | Lookup to User | Decided By |
| `Fallback_Used__c` | Checkbox | Fallback Used |
| `Final_Action__c` | Text | Final Action |
| `Input_Reference__c` | Text | Input Reference |
| `Latency_Ms__c` | Number | Latency Ms |
| `Logged_At__c` | DateTime | Logged At |
| `Model__c` | Text | Agent or Model |
| `Output_Summary__c` | LongTextArea | Output Summary |
| `Recommendation__c` | Lookup to AI_Recommendation__c | Recommendation |
| `Request_Id__c` | Text, unique | Request ID |
| `Task_Type__c` | Picklist | Values: Fault Triage, Technician, Parts Replenishment, Diagnostic Checks, Job Summary, Customer Update, Visual Inspection |
| `User_Decision__c` | Picklist | Values: Pending, Approved, Edited, Rejected, Superseded |

## SG_Fault_Rule__mdt



| Field | Type | Purpose or values |
|---|---|---|
| `Checks__c` | LongTextArea | Checks |
| `Estimated_Hours__c` | Number | Estimated Hours |
| `Keywords__c` | LongTextArea | Keywords |
| `Min_Skill_Level__c` | Number | Min Skill Level |
| `Part_Codes__c` | Text | Part Codes |
| `Skill__c` | Text | Skill |

## SG_Integration_Error__c

Rejected payloads and failed background jobs.

| Field | Type | Purpose or values |
|---|---|---|
| `Attempts__c` | Number | Attempts |
| `Message__c` | LongTextArea | Message |
| `Payload__c` | LongTextArea | Payload |
| `Source__c` | Text | Source |
| `Status__c` | Picklist | Values: Rejected, Dead Letter, Resolved |

## SG_Risk_Threshold__mdt



| Field | Type | Purpose or values |
|---|---|---|
| `Critical__c` | Number | Critical |
| `Fault_Type__c` | Text | Fault Type |
| `High__c` | Number | High |
| `Max_Valid__c` | Number | Max Valid |
| `Metric__c` | Text | Metric |
| `Min_Valid__c` | Number | Min Valid |
| `Unit__c` | Text | Unit |
| `Warning__c` | Number | Warning |

## SG_Sensor_Reading__c

Raw sensor readings, kept separate from calculated scores.

| Field | Type | Purpose or values |
|---|---|---|
| `Asset__c` | Lookup to Asset | Asset |
| `Captured_At__c` | DateTime | Captured At |
| `Event_Id__c` | Text, unique | Unique ID that stops retries creating duplicates. |
| `Metric__c` | Picklist | Values: temperature, vibration, current |
| `Quality_Status__c` | Picklist | Late: arrived after a newer reading. Suspect: outside the physical range, so not scored. |
| `Source__c` | Text | Source |
| `Unit__c` | Text | Unit |
| `Value__c` | Number | Value |

## SG_Setting__mdt



| Field | Type | Purpose or values |
|---|---|---|
| `AI_Mode__c` | Text | Rules (default, no cost) or External (calls the SG_AI named credential). |
| `Labour_Rate__c` | Number | Labour Rate |
| `Model__c` | Text | Model |
| `Named_Credential__c` | Text | Named Credential |
| `SLA_Critical_Hours__c` | Number | SLA Critical Hours |
| `SLA_High_Hours__c` | Number | SLA High Hours |
| `SLA_Low_Hours__c` | Number | SLA Low Hours |
| `SLA_Medium_Hours__c` | Number | SLA Medium Hours |

## ServiceResource

Standard object. Only the fields added by this project are shown.

| Field | Type | Purpose or values |
|---|---|---|
| `Home_Latitude__c` | Number | Home Latitude |
| `Home_Longitude__c` | Number | Home Longitude |
| `SmartGrid_Technician__c` | Checkbox | Only these technicians are considered for SmartGrid jobs. |

## WorkOrder

Standard object. Only the fields added by this project are shown.

| Field | Type | Purpose or values |
|---|---|---|
| `Approved_At__c` | DateTime | Approved At |
| `Approved_By__c` | Lookup to User | Approved By |
| `Completed_At__c` | DateTime | Completed At |
| `Completion_Notes__c` | LongTextArea | Completion Notes |
| `Customer_Update__c` | LongTextArea | Reviewed text for the customer. The app never sends it automatically. |
| `Estimated_Cost__c` | Currency | Estimated Cost |
| `Fault_Type__c` | Picklist | Values: Overheating, Excess Vibration, Overcurrent, Oil Leak, Insulation Failure, Switchgear Fault, General Inspection |
| `Manual_Minutes__c` | Number | Admin time the technician reported for this job. Used to compare jobs with and without AI drafts. |
| `Needs_Review__c` | Checkbox | Set when a new alert arrives for an asset that already has an open job. |
| `Repeat_Visit__c` | Checkbox | The asset had another completed SmartGrid job in the 30 days before this one. |
| `Review_Note__c` | Text | Review Note |
| `Risk_Score__c` | Number | Risk Score |
| `SLA_Breached__c` | Checkbox | SLA Breached |
| `SLA_Due__c` | DateTime | SLA Due |
| `Safety_Checklist_Complete__c` | Checkbox | Safety Checklist Complete |
| `Safety_Checklist__c` | LongTextArea | Safety Checklist |
| `SmartGrid_Job__c` | Checkbox | Turns on the SmartGrid lifecycle rules. Other work orders are not affected. |
| `Triage_Confirmed__c` | Checkbox | Triage Confirmed |
