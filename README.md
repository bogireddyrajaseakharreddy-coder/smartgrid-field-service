<p align="center">
  <img src="docs/images/banner.png" alt="SmartGrid Field Service. From sensor alert to finished repair, on Salesforce, with a person making every key decision." width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Salesforce-API%2065.0-0b6b62" alt="Salesforce API 65.0">
  <img src="https://img.shields.io/badge/Apex-classes%20and%20triggers-0b6b62" alt="Apex">
  <img src="https://img.shields.io/badge/UI-Lightning%20Web%20Components-0b6b62" alt="Lightning Web Components">
  <img src="https://img.shields.io/badge/Apex%20tests-25%20passing-0b6b62" alt="25 Apex tests passing">
  <img src="https://img.shields.io/badge/status-prototype-b84300" alt="Status: prototype">
</p>

A transformer starts to overheat. Within seconds, Salesforce scores the risk, raises an alert, opens a job and ranks the technicians who can fix it. A dispatcher approves, a technician does the repair, and the app drafts the summary for review.

SmartGrid Field Service is a working prototype for a made-up utilities company. It uses real Salesforce Field Service objects and made-up data.

## Watch the demo

<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/bogireddyrajaseakharreddy-coder/smartgrid-field-service@871a85c/docs/video/smartgrid-demo.mp4"><img src="docs/images/demo.gif" alt="Preview of the demo: a simulated sensor reading becomes a live alert, a ranked technician list and a finished job" width="85%"></a>
</p>

<p align="center"><b><a href="https://cdn.jsdelivr.net/gh/bogireddyrajaseakharreddy-coder/smartgrid-field-service@871a85c/docs/video/smartgrid-demo.mp4">Play the full video</a></b> (3 minutes, with sound and captions)<br>
<sub>Built from screens of the working app. The narration is an AI version of my own voice.</sub></p>

## What it does

| Step | How it works |
|---|---|
| **Listens to sensors** | A secured REST endpoint checks each reading and safely ignores repeats. |
| **Explains risk** | A score from 0 to 100, with the reason for every point. |
| **Alerts live** | A platform event updates the control tower without a refresh. |
| **Ranks technicians** | Skill, territory, availability, workload and travel, each one explained. |
| **Holds the parts** | Reserves stock for the job and flags shortages. It never places an order. |
| **Puts safety first** | Work cannot start until five fixed safety checks are done. |
| **Drafts the paperwork** | Summaries and customer updates use only recorded facts. Nothing is sent automatically. |
| **Keeps a record** | Every suggestion is logged with the person's decision. |

## Architecture

![Architecture in four stages: receive, score and alert, plan and approve, repair and close](docs/images/architecture.png)

Design decisions, scoring rules and security are in the [architecture notes](docs/architecture.md).

## Screens

| Control tower | Technician ranking |
|---|---|
| ![Control tower with a live high-risk alert and the new job](docs/images/control-tower.jpg) | ![Three ranked technicians with scores and reasons](docs/images/work-order-workspace.jpg) |
| **Safety checklist** | **Draft summary** |
| ![Technician workbench with five safety checks ticked](docs/images/technician-workbench.jpg) | ![Draft job summary waiting for approval](docs/images/draft-summary.jpg) |
| **Sensor trends and asset health** | **Management dashboard** |
| ![Sensor readings against warning, high and critical limits](docs/images/asset-trends.jpg) | ![Dashboard that shows only measured values](docs/images/management-dashboard.jpg) |

## Built with

| Layer | Technology |
|---|---|
| Data | Salesforce Field Service, Service Cloud, custom objects, custom metadata |
| Logic | Apex services, Queueable jobs, triggers, validation rules |
| Automation | Record-triggered and scheduled Flows, Platform Events |
| Integration | Apex REST, OAuth, Named Credentials |
| Interface | Lightning Web Components, Lightning Design System, live updates through the Emp API |
| AI | A provider interface: rules by default, an optional language model, and a fallback if it fails |

## Get started

You need the Salesforce CLI and a Developer Edition org with Field Service turned on.

> [!IMPORTANT]
> The deployment replaces the org's list of work order statuses. If you have added your own, read the [setup guide](docs/setup.md) first.

```bash
git clone https://github.com/bogireddyrajaseakharreddy-coder/smartgrid-field-service.git
cd smartgrid-field-service

sf org login web --alias my-org
sf project deploy start --source-dir force-app --target-org my-org
sf org assign permset --name SG_Dispatcher --target-org my-org
sf org assign permset --name SG_Sensor_Integration --target-org my-org
```

Open the **SmartGrid Field Service** app, choose **Control Tower**, then **Load demo data**. To send readings to the REST endpoint:

```bash
python3 scripts/sensor_simulator.py --org my-org
```

## What is real, and what is simulated

| Area | Status |
|---|---|
| Work orders, appointments, technicians, skills, stock | Real Field Service objects |
| Technician ranking and booking | Custom Apex, not the Field Service scheduling engine |
| Dispatcher and technician screens | Custom components, not the Dispatcher Console or the mobile app |
| Sensors | Simulated |
| Suggestions | Transparent rules by default, with no model and no cost |
| Language model | Optional. Tested with mock responses only. |
| Agentforce | Three actions are ready. No agent is built, because this org has no licence. |
| Failure window and travel time | Rule estimates, not validated |

The rules never decide on isolation, switching or emergency response. Those stay with qualified people.

## Documentation

| Guide | What is in it |
|---|---|
| [Setup](docs/setup.md) | Deployment, permissions, optional AI model |
| [Architecture](docs/architecture.md) | Design decisions, scoring, security |
| [Data dictionary](docs/data-dictionary.md) | Every object and field |
| [Operations](docs/operations.md) | Dispatcher and technician steps, troubleshooting |
| [Testing](docs/testing.md) | What is tested, and what is not |
| [Demo script](docs/demo.md) | A five-minute walkthrough |

## Author

**Rajaseakhar Reddy Bogireddy**, Salesforce Developer, Glasgow. [GitHub profile](https://github.com/bogireddyrajaseakharreddy-coder)
