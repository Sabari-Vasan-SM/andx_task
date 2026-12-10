# Submission Checklist (Cross-Checked Against `START-HERE.txt` & `SUBMISSION.txt`)

- [x] **Required `Makefile` targets** (`up`, `seed`, `test`, `dsa`, `load`, `down`, `reset`, `mobile-build`, `mobile-test`) implemented and verified in `Makefile`.
- [x] **Docker & Compose**: fixed image versions (`python:3.12.8-slim`, `grafana/k6:0.55.0`), no `:latest`, explicit healthchecks, loopback port binding (`127.0.0.1:8080:8080`), non-root/no-privileged containers, `.env.example` with dummy values.
- [x] **No secrets / no build caches**: no real credentials; `mock-api` tokens labeled test-only; `app/build/` APK artifact (`app-debug.apk`) built cleanly.
- [x] **Custom DSA (`DATA-STRUCTURES.txt`)**: `IndexedPriorityQueue` (binary heap + ID-to-position map) in `app/lib/core/dsa/indexed_priority_queue.dart`, `bin/dsa_adapter.dart` exposed via `make dsa`, 12/12 DSA tests + 10k/100k benchmarks in `evidence/dsa_benchmark.json`.
- [x] **Mobile Core & State (`SPECIFICATION.txt`)**:
  - [x] BigInt 6-decimal & EVM address/chainId `31337` validation (`>2^53` tested).
  - [x] `FlutterSecureTokenStore` + `allowBackup="false"` + `network_security_config.xml`.
  - [x] Account-scoped SQLite `pending_intents` + bounded `history_items` (`<=2000` persisted, `<=500` in memory).
  - [x] `RetryScheduler` backed by `IndexedPriorityQueue` (max 2 concurrent, max 5 attempts/session, `Retry-After` + jitter).
  - [x] Single-flight 401 refresh per account; logout/account-switch generation guards.
  - [x] Event-driven BLoCs (`AuthBloc`, `HistoryBloc`, `TransferBloc`) + owned `Isolate` worker (`HistoryWorker`).
- [x] **Tests & Mutation Evidence**: 45/45 tests passing (`evidence/flutter_test_results.jsonl`, `evidence/mobile_test_summary.json`), intentional mutation failure captured (`evidence/mutation_test_failure.txt`).
- [x] **Load Evidence (`LOAD-TESTING.txt`)**: `baseline` (100 VUs), `arrival` (100/s), `write-contention` (`same-key`, `competing-keys`), `reconnect-burst` (`fixed` vs `backoff`) archived in `evidence/load/summary.json`.
- [x] **Documentation**: `README.md`, `REPORT.md` (`<=1,800` words), `AI_USAGE.md`, `submission.json`, `DEMO_CHECKLIST.md`, `SUBMISSION_CHECKLIST.md`.
- [x] **Live Emulator Profiling & Recording**: `profile`-mode frame/memory trace on `emulator-5554` (`evidence/device_profile.json`), OS `am force-stop` process-death recovery (`evidence/process_death_log.txt`), screen recording (`evidence/demo.mp4`), and clean APK (`artifacts/app-debug.apk`).
