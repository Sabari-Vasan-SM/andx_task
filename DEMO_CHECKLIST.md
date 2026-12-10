# Demo Recording Checklist (3–5 Minutes)

Target runtime: **3:30–4:30** against Dockerized `mock-api` (`make up && make seed`) and the Android debug APK (`app/build/app/outputs/flutter-apk/app-debug.apk`) on an Android emulator (`API_BASE_URL=http://10.0.2.2:8080`).

## Pre-Flight (Before Recording)
1. Run `make reset && make seed` so `alice` and `bob` start with clean balances (`1000000000000` units = `1,000,000 TEST`).
2. Confirm `curl -s http://127.0.0.1:8080/__lab__/stats?userId=alice` shows `transferCount: 0`.
3. Launch `andx_transfer` on the Android emulator.

## Segment 1: Successful Flow (~1:00)
1. On **SessionScreen**, tap **Sign in as alice**.
2. On **AccountHistoryScreen**, point out balance (`1,000,000 TEST`), virtualized history list, and tap **Normalize 10k Fixture** to show the owned `Isolate` worker completing without UI jank.
3. Tap **New Transfer**, enter recipient `0x1111111111111111111111111111111111111111`, amount `1.25` (chain `31337`), review confirmation details, and **double-tap Confirm** rapidly.
4. Show that only **one** intent is created (`Succeeded`) and `GET /__lab__/stats?userId=alice` confirms `transferCount: 1`, `totalDebitedUnits: "1250000"`.

## Segment 2: Failure & Recovery Flow (~1:30)
1. Enable `drop-after-commit` on `alice`:
   ```bash
   curl -X POST http://127.0.0.1:8080/__lab__/fault -H 'Content-Type: application/json' -d '{"userId":"alice","mode":"drop-after-commit"}'
   ```
2. Submit a new transfer for `2.5` TEST in the app; observe the ambiguous/reconciling state (socket dropped after server commit).
3. **Force-stop** the app via Android Recents / `adb shell am force-stop com.andx.transfer` before reconciliation finishes.
4. **Relaunch** the app; show `RetryScheduler` rebuilding from SQLite `pending_intents` and reconciling the **same** `idempotencyKey` to `succeeded` without a second debit (`transferCount: 2`, `totalDebitedUnits: "3750000"`).
5. Reset fault mode to `none`.

## Segment 3: Automated Test & DSA Evidence (~1:00)
1. Run `make test` (`45/45` Flutter unit, BLoC, worker, widget, and integration tests passing).
2. Show `evidence/mutation_test_failure.txt` (demonstrating duplicate debit `Expected: <1>, Actual: <2>` when retry mutates the key).
3. Pipe `candidate-mobile/fixtures/scheduler.json` (or sample JSON-lines) into `make dsa` to show clean stdout JSON-lines responses.
