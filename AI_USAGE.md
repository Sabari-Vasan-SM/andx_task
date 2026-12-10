# AI Usage Disclosure

- **Tools and versions:** Antigravity multi-agent coding assistant (coordinated workspace agents), Flutter `3.44.6`, Dart `3.12.2`, Docker Compose with `python:3.12.8-slim` and `grafana/k6:0.55.0`.
- **Areas assisted:** Scaffolding the Flutter application layers (`app/lib/`), `IndexedPriorityQueue` and JSON-lines adapter (`app/lib/core/dsa/`, `app/bin/dsa_adapter.dart`), Docker/k6 load harness (`compose.yaml`, `Makefile`, `load/`), unit/BLoC/worker/widget test suites (`app/test/`), and documentation formatting.
- **External code/libraries and licenses:**
  - `flutter_bloc` (`^9.1.2`), `bloc_concurrency` (`^0.3.1`), `equatable` (`^3.0.0`), `bloc_test` (`^10.0.1`) — MIT License
  - `http` (`^1.6.0`), `path` (`^1.9.1`), `path_provider` (`^2.1.6`), `flutter_lints` (`^6.0.0`) — BSD-3-Clause License
  - `flutter_secure_storage` (`^11.2.0`), `sqflite` (`^2.4.6`), `sqflite_common_ffi` (`^2.4.7`), `uuid` (`^4.7.0`), `connectivity_plus` (`^7.3.2`), `mocktail` (`^1.0.5`) — BSD/MIT Licenses
  - Supplied lab fixtures (`mock-api/server.py`, `load/` k6 starter) from the assessment package.
- **Two concrete suggestions verified/corrected/rejected:**
  1. **`make dsa` command (`dart run` vs `dart`):** Initially `Makefile` used `dart run bin/dsa_adapter.dart`, which printed `Running build hooks...` to stdout and broke the strict JSON-lines protocol. Corrected to `cd app && dart bin/dsa_adapter.dart` and verified clean stdout-only JSON-lines output.
  2. **Isolate port leak in `history_worker.dart`:** Initial `HistoryWorker` incremented `_activeOpenPortSets` on spawn but decremented it inside `exitSub.listen`. Because `handle.cleanup()` cancelled `exitSub` before `onExit` fired, `activeOpenPortSets` leaked (`1` after completion, `2` after cancel+replace). Moved the decrement into `_ActiveIsolateHandle.cleanup()` guarded by `disposed`, verified `activeOpenPortSets == 0` across 20 cancel/replace/dispose cycles.
- **How you independently validated security, correctness and measurements:**
  - Ran `flutter analyze` (0 issues) and `flutter test --machine` (45/45 passed, saved in `evidence/flutter_test_results.jsonl`).
  - Executed an intentional mutation test (generating a new idempotency key on retry in `retry_scheduler.dart`) and verified the lost-response reconciliation test failed with `Expected: <1>, Actual: <2>` (`evidence/mutation_test_failure.txt`), then restored the fix.
  - Built the Android debug APK (`flutter build apk --debug`).
  - Ran `make up`, `make seed`, `make load-all`, and `make dsa` against Dockerized `mock-api` and `grafana/k6:0.55.0`, archiving raw and summarized outputs in `evidence/load/` and `evidence/dsa_benchmark.json`.
