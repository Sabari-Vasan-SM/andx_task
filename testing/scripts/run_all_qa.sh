#!/usr/bin/env bash
set -euo pipefail

# Master QA Runner: executes analyzer, unit/BLoC/worker/widget/DSA tests, DSA CLI, Mock API E2E, APK build, and emulator smoke.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPTS_DIR="$ROOT_DIR/testing/scripts"
REPORTS_DIR="$ROOT_DIR/testing/reports"
mkdir -p "$REPORTS_DIR"

chmod +x "$SCRIPTS_DIR"/*.sh

export QA_ROOT="$ROOT_DIR"
export QA_REPORTS="$REPORTS_DIR"

python3 - <<'PY'
import datetime
import json
import os
import subprocess
import time

root = os.environ["QA_ROOT"]
reports = os.environ["QA_REPORTS"]
scripts = os.path.join(root, "testing", "scripts")

steps = [
    ("flutter_analyze", ["flutter", "analyze"], os.path.join(root, "app")),
    ("make_test", ["make", "test"], root),
    ("dsa_cli_e2e", [os.path.join(scripts, "test_dsa_cli.sh")], root),
    ("mock_api_e2e", [os.path.join(scripts, "test_mock_api_e2e.sh")], root),
    ("mobile_build", ["make", "mobile-build"], root),
    ("emulator_smoke", [os.path.join(scripts, "test_emulator_smoke.sh")], root),
]

results = []
overall_ok = True

for name, cmd, cwd in steps:
    t0 = time.time()
    proc = subprocess.run(cmd, cwd=cwd, text=True, capture_output=True)
    dt = round(time.time() - t0, 2)
    out_tail = "\n".join((proc.stdout + proc.stderr).strip().splitlines()[-12:])
    status = "passed" if proc.returncode == 0 else "failed"
    if name == "emulator_smoke" and "SKIPPED:" in proc.stdout:
        status = "skipped"
    if status == "failed":
        overall_ok = False
    results.append({
        "step": name,
        "command": " ".join(cmd),
        "status": status,
        "exitCode": proc.returncode,
        "durationSec": dt,
        "outputTail": out_tail,
    })
    print(f"[{status.upper()}] {name} ({dt}s)")

summary = {
    "timestampUtc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "overallStatus": "passed" if overall_ok else "failed",
    "steps": results,
}

with open(os.path.join(reports, "qa_results.json"), "w") as f:
    json.dump(summary, f, indent=2)

md_lines = [
    "# QA Execution Report",
    "",
    f"- **Timestamp (UTC):** `{summary['timestampUtc']}`",
    f"- **Overall Status:** `{summary['overallStatus'].upper()}`",
    "",
    "| Step | Command | Status | Duration (s) |",
    "| --- | --- | --- | ---: |",
]
for r in results:
    md_lines.append(f"| `{r['step']}` | `{r['command']}` | `{r['status']}` | {r['durationSec']} |")

md_lines.append("")
md_lines.append("## Step Output Excerpts")
md_lines.append("")
for r in results:
    md_lines.append(f"### {r['step']} (`{r['status']}`)")
    md_lines.append("```text")
    md_lines.append(r["outputTail"])
    md_lines.append("```")
    md_lines.append("")

with open(os.path.join(reports, "qa_execution_report.md"), "w") as f:
    f.write("\n".join(md_lines))

if not overall_ok:
    raise SystemExit(1)
PY
