# ANDX Mobile Test Plan

## 1. Risk-Based Test Strategy
Testing prioritizes invariants where a single failure caps or disqualifies the system:
1. **Zero Duplicate Debits / Idempotency:** Double-taps, network drops after commit (`drop-after-commit`), and OS process death (`am force-stop`) must never generate a new `idempotencyKey` or debit twice.
2. **Account Isolation & Stale-Response Safety:** Switching between `alice` and `bob` or logging out mid-flight must never leak balances, history rows, or intents across accounts.
3. **Precision & Input Boundaries:** Monetary values use `BigInt` (`6` decimals, `>2^53` safe); malformed/zero addresses and non-`31337` chain IDs are rejected before persistence.
4. **Algorithmic & Concurrency Bounds:** `IndexedPriorityQueue` (`O(log n)`), `HistoryWorkerManager` (`Isolate.spawn`/`kill`, `0` leaked ports), and `FlutterSecureTokenStore` (no plaintext tokens in logs/SQLite/backups).

## 2. Test Pyramid
- **Unit & DSA Layer (26 tests):** `transfer_validator_test.dart` (8), `local_database_and_tokens_test.dart` (5), `api_client_and_scheduler_test.dart` (8), `indexed_priority_queue_test.dart` (8), `dsa_adapter_test.dart` (3), `dsa_benchmark_test.dart` (1).
- **BLoC & Worker Layer (9 tests):** `blocs_test.dart` (5), `history_worker_test.dart` (4).
- **Widget & Integration Layer (6+1 tests):** `widget_test.dart` (6), `integration_test/app_flow_test.dart` (1).
- **E2E & Load Scripts:** `testing/scripts/*.sh` + `load/*.js` (`grafana/k6:0.55.0`).
- **Live Device/Emulator Verification:** `emulator-5554` (`profile` FPS/memory trace, `am force-stop`, screenshots).

## 3. Environments
| Environment | Purpose | Configuration |
| :--- | :--- | :--- |
| **Host Flutter/Dart** | Unit, DSA, BLoC, worker, widget tests, APK build | Flutter `3.44.6`, Dart `3.12.2`, `sqflite_common_ffi` |
| **Docker Lab (`mock-api` + `k6`)** | API E2E, fault injection, load/contention/reconnect | `python:3.12.8-slim` (`127.0.0.1:8080`), `grafana/k6:0.55.0` |
| **Android Emulator (`emulator-5554`)** | Profile trace, `am force-stop`, UI/recording | `sdk_gphone16k_arm64`, Android 17 / API 37, `10.0.2.2:8080` |

## 4. Entry & Exit Criteria
- **Entry:** `flutter analyze` passes with 0 issues; `make up && make seed` reports `/health` ready.
- **Exit:** `48/48` `make test` cases pass; `test_dsa_cli.sh` and `test_mock_api_e2e.sh` pass; `make mobile-build` produces `app-debug.apk`; mutation test fails as expected when key-reuse invariant is broken; live emulator evidence (`device_profile.json`, `process_death_log.txt`) verified.

## 5. Requirement Traceability Matrix
| Spec Section | Requirement | Automated / Script Coverage | Evidence |
| :--- | :--- | :--- | :--- |
| **SPEC 02** | Fixture login, `BigInt` 6-dec (`>2^53`), EVM/chain `31337`, 3-screen + splash UI, 2.0x text scale | `transfer_validator_test.dart`, `widget_test.dart` | `qa_execution_report.md` |
| **SPEC 03** | Durable `pending_intents`, double-tap, `409`, `drop-after-commit`, `am force-stop`, `Retry-After`+jitter, single-flight `401`, logout/switch isolation | `api_client_and_scheduler_test.dart`, `test_mock_api_e2e.sh`, `test_emulator_smoke.sh` | `mutation_test_failure.txt`, `process_death_log.txt` |
| **SPEC 03A** | Event-driven BLoC, `bloc_concurrency`, `Equatable`, generation guards | `blocs_test.dart` | `flutter_test_results.jsonl` |
| **SPEC 03B** | Owned `Isolate` 10k worker, barrier race, 20 cancel/replace cycles, `0` leaked ports | `history_worker_test.dart` | `flutter_test_results.jsonl` |
| **SPEC 04** | Cursor pagination, version-monotonic merge, `<=500`/`<=2000` bounds, `profile` trace | `local_database_and_tokens_test.dart`, `blocs_test.dart` | `device_profile.json` |
| **DSA** | `IndexedPriorityQueue`, `bin/dsa_adapter.dart`, 15k random ops, 10k/100k/churn benchmarks | `indexed_priority_queue_test.dart`, `dsa_adapter_test.dart`, `dsa_benchmark_test.dart`, `test_dsa_cli.sh` | `dsa_benchmark.json` |
| **SPEC 06** | `FlutterSecureTokenStore`, redaction, `allowBackup=false`, HTTPS allowlist | `local_database_and_tokens_test.dart`, `transfer_validator_test.dart`, `test_emulator_smoke.sh` | `qa_execution_report.md` |
| **SPEC 07** | 100-VU baseline, 100/s arrival, 20-way write contention, 100-client reconnect burst | `load/*.js` (`make load-all`) | `evidence/load/summary.json` |
