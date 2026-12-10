#!/usr/bin/env bash
set -euo pipefail

# QA Script: Verify `make dsa` JSON-lines CLI against scheduler.json, boundary values, and INVALID_INPUT cases.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FIXTURE_PATH="$ROOT_DIR/../candidate-mobile/fixtures/scheduler.json"

cd "$ROOT_DIR"

python3 - "$FIXTURE_PATH" <<'PY'
import json
import os
import subprocess
import sys

fixture_path = sys.argv[1]
if os.path.exists(fixture_path):
    with open(fixture_path) as f:
        fixture_cases = json.load(f)
else:
    fixture_cases = [
        {"input": {"op": "peek"}, "expected": None},
        {"input": {"op": "upsert", "entry": {"id": "a", "dueMs": 10, "priority": 1}}, "expected": None},
        {"input": {"op": "size"}, "expected": 1},
        {"input": {"op": "popDue", "nowMs": 10, "limit": 10}, "expected": [{"id": "a", "dueMs": 10, "priority": 1}]},
    ]

# 1. Fixture suite
lines = "\n".join(json.dumps(c["input"]) for c in fixture_cases) + "\n"
proc = subprocess.run(
    ["make", "-s", "dsa"],
    input=lines,
    text=True,
    capture_output=True,
    check=True,
)
out_lines = [l for l in proc.stdout.splitlines() if l.strip()]
assert len(out_lines) == len(fixture_cases), f"Expected {len(fixture_cases)} lines, got {len(out_lines)}"
for i, (case, raw) in enumerate(zip(fixture_cases, out_lines)):
    actual = json.loads(raw)
    assert actual == case["expected"], f"Fixture step {i} mismatch: expected {case['expected']}, got {actual}"

# 2. Boundary & invalid input suite
edge_cases = [
    ({"op": "upsert", "entry": {"id": "min_0", "dueMs": 0, "priority": 0}}, None),
    ({"op": "upsert", "entry": {"id": "max_0", "dueMs": 9007199254740991, "priority": 9}}, None),
    ({"op": "size"}, 2),
    ({"op": "upsert", "entry": {"id": "bad_neg", "dueMs": -1, "priority": 0}}, {"error": "INVALID_INPUT"}),
    ({"op": "upsert", "entry": {"id": "bad_hi", "dueMs": 9007199254740992, "priority": 0}}, {"error": "INVALID_INPUT"}),
    ({"op": "upsert", "entry": {"id": "bad_pri", "dueMs": 0, "priority": 10}}, {"error": "INVALID_INPUT"}),
    ({"op": "upsert", "entry": {"id": "bad id!", "dueMs": 0, "priority": 0}}, {"error": "INVALID_INPUT"}),
    ({"op": "popDue", "nowMs": 0, "limit": 1001}, {"error": "INVALID_INPUT"}),
    ({"op": "size"}, 2),
    ({"op": "popDue", "nowMs": 0, "limit": 10}, [{"id": "min_0", "dueMs": 0, "priority": 0}]),
    ({"op": "size"}, 1),
]
edge_lines = "\n".join(json.dumps(c[0]) for c in edge_cases) + "\n"
proc2 = subprocess.run(
    ["make", "-s", "dsa"],
    input=edge_lines,
    text=True,
    capture_output=True,
    check=True,
)
out_lines2 = [l for l in proc2.stdout.splitlines() if l.strip()]
assert len(out_lines2) == len(edge_cases), f"Expected {len(edge_cases)} edge lines, got {len(out_lines2)}"
for i, ((_, expected), raw) in enumerate(zip(edge_cases, out_lines2)):
    actual = json.loads(raw)
    assert actual == expected, f"Edge step {i} mismatch: expected {expected}, got {actual}"

print(f"DSA CLI QA PASSED: {len(fixture_cases)} fixture cases + {len(edge_cases)} boundary/invalid cases verified.")
PY
