# Bug & Risk Log

## 1. Defects Found & Resolved

| ID | Component | Symptom / Root Cause | Resolution | Verification |
| :--- | :--- | :--- | :--- | :--- |
| **BUG-001** | `app/lib/data/workers/history_worker.dart` | `_activeOpenPortSets` incremented on `Isolate.spawn` but decremented only inside `exitSub.listen`. Because `handle.cleanup()` cancelled `exitSub` before `onExit` fired, `activeOpenPortSets` leaked (`1` after completion, `2` after cancel+replace). | Moved `_activeOpenPortSets--` into `_ActiveIsolateHandle.cleanup()` guarded by once-only `disposed = true`. | `history_worker_test.dart` (20 start/cancel/replace/dispose cycles end with `activeOpenPortSets == 0`). |
| **BUG-002** | `Makefile` (`dsa` target) | `dart run bin/dsa_adapter.dart` emitted `Running build hooks...` to stdout, violating `DATA-STRUCTURES.txt` clean JSON-lines stdout requirement. | Changed `dsa` target to `cd app && dart bin/dsa_adapter.dart`. | `test_dsa_cli.sh` (`15` fixture + `11` boundary cases pass with clean stdout). |
| **BUG-003** | GitHub push size limit (`.gitignore`) | `artifacts/app-debug.apk` (`177 MB`) exceeded GitHub's 100 MB file limit on branch `feat/device-evidence-and-recording`. | Added `*.apk`, `*.mp4`, `artifacts/` to `.gitignore` and untracked from git history while keeping local files on disk. | `git show --stat HEAD` shows 0 `.apk`/`.mp4` blobs; local `artifacts/app-debug.apk` and `evidence/demo.mp4` intact. |

## 2. Residual Risks & Mitigations

| Risk | Severity | Impact | Mitigation / Next Action |
| :--- | :--- | :--- | :--- |
| **No TLS Certificate Pinning** | Medium | Compromised system CA could intercept production HTTPS traffic. | `network_security_config.xml` enforces HTTPS + system CAs outside local lab hosts; add certificate pinning before production release. |
| **Emulator vs Physical Device Profiling** | Low | `emulator-5554` (`arm64`, 650 frames, 0% jank) does not measure physical low-end thermal throttling or battery drain. | Run `flutter run --profile` on a physical Android device before release. |
| **Single-Host SQLite Mock Ceiling** | Low | `mock-api` is a single-process Python/SQLite fixture; 10,000-VU / 2,000 req/s k6 profiles are configured but not executed locally. | Clearly labeled `NOT RUN` in `REPORT.md`; production requires horizontally scaled stateless APIs + connection pooling. |
| **Host-Dependent `emulator_smoke` Step** | Low | `test_emulator_smoke.sh` skips when `emulator-5554` is not attached (observed in headless `run_all_qa.sh`). | Live emulator evidence (`device_profile.json`, `process_death_log.txt`, `demo.mp4`, 5 screenshots) was captured while `emulator-5554` was attached. |
