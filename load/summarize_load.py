#!/usr/bin/env python3
"""Summarize k6 JSON-lines and summary-export files into evidence/load/SUMMARY.md and summary.json."""
import json
import os
import platform
import re
from collections import defaultdict
from datetime import datetime, timezone

TS_RE = re.compile(r"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:\d{2})$")


def parse_ts(s):
    m = TS_RE.match(s)
    if not m:
        return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()
    base, frac, tz = m.groups()
    if frac:
        frac = (frac + "000000")[:6]
        norm = f"{base}.{frac}{tz.replace('Z', '+00:00')}"
    else:
        norm = f"{base}{tz.replace('Z', '+00:00')}"
    return datetime.fromisoformat(norm).timestamp()

EVIDENCE_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.abspath(os.path.join(EVIDENCE_DIR, "..", "evidence", "load"))


def load_json(path):
    if not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def analyze_ndjson(path, bucket_sec=1.0):
    """Extract per-phase/per-endpoint latencies and per-second RPS from k6 --out json."""
    if not os.path.exists(path):
        return None
    durations = defaultdict(list)  # (phase, endpoint) -> [ms]
    reqs_by_bucket = defaultdict(int)
    failed_by_phase = defaultdict(lambda: [0, 0])  # phase -> [failed, total]
    start_ts = None

    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            obj = json.loads(line)
            if obj.get("type") != "Point":
                continue
            metric = obj.get("metric")
            data = obj.get("data", {})
            tags = data.get("tags", {})
            val = data.get("value")
            ts_str = data.get("time")
            if ts_str and start_ts is None:
                start_ts = parse_ts(ts_str)
            if metric == "http_req_duration":
                phase = tags.get("phase", "all")
                ep = tags.get("endpoint", "all")
                durations[(phase, ep)].append(val)
                durations[(phase, "ALL")].append(val)
            elif metric == "http_reqs" and ts_str:
                ts = parse_ts(ts_str)
                b = int((ts - start_ts) // bucket_sec)
                reqs_by_bucket[b] += int(val)
            elif metric == "http_req_failed":
                phase = tags.get("phase", "all")
                failed_by_phase[phase][1] += 1
                if val == 1:
                    failed_by_phase[phase][0] += 1

    def pct(arr, p):
        if not arr:
            return None
        s = sorted(arr)
        idx = min(len(s) - 1, max(0, int((p / 100.0) * len(s) - 0.0001)))
        return round(s[idx], 2)

    breakdown = {}
    for (phase, ep), vals in sorted(durations.items()):
        breakdown[f"{phase}:{ep}"] = {
            "count": len(vals),
            "p50_ms": pct(vals, 50),
            "p95_ms": pct(vals, 95),
            "p99_ms": pct(vals, 99),
            "max_ms": round(max(vals), 2) if vals else None,
        }

    return {
        "breakdown": breakdown,
        "failed_by_phase": {
            k: {"failed": v[0], "total": v[1], "rate": round(v[0] / v[1], 6) if v[1] else 0.0}
            for k, v in sorted(failed_by_phase.items())
        },
        "rps_timeline": dict(sorted(reqs_by_bucket.items())),
    }


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    scenarios = [
        ("baseline", "baseline_summary.json", "baseline.json"),
        ("arrival", "arrival_summary.json", "arrival.json"),
        ("write_same_key", "write_same_key_summary.json", "write_same_key.json"),
        ("write_competing_keys", "write_competing_keys_summary.json", "write_competing_keys.json"),
        ("reconnect_fixed", "reconnect_fixed_summary.json", "reconnect_fixed.json"),
        ("reconnect_backoff", "reconnect_backoff_summary.json", "reconnect_backoff.json"),
    ]

    report = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "host": {
            "system": platform.system(),
            "machine": platform.machine(),
            "release": platform.release(),
        },
        "scenarios": {},
    }

    for name, sum_file, raw_file in scenarios:
        summary = load_json(os.path.join(OUT_DIR, sum_file))
        ndjson = analyze_ndjson(os.path.join(OUT_DIR, raw_file))
        if summary is None and ndjson is None:
            continue
        metrics = (summary or {}).get("metrics", {})
        report["scenarios"][name] = {
            "http_reqs": metrics.get("http_reqs", {}).get("values", {}),
            "http_req_duration": metrics.get("http_req_duration", {}).get("values", {}),
            "http_req_failed": metrics.get("http_req_failed", {}).get("values", {}),
            "dropped_iterations": metrics.get("dropped_iterations", {}).get("values", {}),
            "semantic_correctness": metrics.get("semantic_correctness", {}).get("values", {}),
            "contention_correctness": metrics.get("contention_correctness", {}).get("values", {}),
            "reconnect_success": metrics.get("reconnect_success", {}).get("values", {}),
            "detailed": ndjson,
        }

    with open(os.path.join(OUT_DIR, "summary.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)
    print(f"Wrote {os.path.join(OUT_DIR, 'summary.json')}")


if __name__ == "__main__":
    main()
