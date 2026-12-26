#!/usr/bin/env python3
"""Send made-up sensor readings to the SmartGrid REST endpoint.

Uses your existing Salesforce CLI login, so no token or password is stored here.

    python3 scripts/sensor_simulator.py --org my-org                       # overheating demo
    python3 scripts/sensor_simulator.py --org my-org --scenario normal
    python3 scripts/sensor_simulator.py --org my-org --scenario duplicate  # shows that a retry is safe
"""
import argparse
import json
import random
import subprocess
import sys
import tempfile
import time
import uuid
from datetime import datetime, timezone

PATH = "/services/apexrest/smartgrid/v1/readings"
SCENARIOS = {
    "overheat": ("temperature", "C", [78, 84, 88, 91.5, 92.5, 94]),
    "vibration": ("vibration", "mm/s", [3, 4.8, 6.5, 7.4, 7.9]),
    "normal": ("temperature", "C", [58, 59, 60, 59.5, 58.5]),
}


def reading(asset, metric, unit, value):
    return {
        "eventId": str(uuid.uuid4()),
        "assetExternalId": asset,
        "metric": metric,
        "value": value,
        "unit": unit,
        "capturedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source": "demo-sensor-01",
    }


def send(org, body):
    with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
        json.dump(body, f)
        f.flush()
        done = subprocess.run(
            ["sf", "api", "request", "rest", PATH, "--method", "POST", "--body", f"@{f.name}",
             "--header", "Content-Type: application/json", "--target-org", org],
            capture_output=True, text=True)
    print((done.stdout or done.stderr).strip())
    return done.returncode


def main():
    p = argparse.ArgumentParser(description="Send made-up sensor readings to Salesforce.")
    p.add_argument("--org", required=True, help="Salesforce CLI alias or username")
    p.add_argument("--asset", default="TX-GLA-001")
    p.add_argument("--scenario", choices=[*SCENARIOS, "duplicate"], default="overheat")
    p.add_argument("--seconds", type=float, default=3, help="pause between readings")
    a = p.parse_args()

    if a.scenario == "duplicate":
        body = reading(a.asset, "temperature", "C", 60)
        return send(a.org, body) or send(a.org, body)
    metric, unit, values = SCENARIOS[a.scenario]
    for i, v in enumerate(values):
        if i:
            time.sleep(a.seconds)
        value = round(v + random.uniform(-0.2, 0.2), 2)
        print(f"{a.asset} {metric} {value} {unit}")
        if send(a.org, reading(a.asset, metric, unit, value)):
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
