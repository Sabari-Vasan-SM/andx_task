# ANDX Mobile Transfer Assessment (`andx_task`)

A Flutter (Android target) mobile transfer client with a durable intent state machine, custom `IndexedPriorityQueue` retry scheduler, owned `Isolate` 10,000-row normalization worker, and Dockerized lab API + k6 load/contention/reconnect tooling.

> **Lab Notice:** The supplied Python `mock-api` and fixture identities (`alice`, `bob`, `load-user-00000`..`load-user-09999`) are test-only lab fixtures, not production authentication or on-chain settlement.

## Prerequisites & Exact Versions

- **Docker & Docker Compose** (tested on macOS `arm64`, Darwin 27.2.0)
  - `mock-api`: `python:3.12.8-slim` (loopback `127.0.0.1:8080:8080`, `no-new-privileges:true`, `cap_drop: [ALL]`)
  - `load`: `grafana/k6:0.55.0` (Compose `tools` profile)
- **Flutter SDK**: `3.44.6` (stable), **Dart SDK**: `3.12.2`
- **Android SDK / Gradle**: required for `make mobile-build` (`app/build/app/outputs/flutter-apk/app-debug.apk`).
  - *Note:* `adb` / Android emulator is not installed on this host, so device-level release/profile FPS traces are not run locally.

## Ports & Environment

Copy `.env.example` to `.env` if overriding defaults (dummy/local-only values):
- `MOCK_API_PORT=8080` (bound to `127.0.0.1:8080` on host)
- `HOST_TARGET=http://127.0.0.1:8080`
- `TARGET=http://mock-api:8080` (inside Docker network)
- Android emulator accesses host via `http://10.0.2.2:8080` (`AppConfig.fromEnvironment()`, overridable via `--dart-define=API_BASE_URL=...`).

## Commands (from repository root `/Users/sabarivasan/andX-task/andx_task`)

| Command | Purpose |
| :--- | :--- |
| `make up` | Build/start `mock-api` and wait for `/health` readiness (idempotent, non-destructive). |
| `make seed` | Verify `mock-api` health and deterministic fixture identities (`alice`, `bob`, `load-user-*`). |
| `make test` | Run all automated Flutter & DSA tests (`cd app && flutter test`). |
| `make dsa` | Run JSON-lines `IndexedPriorityQueue` CLI adapter (`cd app && dart bin/dsa_adapter.dart`). |
| `make load` | Run bounded k6 read workload (`PROFILE=baseline\|arrival\|full\|arrival-capacity`, default `baseline`). |
| `make load-all` | Reset DB, seed, and run `baseline`, `arrival`, `write-contention` (`same-key`, `competing-keys`), and `reconnect-burst` (`fixed`, `backoff`). |
| `make mobile-build` | Build Android debug APK (`cd app && flutter build apk --debug`). |
| `make mobile-test` | Run `cd app && flutter test`. |
| `make down` | Stop Docker services while preserving `lab-data` volume. |
| `make reset` | Destroy `lab-data` volume (`docker compose down -v`) and recreate clean `mock-api`. |

## Repository Layout

- `app/` — Flutter application (`com.andx.transfer`), custom DSA (`lib/core/dsa/`), `bin/dsa_adapter.dart`, unit/BLoC/worker/widget/integration tests (`test/`, `integration_test/`).
- `mock-api/` — Dockerized Python lab server (`server.py`, `CONTRACT.txt`, `Dockerfile`).
- `load/` — k6 scripts (`read-workload.js`, `write-contention.js`, `reconnect-burst.js`, `summarize_load.py`).
- `evidence/` — Measured outputs (`dsa_benchmark.json`, `flutter_test_results.jsonl`, `mobile_test_summary.json`, `mutation_test_failure.txt`, `load/`).
- `REPORT.md`, `AI_USAGE.md`, `submission.json`, `DEMO_CHECKLIST.md`, `SUBMISSION_CHECKLIST.md`.

## Incomplete / Environment-Limited Items

- **Device/Emulator Profiling & Live Screen Recording:** `adb` and an Android emulator are absent on this build host, so release/profile frame-time (p95/jank) traces on a live device and the recorded video artifact are not captured here. See `DEMO_CHECKLIST.md` for the 3–5 minute recording script.
