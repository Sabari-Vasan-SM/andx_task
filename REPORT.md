# ANDX Mobile Engineering Assessment Report

## 1. Scope Status (Acceptance References)
- **Implemented:**
  - **02 (Product Flow):** Fixture session (`alice`/`bob`), `BigInt` 6-decimal & EVM address/`chainId=31337` validator (`TransferValidator`, `>2^53` tested), accessible 3-screen UI (`SessionScreen`, `AccountHistoryScreen`, `TransferScreen`).
  - **03 (Durable State Machine):** Atomic SQLite persistence (`pending_intents`), `draft -> queued -> submitting -> succeeded|rejected|unknown`, double-tap deduplication, `409` terminal conflict, lost-response `404`/reconcile, `Retry-After` + bounded backoff/jitter, single-flight `401` refresh, logout/account-switch isolation (`RetryScheduler`, `TransferRepository`, `AndxApiClient`).
  - **03A (State Management):** Event-driven BLoCs (`AuthBloc`, `HistoryBloc`, `TransferBloc`) with `bloc_concurrency`, `Equatable`, and session-generation guards.
  - **03B (Worker Lifecycle):** Owned `Isolate` worker (`HistoryWorker`: `Isolate.spawn`/`kill`, port cleanup, generation/account/job tagging, barrier race hook, 10k-row dedup, retry-once).
  - **04 (History & Local Data):** Cursor pagination, version-monotonic merge, `<=500` in-memory / `<=2000` SQLite rows per account, live `profile`-mode emulator trace (`evidence/device_profile.json`).
  - **05 (DSA):** Custom `IndexedPriorityQueue` + `bin/dsa_adapter.dart` (`make dsa`) + 10k/100k benchmarks.
  - **06 (Security & Tests):** `FlutterSecureTokenStore`, `allowBackup="false"`, `network_security_config.xml`, 45/45 automated tests, intentional mutation test, OS `am force-stop` recovery (`evidence/process_death_log.txt`).
  - **07 (Concurrency & Load):** Dockerized `mock-api` + `grafana/k6:0.55.0` baselines, contention, reconnect burst, and 10k VU config.
- **Partial:** **07** 10,000-VU / 2,000 req/s k6 profiles are configured and runnable (`load/read-workload.js`) but not executed on a single-host lab fixture.
- **Omitted:** None for core mobile deliverables (`artifacts/app-debug.apk` and `evidence/demo.mp4` included).

---

## 2. Architecture, State Management & Worker Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Draft
    Draft --> Queued: Confirm (atomic SQLite write)
    Queued --> Submitting: RetryScheduler popDue
    Submitting --> Succeeded: HTTP 200/201
    Submitting --> Rejected: HTTP 400/409/422
    Submitting --> Unknown: Timeout/5xx/429/SocketDrop
    Unknown --> Queued: Same-key backoff reschedule
    Unknown --> Succeeded: Reconcile GET by-key 200
```

**BLoC vs Redux Mapping (128 words):**
Redux's `action -> store -> reducer -> effect -> selector` maps to BLoC's `event -> Bloc -> on<Event> handler -> repository/service -> BlocBuilder(buildWhen)`. Redux reducers are synchronous pure functions and side effects live in middleware/thunks; BLoC handlers are asynchronous (`async*`/emitter) and coordinate repositories directly, using `bloc_concurrency` (`droppable()`, `restartable()`, `sequential()`) instead of middleware cancellation. In Redux, one global store holds normalized slices; in BLoC, `AuthBloc`, `HistoryBloc`, and `TransferBloc` isolate session, server-derived history, and durable intent UI state, guarding stale responses with `sessionGeneration`. I chose BLoC because `bloc_concurrency` declaratively prevents double-tap/overlapping-refresh races, `Equatable` + `buildWhen` enforce selective rebuilds, and `close()` cleanly disposes subscriptions.

**Boundaries, Hydration & Worker Lifecycle:**
Tokens (`SessionTokens`) live exclusively in `FlutterSecureTokenStore` (Android Keystore / iOS Keychain) and are never stored in BLoC state, SQLite, or logs. `LocalDatabase` persists `pending_intents` (never evicted), `history_items` (`<=2000`/account), and `account_snapshots`. On login/relaunch, `RetryScheduler.startForAccount()` rebuilds `IndexedPriorityQueue` from `pending_intents` (`queued`/`unknown`/`submitting`) without creating duplicate keys or replaying resolved transfers.
`HistoryWorker` spawns one owned `Isolate` (`Isolate.spawn`) for 10k-row fixture normalization/dedup, tags jobs with `(accountId, sessionGeneration, jobId)`, cancels via `Isolate.kill` + `_ActiveIsolateHandle.cleanup()` (closing ports/subscriptions once), and discards late results. Unlike cooperative worker cancellation, OS process death runs no cleanup; durability relies on atomic SQLite writes before network submission and same-key reconciliation on relaunch.

---

## 3. Data Structure & Complexity (`IndexedPriorityQueue`)

`IndexedPriorityQueue` (`app/lib/core/dsa/indexed_priority_queue.dart`) combines a 0-indexed binary min-heap (`List<ScheduleEntry> _heap`) with an ID-to-index map (`Map<String, int> _indexById`).
- **Invariants:** (1) Heap order: parent `<=` children by `(dueMs, priority, id)`; (2) Bijection: `_indexById[e.id] == i` iff `_heap[i].id == e.id`; (3) No lazy-deletion tombstones (`O(n)` memory in live entries).
- **Bounds:** `upsert` `O(log n)`, `cancel` `O(log n)`, `peek` `O(1)`, `popDue(nowMs, limit)` `O(k log n)` (`O(1)` if none due), `size` `O(1)`.
- **Measured Benchmarks** (`evidence/dsa_benchmark.json`, macOS arm64, 10 cores, Dart `3.12.2`, seed `20261210`):
  - 10k live: insert `10.611 ms`, peek `21 us`, popDueAll `7.841 ms`, maxRSS `148.8 MB`.
  - 100k live: insert `49.845 ms`, peek `4 us`, popDueAll `114.244 ms`, maxRSS `175.8 MB`.
  - 100k reschedules + 100k cancels: `106.071 ms` / `55.246 ms`, maxRSS `179.7 MB`.
  - 10-ID churn (100k upserts): `44.822 ms`, `finalQueueSize = 10`, RSS delta `540 KB` (bounded memory).

---

## 4. Fundamental Answers

**Q1 (Main Thread vs Isolate & Races — 92 words):**
UI rendering, BLoC state transitions, and lightweight `BigInt` validation run on the main isolate. Heavy 10,000-row JSON normalization/deduplication runs in an explicit background `Isolate` (`HistoryWorker.run10kNormalization`), while SQLite/HTTP I/O runs asynchronously off the frame loop. Frame blocking is avoided by keeping per-account memory history bounded to `<=500` items and offloading 10k-row sorting/dedup to the worker. Cancellation/response races are controlled via `bloc_concurrency` (`droppable`/`restartable`), `Isolate.kill`, deterministic port cleanup, and `(accountId, sessionGeneration, jobId)` guards that discard obsolete completions.

**Q2 (Persisted Boundaries & Exactly-Once — 96 words):**
`pending_intents` are written atomically to SQLite (`LocalDatabase.upsertIntent`) before the first HTTP `POST /v1/transfers`. Before server commit, process death leaves a `queued` intent retried with the same `idempotencyKey`. After server commit but before client acknowledgement (`drop-after-commit`), process death leaves `queued`/`submitting`; on relaunch `RetryScheduler` reconciles via `GET /v1/transfers/by-key` or same-key replay (`200`), preventing duplicate debits. Transport-level exactly-once delivery is impossible across an unreliable network/crash boundary because a client cannot distinguish a lost request from a lost response; idempotency keys provide application-level at-most-once execution.

**Q3 (Heap/Index Invariants & History Complexity — 94 words):**
`IndexedPriorityQueue` maintains min-heap order `(dueMs, priority, id)` and exact `_indexById[_heap[i].id] == i` on every swap/pop, verified by `debugAssertInvariants()`. History merging (`LocalDatabase.upsertHistoryItems`) deduplicates via `PRIMARY KEY (account_id, id)` and rejects version regressions (`WHERE excluded.version >= history_items.version`), indexed by `(account_id, sequence DESC, id ASC)` for `O(log N)` paginated reads without full re-sorts. `history_items` is bounded to `2,000` persisted rows and `500` in-memory rows per account; `pending_intents` and `FlutterSecureTokenStore` tokens are durable and never evicted by history retention.

**Q4 (Auth, Biometrics, Authorization & Noncustodial Custody — 95 words):**
Authentication tokens (`SessionTokens`) prove session identity to the API; biometric UI gating only unlocks local UI access on-device and does not authorize server value movement; transfer authorization requires valid session credentials plus explicit user confirmation of `(recipient, amountUnits, chainId)` bound to an `idempotencyKey`. In a real noncustodial wallet, private keys remain in hardware-backed keystore/Secure Enclave and transaction signing happens strictly on-device after user confirmation. Seed phrases, private keys, PINs, and bearer/refresh tokens must never enter application logs, unencrypted SQLite tables, cloud backups, or backend servers.

**Q5 (Units, Chain ID, Settlement & Platform Behavior — 97 words):**
`TEST` uses 6 decimals (`1 TEST = 10^6` integer `amountUnits`, parsed via `BigInt` to avoid IEEE-754 `2^53` precision loss). `chainId` (`31337`) prevents cross-network replay. A blockchain transaction hash only identifies a submitted/mined candidate before finality, whereas this lab API executes an immediate local SQLite ledger debit (`mock-api/server.py`) with no on-chain settlement. Android relies on Keystore-backed `FlutterSecureStorage`, `allowBackup="false"`, `network_security_config.xml` (HTTPS-only except `127.0.0.1`/`10.0.2.2`/`localhost`), and OS `am force-stop` process termination without cleanup callbacks; iOS relies on Keychain and background task suspension.

---

## 5. Threat Model (Ranked Risks)

1. **Stale/Cross-Account Response Injection (High):** Delayed HTTP/worker responses after logout or account switch could leak or debit the wrong account. *Control:* `sessionGeneration` + `accountId` checks in `AuthBloc`, `HistoryBloc`, `TransferBloc`, `RetryScheduler`, and `HistoryWorker`; account-scoped SQLite queries. *Limitation:* Relies on disciplined generation checks at every async boundary.
2. **Token Leakage via Logs/Backups (Medium):** Plaintext tokens in logs or Android Auto Backup expose active sessions. *Control:* `SessionTokens.toString()` redacts tokens; `FlutterSecureTokenStore` uses Keystore/Keychain; `AndroidManifest.xml` sets `allowBackup="false"` and `fullBackupContent="false"`. *Limitation:* Rooted devices or debug memory dumps can still inspect in-memory strings.
3. **Cleartext MITM / Malicious Input (Medium):** Non-HTTPS traffic or malformed decimals (`>2^53`, exponents, zero address) could corrupt transfers. *Control:* `AppConfig.validateEndpointSecurity()` + `network_security_config.xml` enforce HTTPS outside local lab hosts; `TransferValidator` uses strict `BigInt` regex/bounds. *Limitation:* Certificate pinning is not enabled for production endpoints.

---

## 6. Test Matrix & Mutation Evidence

| Scenario | Command | Observed Result | Evidence |
| :--- | :--- | :--- | :--- |
| Full Flutter & DSA suite (45 tests) | `make test` | 45/45 passed, 0 failed | `evidence/flutter_test_results.jsonl` |
| Static analysis | `cd app && flutter analyze` | 0 issues | `qa-verifier` run |
| DSA 15k-op model + fixtures | `cd app && flutter test test/dsa/` | 12/12 passed | `evidence/dsa_benchmark.json` |
| Mutation test (new key on retry) | `flutter test test/unit/api_client_and_scheduler_test.dart` | Failed as expected (`Expected: <1>, Actual: <2>`), restored | `evidence/mutation_test_failure.txt` |
| Android debug APK build | `make mobile-build` | Built cleanly (`177 MB`) | `artifacts/app-debug.apk` |
| OS process-death (`am force-stop`) | `adb shell am force-stop com.andx.andx_transfer` | `drop-after-commit` reconciled, `deltaCount=1`, `deltaDebited=1250000` | `evidence/process_death_log.txt` |

---

## 7. Performance & Scaling Note

| Workload / Target | Status | Measured / Configured Result | Source |
| :--- | :--- | :--- | :--- |
| Closed 100-VU steady (`baseline`) | **MEASURED** | 1,204 reqs, p50 `1.64ms`, p95 `3.47ms`, p99 `5.06ms`, 0% err | `evidence/load/summary.json` |
| Open 100 req/s (`arrival`) | **MEASURED** | 6,001 reqs (`100.01/s`), p95 `2.12ms`, p99 `4.15ms`, 0 dropped | `evidence/load/summary.json` |
| Write contention (20 same-key) | **MEASURED** | 1x `201`, 19x `200`, `deltaCount=1`, `deltaDebited=1000000` | `evidence/load/summary.json` |
| Write contention (20 competing) | **MEASURED** | 10x `201`, 10x `422`, `afterBalance=0` | `evidence/load/summary.json` |
| Reconnect burst (100 clients) | **MEASURED** | Fixed peak `213 req/s` (p99 `184.75ms`) vs Backoff+jitter `40 req/s` (p99 `46.17ms`) | `evidence/load/summary.json` |
| Closed 10,000-VU ramp / 2,000/s | **NOT RUN** | Runnable k6 profiles (`full`, `arrival-capacity`) configured | `load/read-workload.js` |
| Emulator `profile` trace (`emulator-5554`, Android 17 arm64) | **MEASURED** | Cold `1461ms`, warm `60ms`, resume `96ms`; 650 frames, `0%` jank (>16.67ms), `p95=1.24ms`, `p99=2.94ms`; PSS `128.6->150.4 MB` | `evidence/device_profile.json` |

**Scaling Note (182 words):**
Under the closed model (`10,000` VUs with `4–6s` think time and ~`2ms` response time), aggregate read demand is `N / (R + T) ≈ 10,000 / 5.0 ≈ 2,000 req/s` (80% history, 20% account). The single-process Python/SQLite `mock-api` cannot sustain 10,000 concurrent sockets or multi-writer throughput; production requires stateless horizontally scaled API pods behind TLS, bounded worker/DB connection pools, short-TTL read caches (`balance`/`history` invalidated on transfer commit), composite DB indexes `(account_id, sequence DESC, id ASC)`, bounded request queues with `429 Retry-After` admission control, and structured latency/error/queue-depth metrics. Mobile clients must avoid retry amplification via bounded exponential backoff + jitter (`RetryScheduler`), while recognizing that 10,000 users drive backend capacity whereas single-device frame rate, battery, and memory depend on bounded local lists (`<=500` in-memory) and off-thread `Isolate` work. To scale load generation across multiple k6 runners without skewed percentiles or duplicate identities, partition `load-user-00000..09999` into disjoint ranges per generator and aggregate raw latency histograms rather than averaging per-runner percentiles.

---

## 8. Remaining Limitation & Next Fix
**Limitation:** Load tests ran against a single-host Python/SQLite `mock-api` (up to 100 VUs / 100 req/s) and device traces ran on an arm64 Android 17 emulator rather than physical low-end hardware; certificate pinning is not configured. **Next fix:** Add TLS certificate pinning for production endpoints and run physical-device thermal/battery profiling alongside multi-runner k6 tests against a horizontally scaled API.
