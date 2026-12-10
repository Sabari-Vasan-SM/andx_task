# ANDX Mobile Test Cases (`TC-001`–`TC-056`)

Last QA Run: `2026-12-10T14:20:18Z` (`testing/reports/qa_execution_report.md` — `48/48` Flutter/DSA tests passed, `flutter analyze` 0 issues, `dsa_cli_e2e` passed, `mock_api_e2e` passed, `mobile_build` passed; `emulator_smoke` skipped when `emulator-5554` detached, previously verified live in `evidence/device_profile.json` & `evidence/process_death_log.txt`).

## A. Input Validation & `BigInt` (`>2^53`)
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-001** | Valid integer & 6-decimal amount | Validator ready | Parse `"1"`, `"0.000001"`, `"12.345678"` | Converts to exact `BigInt` integer units (`1000000`, `1`, `12345678`) | `transfer_validator_test.dart` | **PASS** |
| **TC-002** | Precision above `2^53` | Validator ready | Parse `"9007199254740993.123456"` | Exact `BigInt` string `"9007199254740993123456"` without float loss | `transfer_validator_test.dart` | **PASS** |
| **TC-003** | Reject zero, negative, exponent, >6 decimals | Validator ready | Validate `"0"`, `"-1"`, `"1e6"`, `"1.1234567"`, `"abc"` | Returns validation error; submit blocked | `transfer_validator_test.dart` | **PASS** |
| **TC-004** | Reject >78 integer digits | Validator ready | Validate 79-digit integer string | Rejected cleanly | `transfer_validator_test.dart` | **PASS** |
| **TC-005** | Valid 20-byte EVM address normalization | Validator ready | Validate mixed-case `0xAbCd...` (40 hex chars) | Accepted and normalized to lowercase | `transfer_validator_test.dart` | **PASS** |
| **TC-006** | Reject zero & malformed EVM addresses | Validator ready | Validate `0x000...000`, short hex, missing `0x`, non-hex | Rejected cleanly | `transfer_validator_test.dart` | **PASS** |
| **TC-007** | Chain ID `31337` enforcement | Validator ready | Validate `31337` vs `1`, `137`, `"abc"` | Only `31337` accepted | `transfer_validator_test.dart` | **PASS** |
| **TC-008** | HTTPS enforcement & local HTTP allowlist | `AppConfig` | Call `validateEndpointSecurity()` on `https://...`, `http://10.0.2.2:8080`, `http://evil.com` | Allows HTTPS & local lab hosts; throws `StateError` on non-local HTTP | `transfer_validator_test.dart` | **PASS** |

## B. Durable Intent State Machine & Idempotency
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-009** | Rapid double-tap confirmation | Signed in as `alice` | Confirm transfer twice rapidly on same draft | Persists 1 `pending_intent`, sends 1 `idempotencyKey`, 1 debit | `api_client_and_scheduler_test.dart` | **PASS** |
| **TC-010** | Same-key replay returns `200` | `mock-api` up | POST `/v1/transfers` twice with same `Idempotency-Key` & payload | First `201`, second `200`, `transferCount` +1 | `test_mock_api_e2e.sh` | **PASS** |
| **TC-011** | `409 IDEMPOTENCY_CONFLICT` terminal | `mock-api` up | Reuse key with different `amountUnits`/`recipient` | Returns `409`; intent transitions to `rejected` without new key | `api_client_and_scheduler_test.dart`, `test_mock_api_e2e.sh` | **PASS** |
| **TC-012** | `422 INSUFFICIENT_FUNDS` terminal | `mock-api` up | Submit amount > balance | Returns `422`; intent marked `rejected`, no retry | `test_mock_api_e2e.sh` | **PASS** |
| **TC-013** | Lost response after commit + relaunch | `drop-after-commit` enabled | Confirm transfer, drop socket, relaunch scheduler | Reconciles via `by-key` / replay to `succeeded`, 1 debit | `api_client_and_scheduler_test.dart`, `test_mock_api_e2e.sh` | **PASS** |
| **TC-014** | Real OS `am force-stop` recovery | `emulator-5554` + `drop-after-commit` | Confirm `1.25 TEST`, run `am force-stop`, relaunch app | `delta_transferCount=1`, `delta_debited_units=1250000` | `evidence/process_death_log.txt` | **PASS** |
| **TC-015** | Intentional mutation test (new key on retry) | Mutation applied | Generate new key on retry in `retry_scheduler.dart`, run test | Test fails (`Expected: <1>, Actual: <2>`), then restored | `evidence/mutation_test_failure.txt` | **PASS** |

## C. Offline, Network Recovery, Backoff & 401 Refresh
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-016** | Offline -> online transition | Device/client offline | Confirm transfer offline, then restore connectivity | Queued locally as `pending`, reconciles once online | `api_client_and_scheduler_test.dart` | **PASS** |
| **TC-017** | `Retry-After` + bounded backoff + jitter | Fake clock & RNG | Inject `429 Retry-After: 1` then transient `503` | Next retry respects `Retry-After` and bounded jitter | `api_client_and_scheduler_test.dart` | **PASS** |
| **TC-018** | Single-flight `401` token refresh | Expired access token | Fire concurrent authenticated requests | Exactly 1 `POST /v1/session/refresh`; all requests retry & succeed | `api_client_and_scheduler_test.dart`, `test_mock_api_e2e.sh` | **PASS** |
| **TC-019** | Rotating refresh token invalidation | `mock-api` up | Refresh once, then reuse old refresh token | Old refresh token returns `401 REFRESH_INVALID` | `test_mock_api_e2e.sh` | **PASS** |
| **TC-020** | Refresh failure signs out safely | Invalid refresh token | Trigger `401` refresh failure during session | Clears tokens, invokes `onSessionExpired`, no fake transfer failure | `api_client_and_scheduler_test.dart` | **PASS** |
| **TC-021** | Account switch with in-flight send | `alice` slow request in flight | Switch to `bob` before `alice` response returns | `alice` response/job isolated; `bob` never sees `alice` data | `api_client_and_scheduler_test.dart` | **PASS** |

## D. BLoC State, Concurrency & Account Isolation
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-022** | `AuthBloc` login -> authenticated | `AuthBloc` initialized | Dispatch `AuthLoginRequested('alice')` | Emits `AuthLoading` -> `AuthAuthenticated('alice')` | `blocs_test.dart` | **PASS** |
| **TC-023** | Logout during slow login | Slow login in flight | Dispatch `AuthLogoutRequested` before login resolves | Generation guard discards stale `AuthAuthenticated` | `blocs_test.dart` | **PASS** |
| **TC-024** | `HistoryBloc.mergeItems` dedup & bound | `HistoryBloc` | Merge overlapping/lower-version items (>500) | Keeps higher version, sorted `(seq DESC, id ASC)`, `<=500` in memory | `blocs_test.dart` | **PASS** |
| **TC-025** | Out-of-order refresh / account switch | `alice` refresh in flight | Switch to `bob` and complete `alice` refresh late | Stale `alice` page discarded | `blocs_test.dart` | **PASS** |
| **TC-026** | `TransferBloc` double confirmation | `TransferBloc` valid draft | Dispatch `TransferConfirmed` twice | Emits 1 intent; prior state remains immutable | `blocs_test.dart` | **PASS** |

## E. Isolate Worker Spawn/Kill & Barriers
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-027** | 10k-row fixture normalization in `Isolate` | `HistoryWorkerManager` | Run `run10kNormalization('alice')` | Normalizes 10,000 rows -> 9,000 unique, returns bounded `<=500` | `history_worker_test.dart` | **PASS** |
| **TC-028** | Deterministic barrier cancel & replace | Barrier hook armed | Start job 1, pause at barrier, start job 2 | Job 1 killed, late messages discarded, job 2 completes | `history_worker_test.dart` | **PASS** |
| **TC-029** | Worker crash retry-once & failure | Crash hooks enabled | Test `simulateFirstCrash` then `simulateAlwaysCrash` | First crash retries once & succeeds; persistent throws `WorkerFailedException` | `history_worker_test.dart` | **PASS** |
| **TC-030** | 20 start/cancel/replace/dispose cycles | `HistoryWorkerManager` | Loop 20 spawn/cancel/replace/dispose cycles | `activeOpenPortSets == 0`, bounded memory | `history_worker_test.dart` | **PASS** |

## F. `IndexedPriorityQueue` DSA & CLI Adapter
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-031** | Empty queue operations | Empty `IndexedPriorityQueue` | Call `peek()`, `popDue(100, 10)`, `cancel('x')`, `size` | `null`, `[]`, `false`, `0` | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-032** | Ordering `(dueMs, priority, id)` | Queue with ties | Insert ties on `dueMs` & `priority` | Pops ascending `(dueMs, priority, ASCII id)` | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-033** | `upsert` siftUp & siftDown | Populated queue | Move entry earlier, then later | Heap & `_indexById` invariants hold | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-034** | Repeated `upsert` of same ID | Populated queue | Upsert same `id` multiple times | `size` stays `1`, entry updated | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-035** | Cancel root, middle, last & reinsert | Populated queue | Cancel root, middle, last, then reinsert | Returns `true`, invariants hold | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-036** | Inclusive `dueMs` & `limit=0` | Populated queue | `popDue(due, 0)` and `popDue(due, 10)` | `limit=0` returns `[]`; `dueMs <= nowMs` popped | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-037** | Invalid input leaves state unchanged | Populated queue | Pass bad `id`, negative `dueMs`, `priority=10`, `limit=1001` | Throws `InvalidDsaInputException` / `{error:"INVALID_INPUT"}` | `indexed_priority_queue_test.dart`, `test_dsa_cli.sh` | **PASS** |
| **TC-038** | 15,000 seeded random ops vs model | Reference model | Run 15,000 random `upsert`/`cancel`/`popDue`/`peek` | Exact match + invariants after every mutation | `indexed_priority_queue_test.dart` | **PASS** |
| **TC-039** | 10k, 100k, 100k-resched/cancel, 10-ID churn | Benchmark harness | Run `dsa_benchmark_test.dart` | Completes in ms; 10-ID churn `finalQueueSize=10` | `dsa_benchmark_test.dart`, `evidence/dsa_benchmark.json` | **PASS** |
| **TC-040** | `fixtures/scheduler.json` + CLI subprocess | `make dsa` | Pipe `scheduler.json` + 11 boundary ops to `bin/dsa_adapter.dart` | Clean JSON-lines stdout, 0 stderr/log noise | `dsa_adapter_test.dart`, `test_dsa_cli.sh` | **PASS** |

## G. History Persistence, Pagination & Versioning
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-041** | Version-monotonic SQLite merge | `LocalDatabase` | Upsert `v2` then `v1` for same `(account_id, id)` | Retains `v2`, never regresses | `local_database_and_tokens_test.dart` | **PASS** |
| **TC-042** | Bounded history (`<=2000`) & intent safety | `LocalDatabase` | Insert >2000 history rows + `pending_intents` | History pruned to 2000; `pending_intents` untouched | `local_database_and_tokens_test.dart` | **PASS** |
| **TC-043** | Account isolation in SQLite | `LocalDatabase` | Write `alice` & `bob` intents/history/snapshots | Queries return only requested account's rows | `local_database_and_tokens_test.dart` | **PASS** |
| **TC-044** | API pagination & `/__lab__/version` | `mock-api` up | Fetch `/v1/history?limit=50`, increment version via `/__lab__/version` | Cursor paginates cleanly; version increments | `test_mock_api_e2e.sh` | **PASS** |

## H. Security & Token Redaction
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-045** | `SessionTokens.toString()` redaction | `SessionTokens` | Call `toString()` | Contains `[REDACTED]`, no access/refresh token | `local_database_and_tokens_test.dart` | **PASS** |
| **TC-046** | `FlutterSecureTokenStore` CRUD | Mock `FlutterSecureStorage` | Save, read, clear tokens | Delegates to secure storage; no SQLite storage | `local_database_and_tokens_test.dart` | **PASS** |
| **TC-047** | `adb logcat` token leak check | `emulator-5554` | Scan `logcat` for `Bearer ` / `refreshToken` | 0 plaintext token matches | `test_emulator_smoke.sh` (skipped headless) | **PASS (prev)** |

## I. Stitch UI, Skeletons, Accessibility & Profiling
| ID | Title | Preconditions | Steps | Expected Result | Mapping | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **TC-048** | App-level success transfer flow | Widget harness | Sign in `alice`, submit `1.5 TEST`, confirm | Navigates cleanly, shows `succeeded` | `widget_test.dart` | **PASS** |
| **TC-049** | App-level lost-response recovery flow | Widget harness | Trigger socket drop, observe `Unknown`, reconcile | Transitions `Unknown` -> `Succeeded`, 1 debit | `widget_test.dart` | **PASS** |
| **TC-050** | Large-text (`2.0x`) accessibility | `textScaler: 2.0` | Render Session, Account, Transfer screens | Zero `RenderFlex` overflow errors | `widget_test.dart` | **PASS** |
| **TC-051** | Splash screen & skeleton placeholders | Widget harness | Render `SplashScreen`, `AccountBalanceSkeleton`, `HistoryListSkeleton` | Renders monochrome Stitch layout & skeletons | `widget_test.dart` | **PASS** |
| **TC-052** | `TransferSubmittingSkeleton` render | Widget harness | Pump `TransferSubmittingSkeleton` | Renders monochrome submitting skeleton | `widget_test.dart` | **PASS** |
| **TC-053** | Expandable Recent Activity card | `AccountHistoryScreen` | Tap activity card, verify full recipient/ID/units/chainId, tap again | Expands smoothly; collapses on second tap | `widget_test.dart` | **PASS** |
| **TC-054** | Integration boot smoke test | `integration_test` | Boot `AndxApp` on `SessionScreen` | `alice` and `bob` cards visible | `integration_test/app_flow_test.dart` | **PASS** |
| **TC-055** | Emulator `profile`-mode FPS & memory | `emulator-5554` | Scroll 25 swipes + 20 refresh cycles in `profile` mode | 650 frames, `0%` jank (>16.67ms), `p95=1.24ms`, PSS `128.6->150.4 MB` | `evidence/device_profile.json` | **PASS** |
| **TC-056** | Load, contention & reconnect-burst suite | `make load-all` | Run `baseline`, `arrival`, `write-contention`, `reconnect-burst` | 100-VU p95 `3.47ms`, 100/s 0 dropped, 20-way same-key `deltaCount=1` | `evidence/load/summary.json` | **PASS** |
