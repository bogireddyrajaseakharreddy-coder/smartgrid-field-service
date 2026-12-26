# SmartGrid Field Service

An AI-assisted field service **prototype** on Salesforce for a made-up company, SmartGrid Services UK, which looks after transformers, switchgear and substations.

A sensor reports a rising temperature. Salesforce scores the risk, raises an alert, opens a case and a work order, ranks technicians and checks parts. A dispatcher approves. The technician works through a safety checklist, and the app drafts the job summary for review.

## What is real and what is simulated

| Area | Status |
|---|---|
| Work orders, appointments, technicians, skills, territories, stock | Real Salesforce Field Service objects. The org has the licences. |
| Technician ranking and booking | Custom Apex. It does not use the Field Service scheduling engine or optimiser. |
| Dispatcher and technician screens | Custom Lightning Web Components. Not the Dispatcher Console or the mobile app. |
| Sensors | Simulated, by a button in the app or `scripts/sensor_simulator.py`. |
| AI (default) | Transparent rules in Apex. No model, no cost. |
| AI (optional) | A language model through a named credential. Tested with mock responses only. It needs your own API key. |
| Agentforce | Three actions are ready to add to an agent. This org has no Agentforce licence, so no agent was built. |
| Failure window, travel time | Rule estimates. Not validated against real failures or roads. |

All data is made up. AI never approves work, orders stock, sends messages, or gives isolation or switching instructions.

## Screens

Control tower, after a simulated 92 C reading:

![Control tower with one open job and a live high-risk alert](docs/images/control-tower.jpg)

Technician ranking, with reasons:

![Work order workspace with ranked technicians](docs/images/work-order-workspace.jpg)

More: [technician workbench](docs/images/technician-workbench.jpg), [sensor trends](docs/images/asset-trends.jpg), [management dashboard](docs/images/management-dashboard.jpg)

## Where things are

- `force-app`: all Salesforce metadata
- `scripts/sensor_simulator.py`: sends readings to the REST endpoint
- `one-off`: a one-time flow that loads the demo data. The **Load demo data** button does the same, so you do not need it.
- `docs`: [setup](docs/setup.md), [architecture](docs/architecture.md), [data dictionary](docs/data-dictionary.md), [operations guide](docs/operations.md), [tests](docs/testing.md), [demo script](docs/demo.md)
