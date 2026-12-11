# ANDX Mobile Transfer — Scenario Execution & Recording Guide

Step-by-step runbook for executing and recording all required product, fault-recovery, isolation, and test scenarios on `emulator-5554` with Dockerized `mock-api`.

---

## 0. Pre-Flight Setup (Clean Slate)

Run in your terminal from the repository root:

```bash
cd /Users/sabarivasan/andX-task/andx_task
export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"

# 1. Reset Docker mock-api DB and seed deterministic accounts
make reset && make seed

# 2. Verify alice starts with 0 transfers (1,000,000 TEST = 1000000000000 units)
curl -s "http://127.0.0.1:8080/__lab__/stats?userId=alice"

# 3. Clear app storage on emulator-5554, ensure release APK is installed, and launch
adb -s emulator-5554 shell pm clear com.andx.andx_transfer
adb -s emulator-5554 install -r artifacts/app-release.apk
adb -s emulator-5554 shell am start -n com.andx.andx_transfer/.MainActivity
```

**Expected Output:**
- `stats`: `{"userId":"alice","balanceUnits":"1000000000000","transferCount":0,"totalDebitedUnits":"0","transfers":[]}`
- `pm clear` & `install -r`: `Success`
- Emulator shows the monochrome **ANDX Lab** Splash screen.
- *(Optional)* Start recording your desktop/emulator (`Cmd + Shift + 5` on macOS, or `adb -s emulator-5554 shell screenrecord /sdcard/demo.mp4` for up to 180s).

---

## 1. Scenario 1: Splash, `alice` Login, 10k Isolate Worker & Expandable Activity

1. **UI Action:** On the Splash screen, tap **Open Lab Session**.
2. **UI Action:** On **Select Fixture Account**, tap **Sign in as alice**.
   - *Expected:* **Account: alice** loads with `Available Balance: 1000000 TEST` and virtualized **Recent Activity** rows.
3. **UI Action:** Tap **Normalize 10k Fixture**.
   - *Expected:* Worker runs in background `Isolate` without UI freeze and displays `Normalized 10000 rows -> 9000 unique (displaying 500).`
4. **UI Action:** Tap any **Recent Activity** card to expand it, then tap **Copy** next to the full recipient address; tap the card again to collapse.
   - *Expected:* Card expands smoothly revealing full Recipient, Activity ID, raw `amountUnits`, `chainId 31337`, and `seq/version`; `SnackBar` shows `Recipient address copied`.

---

## 2. Scenario 2: Successful Transfer & Rapid Double-Tap Protection

1. **UI Action:** Tap the floating **Transfer** button (`new_transfer_fab`).
2. **UI Action:** Enter:
   - **Recipient EVM Address:** `0x1111111111111111111111111111111111111111`
   - **Amount (TEST):** `1.25`
   - **Chain ID:** `31337` (pre-filled)
3. **UI Action:** Review the **Review Before Confirmation** card (`1.25 TEST (1250000 units)`, `Fee: 0 TEST`, `Idempotency Key`), then **rapidly double-tap Confirm & Send**.
   - *Expected:* Button disables immediately upon first confirmation (`activeIntent != null`), preventing a second intent. Status settles to **Succeeded** (`1` debit).
4. **Terminal Check:**
   ```bash
   curl -s "http://127.0.0.1:8080/__lab__/stats?userId=alice"
   ```
   - *Expected:* `transferCount: 1`, `totalDebitedUnits: "1250000"`, `balanceUnits: "999998750000"`.

---

## 3. Scenario 3: Offline Queue & Reconnect Recovery (`1.00 TEST`)

1. **UI Action:** On the Transfer screen, tap **New Transfer** (`new_draft_button`), enter Recipient `0x1111111111111111111111111111111111111111`, Amount `1.00`.
2. **Simulate Offline** (choose **Option A** or **Option B**):
   - **Option A (Emulator Airplane Mode):**
     ```bash
     adb -s emulator-5554 shell cmd connectivity airplane-mode enable
     ```
   - **Option B (Pause Docker `mock-api`):**
     ```bash
     docker compose pause mock-api
     ```
3. **UI Action:** Tap **Confirm & Send**.
   - *Expected:* Intent persists atomically to SQLite and shows **Queued / Pending** (never false success).
4. **Restore Connectivity:**
   - **Option A:** `adb -s emulator-5554 shell cmd connectivity airplane-mode disable`
   - **Option B:** `docker compose unpause mock-api`
5. **UI & Terminal Check:** Wait a few seconds (or tap **Retry Now** / return to Account screen and tap **Refresh**):
   ```bash
   curl -s "http://127.0.0.1:8080/__lab__/stats?userId=alice"
   ```
   - *Expected:* Intent transitions to **Succeeded** with the **same** `idempotencyKey`; `transferCount: 2`, `totalDebitedUnits: "2250000"`, `balanceUnits: "999997750000"`.

---

## 4. Scenario 4: `drop-after-commit` + OS Process Death (`am force-stop`)

1. **Terminal (Inject Fault):**
   ```bash
   curl -s -X POST http://127.0.0.1:8080/__lab__/fault \
     -H 'Content-Type: application/json' \
     -d '{"userId":"alice","mode":"drop-after-commit"}'
   ```
2. **UI Action:** Tap **New Transfer**, enter Recipient `0x1111111111111111111111111111111111111111`, Amount `2.5`, and tap **Confirm & Send**.
   - *Expected:* Server commits `2.5 TEST` and drops the socket; app enters **Unknown / Reconciling**.
3. **Terminal (Kill App Process Immediately):**
   ```bash
   adb -s emulator-5554 shell am force-stop com.andx.andx_transfer
   adb -s emulator-5554 shell pidof com.andx.andx_transfer || echo "PROCESS_KILLED"
   ```
4. **Terminal (Reset Fault & Relaunch):**
   ```bash
   curl -s -X POST http://127.0.0.1:8080/__lab__/fault \
     -H 'Content-Type: application/json' \
     -d '{"userId":"alice","mode":"none"}'
   adb -s emulator-5554 shell am start -n com.andx.andx_transfer/.MainActivity
   ```
5. **UI & Terminal Check:**
   ```bash
   curl -s "http://127.0.0.1:8080/__lab__/stats?userId=alice"
   ```
   - *Expected:* On relaunch, `RetryScheduler` rebuilds from SQLite `pending_intents` and reconciles the **same** `idempotencyKey` (`200` / `by-key`) without a duplicate debit: `transferCount: 3`, `totalDebitedUnits: "4750000"`, `balanceUnits: "999995250000"`.

---

## 5. Scenario 5: Account Isolation (`alice` -> Logout -> `bob`)

1. **UI Action:** On **Account: alice**, tap the **Logout / Switch Account** icon (`logout_button`) in the top-right app bar.
2. **UI Action:** On **Select Fixture Account**, tap **Sign in as bob**.
   - *Expected:* **Account: bob** shows `Available Balance: 1000000 TEST` and **zero** `alice` transfers or pending intents.

---

## 6. Scenario 6: Automated Tests, DSA CLI & Mutation Evidence

Run in terminal from `/Users/sabarivasan/andX-task/andx_task/`:

```bash
# 1. Full Flutter & DSA suite (48 tests)
make test

# 2. IndexedPriorityQueue JSON-lines CLI smoke test
printf '{"op":"upsert","entry":{"id":"tx:1","dueMs":200,"priority":1}}\n{"op":"peek"}\n{"op":"size"}\n' | make -s dsa

# 3. Inspect intentional mutation test failure (proves key-reuse test catches duplicate debits)
cat evidence/mutation_test_failure.txt
```

**Expected Output:**
- `make test`: `All tests passed!` (`48/48` passed, exit `0`).
- `make -s dsa`: Clean stdout JSON-lines (`null`, `{"id":"tx:1","dueMs":200,"priority":1}`, `1`).
- `mutation_test_failure.txt`: Shows `Expected: <1>, Actual: <2>` when key reuse was intentionally broken before restoration.
