# Operations guide

## Dispatcher

1. **Control Tower** shows open jobs, alerts and capacity. **Live** means alerts arrive on their own.
2. Open a job. In **AI suggestions**, approve the triage, or give a reason and choose the right values.
3. In **Parts**, choose **Reserve parts**. A shortage creates a replenishment suggestion. Nothing is ordered.
4. In **Technician**, choose **Assign**, then **Dispatch**.
5. After the technician finishes, check the notes and choose **Close job**.

## Technician

1. Open **Technician Workbench** and choose a job.
2. Do and tick every safety check. **Start work** stays off until then.
3. Add notes and photos. **Draft summary** turns your notes into a summary for you to check.
4. Enter your admin minutes and choose **Complete job**. Reserved parts leave stock.

The checklist does not replace the approved site procedure.

## Job statuses

New, Triage, Awaiting Approval, Scheduled, Dispatched, In Progress, Completed, Closed. A job can also be On Hold, Cannot Complete or Canceled. Validation rules block shortcuts.

## When something goes wrong

| Problem | What to do |
|---|---|
| Reading rejected | Open SmartGrid Integration Errors. The message says which field is wrong. Correct it and send it again. |
| Reading sent twice | Nothing. Duplicates are recognised by event ID. |
| Scoring failed | It retries twice, after 1 and 2 minutes, then writes a Dead Letter row. Fix the cause and send a new reading for the asset. |
| Alert but no job | The asset may already have an open job, which is now marked Needs review. If not, check Setup, Paused and Failed Flow Interviews. |
| Everyone is Not eligible | Check skills, levels, certification dates and territory membership. |
| External AI fails | The rules are used instead. Check the key and the model name. |
| SLA flag is late | The SLA flow runs once a day at 06:10 in the org's time zone. The control tower works out lateness live. |
