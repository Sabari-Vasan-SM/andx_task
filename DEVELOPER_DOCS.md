# ANDX Mobile Transfer — Developer Documentation

**Platform:** Flutter (`3.44.6`) / Dart (`3.12.2`) targeting Android (`com.andx.transfer` / `com.andx.andx_transfer`)  
**Backend Lab:** Dockerized Python Mock API (`python:3.12.8-slim`) & `grafana/k6:0.55.0` load harness

---

## 1. Overview & Project Structure

**ANDX Mobile Transfer** is a simulated test-token (`TEST`, 6 decimals, `chainId 31337`) mobile wallet client engineered to survive double-taps, network drops after server commit, account switches, and OS process termination (`am force-stop`) without duplicate debits or cross-account data leaks.

```text
andx_task/
├── app/                      # Flutter application (Android target)
│   ├── lib/
│   │   ├── core/config/      # AppConfig (HTTPS enforcement + local lab allowlist)
│   │   ├── core/dsa/         # Custom IndexedPriorityQueue & JSON-lines command processor
│   │   ├── domain/           # Account, ActivityItem, TransferIntent, BigInt TransferValidator
│   │   ├── data/network/     # AndxApiClient (single-flight 401 refresh, rotating tokens)
│   │   ├── data/storage/     # LocalDatabase (SQLite) & FlutterSecureTokenStore
│   │   ├── data/scheduler/   # RetryScheduler backed by IndexedPriorityQueue
│   │   ├── data/workers/     # HistoryWorkerManager (Isolate.spawn / Isolate.kill)
│   │   ├── data/repositories/# TransferRepository (durable intent orchestration)
│   │   └── presentation/     # AuthBloc, HistoryBloc, TransferBloc & 4 Stitch UI screens
│   ├── bin/dsa_adapter.dart  # JSON-lines CLI adapter exposed via `make dsa`
│   └── test/                 # 48 unit, DSA, BLoC, worker, and widget tests (+ integration_test/)
├── mock-api/                 # Dockerized Python lab server + CONTRACT.txt + fault controls
├── load/                     # k6 scripts (read-workload, write-contention, reconnect-burst)
├── testing/                  # QA docs (TEST_PLAN, TEST_CASES, BUG_AND_RISK_LOG) & scripts/
├── evidence/                 # DSA/k6 benchmarks, test logs, device_profile.json, demo.mp4
├── artifacts/                # Compact arm64 release APK (`app-release.apk`, 18.0 MB)
├── compose.yaml              # Docker Compose (`mock-api` + `load` k6 service)
└── Makefile                  # Unified developer & QA entrypoint
```

---

## 2. What the App Does

1. **Splash & Fixture Session Selector (`SessionScreen`):**
   - Selects between deterministic lab accounts (`alice` and `bob`, `chainId 31337`, asset `TEST`).
   - Restores an existing session from secure storage on relaunch and rebuilds pending retry work.
2. **Account, Balance & Virtualized Paginated History (`AccountHistoryScreen`):**
   - Displays available `TEST` balance, chain ID, and offline/stale status banners.
   - Renders cursor-paginated activity rows in a virtualized `ListView.builder` (`<=500` rows in memory, `<=2,000` persisted in SQLite per account).
   - **Tap-to-Expand Activity Cards:** Tapping any row smoothly expands full details (full recipient address with copy-to-clipboard, activity ID, idempotency key, integer `amountUnits`, `chainId`, `sequence`, and `version`).
3. **10,000-Row Background Worker (`HistoryWorkerManager`):**
   - Runs a deterministic 10,000-row normalization and deduplication job (`10,000` raw -> `9,000` unique, bounded to `500` UI rows) in an owned Dart `Isolate` without blocking UI frames.
4. **Prepare & Confirm Transfer (`TransferScreen`):**
   - Validates recipient (20-byte nonzero EVM hex address), amount (up to 6 decimal places via `BigInt`, safe above `2^53`), and `chainId == 31337`.
   - Shows a Review card (amount, integer units, recipient, chain ID, `0 TEST` fee, and `idempotencyKey`) before submission.
   - Displays explicit states: `loading` (animated monochrome skeletons), `pending` / `queued`, `unknown` (reconciling), `succeeded`, `rejected`, and `insufficient-funds`.

---

## 3. How We Built It

### Clean Architecture & BLoC State Management
- **Separation of Concerns:** UI screens dispatch events to `AuthBloc`, `HistoryBloc`, and `TransferBloc`. Network calls, SQLite writes, `Isolate` handles, and timers live strictly in the data/repository layer—never inside widgets or BLoC state.
- **Concurrency & Stale Guards:** `bloc_concurrency` (`droppable()`, `restartable()`, `sequential()`) prevents duplicate confirmation taps and overlapping refreshes. Every async response is checked against `(accountId, sessionGeneration)` so slow `alice` responses are discarded after logout or switching to `bob`.
- **Monochrome Stitch UI & Skeletons:** Styled in `AndxTheme` (high-contrast monochrome palette, `Poppins` with `tabular-nums`, `>=48dp` touch targets, `2.0x` text-scale safety) with animated `SkeletonBox` placeholders (`AccountBalanceSkeleton`, `HistoryListSkeleton`, `TransferSubmittingSkeleton`).

### Durable Intent State Machine & `RetryScheduler`
- **Atomic Persistence First:** Confirming a transfer writes an immutable `TransferIntent` (`draft -> queued -> submitting -> succeeded | rejected | unknown`) to SQLite `pending_intents` *before* the first HTTP request.
- **Idempotent Recovery:** Network timeouts, `5xx`, `429`, or `drop-after-commit` socket drops move the intent to `unknown`/`queued` with the **same** `idempotencyKey`. On retry or app relaunch, `RetryScheduler` reconciles via `GET /v1/transfers/by-key` or same-key replay (`200`). Terminal `409 IDEMPOTENCY_CONFLICT` and `422 INSUFFICIENT_FUNDS` never regenerate a key.
- **Bounded Backoff & Single-Flight 401 Refresh:** `RetryScheduler` caps concurrency at `2` in-flight sends and `5` attempts per foreground session, honoring `Retry-After` + bounded exponential backoff with jitter. `AndxApiClient` deduplicates concurrent `401` errors into one `POST /v1/session/refresh` call per account (rotating refresh token).

### Custom `IndexedPriorityQueue` (`app/lib/core/dsa/`)
- **Design:** A 0-indexed binary min-heap (`List<ScheduleEntry> _heap`) paired with an ID-to-index hash map (`Map<String, int> _indexById`), ordered ascending by `(dueMs, priority, id)` with zero lazy-deletion tombstones (`O(n)` memory).
- **Complexity:** `upsert` `O(log n)`, `cancel` `O(log n)`, `peek` `O(1)`, `popDue` `O(k log n)` (`O(1)` when none due), `size` `O(1)`.
- **Persistence Boundary:** Reconstructed from SQLite `pending_intents` on login/relaunch (`RetryScheduler.startForAccount`) and stopped on logout/account switch.

### Owned `Isolate` Worker (`HistoryWorkerManager`)
- Spawns one owned `Isolate` (`Isolate.spawn`) with `SendPort`/`ReceivePort`, tags jobs with `(accountId, sessionGeneration, jobId)`, cancels via `Isolate.kill`, and cleans up all ports/subscriptions once in `_ActiveIsolateHandle.cleanup()` (`0` leaked port sets across 20 cancel/replace/dispose cycles).

### Security & Android Configuration
- **Token Isolation:** `FlutterSecureTokenStore` stores `SessionTokens` in Android Keystore / iOS Keychain; `toString()` redacts tokens (`[REDACTED]`), and tokens are never written to SQLite or logs.
- **Platform Hardening:** `AndroidManifest.xml` disables cloud backups (`android:allowBackup="false"`, `android:fullBackupContent="false"`). `network_security_config.xml` and `AppConfig.validateEndpointSecurity()` enforce HTTPS everywhere except explicit local lab hosts (`127.0.0.1`, `10.0.2.2`, `localhost`).

---

## 4. Docker Mock API, Load Testing & QA Verification

| Area | Command / Tool | Measured Result |
| :--- | :--- | :--- |
| **Static Analysis & Unit/Widget Suite** | `make test` (`flutter test`) | `48/48` passed, `0` `flutter analyze` issues |
| **DSA CLI & Benchmarks** | `make dsa` / `dsa_benchmark_test.dart` | 100k inserts `49.85ms`, 15k random ops match model, 10-ID churn bounded |
| **Mutation Test** | `retry_scheduler.dart` key mutation | Failed as expected (`Expected: <1>, Actual: <2>`), restored |
| **Load & Contention (`k6:0.55.0`)** | `make load-all` | 100-VU p95 `3.47ms`, 100/s `0` dropped, 20-way same-key `deltaCount=1` |
| **Reconnect Burst (100 clients)** | `reconnect-burst.js` | Fixed peak `213 req/s` (`p99=184.75ms`) vs Backoff+jitter `40 req/s` (`p99=46.17ms`) |
| **Emulator Profile Trace** | `emulator-5554` (Android 17 arm64) | 650 frames, `0%` jank (`>16.67ms`), `p95=1.24ms`, cold `1461ms`, PSS `128.6->150.4 MB` |
| **OS Process Death (`am force-stop`)** | `drop-after-commit` + `am force-stop` | Reconciled on relaunch: `deltaCount=1`, `deltaDebited=1250000` (0 duplicate debits) |

---

## 5. Quick Start & Build Commands

Run all commands from `/Users/sabarivasan/andX-task/andx_task/`:

```bash
make up            # Start Docker mock-api (http://127.0.0.1:8080) and wait for /health
make seed          # Verify deterministic fixture accounts (alice, bob, load-user-*)
make test          # Run all 48 Flutter & DSA tests
make dsa           # Run JSON-lines IndexedPriorityQueue CLI adapter
make load-all      # Run baseline, arrival, write-contention, and reconnect-burst k6 suite
make mobile-build  # Build Android debug APK (release arm64 APK at artifacts/app-release.apk)
./testing/scripts/run_all_qa.sh   # Run full QA harness -> testing/reports/qa_execution_report.md
make down          # Stop Docker services while preserving durable SQLite lab-data volume
```
