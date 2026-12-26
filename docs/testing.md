# Tests

Run them:

```bash
sf apex run test --class-names SG_SensorPipelineTest SG_DispatchTest SG_AITest --code-coverage --result-format human --target-org my-org
```

Last run, 26 December 2026: 25 tests, all passed. Coverage by class is 77% to 100%.

| Area | Covered by tests |
|---|---|
| Integration | Valid, invalid, duplicate, late and impossible readings; empty, broken and oversized bodies; missing permission |
| Scoring | Both sides of each threshold, sustained readings, normal values on a critical asset |
| Events and flows | One reading makes one case, one job and one task. A second alert flags the same job. |
| Lifecycle | Every step from triage to closed, and blocked shortcuts. Non-SmartGrid work orders stay free. |
| Dispatch | Ranking, expired and low skills, no territory, override reason, UK working hours in winter and summer |
| SLA | Late jobs are marked once. On-time and non-SmartGrid jobs are left alone. |
| Parts | Reserve, reserve twice, shortage, use, release |
| Security | A technician can open only their own job. Others are refused by the code and by sharing. |
| AI | Nine labelled reports, drafts use only the notes, external success, retry, failure and fallback |

## AI evaluation

`triageEvaluation` checks six clear reports and three vague ones. The rules classify all six and mark all three vague ones for human review. The examples were written alongside the rules, so this shows that they work as designed, not how accurate they are on real reports.

## Checked by hand in the org

One full job: simulated reading, live alert, approval, booking, parts, checklist, draft summary, completion, stock and dashboard.

The REST endpoint, over real HTTP on 26 December 2026: `scripts/sensor_simulator.py` sent rising temperatures for one transformer. The first reading over the high limit raised an alert and created one job about 3 seconds after it was stored.

## Not tested

- A real language model, including photo checks.
- The daily timer itself. The Apex action it calls is tested, but Apex tests cannot start a scheduled flow.
- Load. The API takes at most 100 readings in one call.
- The Salesforce mobile app.
