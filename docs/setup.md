# Setup

## Before you start

- A Developer Edition org with Field Service turned on, and at least one active technician with a user. Check Setup, Company Information.
- Salesforce CLI, signed in: `sf org login web --alias my-org`

## Deploy

1. Open `force-app/main/default/standardValueSets/WorkOrderStatus.standardValueSet-meta.xml`. If your org has other work order statuses, add them here first. Deploying this file replaces the org's list.
2. Deploy and run the tests:

```bash
sf project deploy start --source-dir force-app --target-org my-org \
  --test-level RunSpecifiedTests --tests SG_SensorPipelineTest SG_DispatchTest SG_AITest
```

3. Assign access:

```bash
sf org assign permset --name SG_Dispatcher --target-org my-org
sf org assign permset --name SG_Sensor_Integration --target-org my-org
```

4. Open the **SmartGrid Field Service** app, then **Control Tower**, and choose **Load demo data**. It does nothing if the data is already there.

## Permission sets

| Permission set | For | Also assign |
|---|---|---|
| SmartGrid Dispatcher | Control tower, approvals, AI review | Field Service Dispatcher |
| SmartGrid Technician | Technician workbench, own jobs only | Field Service Resource |
| SmartGrid Sensor Integration | The user that posts readings | Nothing |

## Turn on an external AI model (optional)

The default is `Rules`, which is free. To use a model:

1. Setup, Named Credentials, External Credentials, **SmartGrid AI**. Under the Default principal, add a parameter named `ApiKey` and enter your key. Never put the key in code or in this repository.
2. Setup, Custom Metadata Types, SmartGrid Setting, Default. Set AI Mode to `External`. Check that Model is one your key can use.

If the model fails, the app uses the rules and records the failure in SmartGrid Integration Errors.

## Send readings from a script

```bash
python3 scripts/sensor_simulator.py --org my-org
```

## Agentforce

In an org with Agentforce, add these actions to an agent: **Get SmartGrid Asset Health**, **Recommend SmartGrid Technician**, **Draft SmartGrid Work Summary**. The first two only read. The third saves a draft for review.
