# Architecture

![Architecture in four stages](images/architecture.png)

## Classes and records

```mermaid
%%{init: {"theme":"neutral"}}%%
flowchart TB
  S[Sensor simulator] -->|OAuth, JSON| API[SG_ReadingApi]
  B[Simulate button] --> RS
  API --> RS[SG_ReadingService: validate, remove duplicates]
  RS --> R[(SG_Sensor_Reading__c)]
  RS -->|rejected| ERR[(SG_Integration_Error__c)]
  R -->|trigger| J[SG_HealthScoringJob, queued]
  J --> H[(Asset_Health__c)]
  H -->|flow| T[Triage task]
  J -->|crosses into High Risk| E{{Asset_Risk_Alert__e}}
  E --> AH[SG_RiskAlertHandler]
  E --> UI[Control tower, live]
  AH -->|no open job| C[Case] -->|flow| W[Work order in triage]
  AH -->|open job| F[Flag the job for review]
  W --> D[Dispatcher confirms triage]
  D --> M[SG_TechnicianMatcher] --> A[Dispatcher approves] --> SA[Service appointment]
  SA --> TW[Technician workbench] --> DONE[Completed, stock used]
```

## Decisions

- **Standard objects first.** Field Service is licensed in this org, so work orders, appointments, technicians, skills and stock use the standard objects, as section 4 of the blueprint asks.
- **`SG_` prefix.** GridMind already uses `Sensor_Reading__c` and `AI_Audit_Log__c` in this org, so this project has `SG_Sensor_Reading__c` and `SG_AI_Audit_Log__c`.
- **Scoped rules.** Lifecycle rules, flows and the trigger act only when `SmartGrid_Job__c` or `SmartGrid_Case__c` is ticked. Other work orders and cases are not affected.
- **Fault Details, not Description.** The RepairDesk flow classifies any case that has a description. SmartGrid cases use their own field so they are not picked up.
- **Technicians.** Field Service needs a user behind each technician. The demo adds skills and a second territory to technicians who already exist, and changes nothing else about them.

## Risk score

Thresholds are in the SmartGrid Risk Threshold custom metadata.

| Metric | Warning | High | Critical |
|---|---|---|---|
| Temperature (C) | 75 | 90 | 105 |
| Vibration (mm/s) | 4.5 | 7.1 | 11 |
| Current (% rated) | 90 | 110 | 130 |

The latest value gives 0 to 39 below warning, 40 to 69 in the warning band, 70 to 89 in the high band and 90 to 100 in the critical band. Then: +5 if the last three readings are all high, +5 for each extra elevated metric, +3 or +5 for high or critical assets. The thresholds are examples, not engineering limits.

## Technician score

Skill 35, territory 20, availability 20, workload 15, travel 10. Someone without the skill, with an expired certification, or in no territory cannot be assigned. Choosing someone other than the top person needs a reason.

## Security

- The REST endpoint needs OAuth and its own permission set.
- Apex runs in system mode so that technicians need few object permissions. Every screen method first checks a custom permission, and technicians also need an assignment on that job.
- Work orders are private in this org, so record sharing hides them too.
- API keys belong in the external credential.
- The external model gets the asset name, score, job details, report and notes. No contact details are added, but free text can hold personal data, so keep it out of the notes.
