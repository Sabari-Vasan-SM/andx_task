# ANDX Mobile QA & Testing Suite

This directory contains the Senior QA Lead documentation, runnable end-to-end QA scripts, and observed execution reports for `/Users/sabarivasan/andX-task/andx_task/`.

## Directory Layout

- `TEST_PLAN.md` — Risk-based test strategy, test pyramid, environments, entry/exit criteria, and requirement traceability matrix (`SPECIFICATION.txt` 02–07, `DATA-STRUCTURES.txt`, `mock-api/CONTRACT.txt`).
- `TEST_CASES.md` — 56 structured test cases (`TC-001`–`TC-056`) mapped to automated tests, QA scripts, and observed statuses.
- `BUG_AND_RISK_LOG.md` — Defects discovered and resolved during implementation/QA, plus residual risks and mitigations.
- `scripts/` — Runnable shell QA harnesses:
  - `run_all_qa.sh` — Master runner executing `flutter analyze`, `make test`, `test_dsa_cli.sh`, `test_mock_api_e2e.sh`, `make mobile-build`, and `test_emulator_smoke.sh`, writing `reports/qa_execution_report.md` and `reports/qa_results.json`.
  - `test_dsa_cli.sh` — Validates `make -s dsa` (`bin/dsa_adapter.dart`) against `scheduler.json` (15 fixture cases) and 11 boundary/`INVALID_INPUT` cases.
  - `test_mock_api_e2e.sh` — Validates Dockerized `mock-api` (`/health`, `alice`/`bob` login, rotating 401 refresh, `201`/`200`/`409`/`422`, `drop-after-commit` + `/v1/transfers/by-key`, pagination & `/__lab__/version`).
  - `test_emulator_smoke.sh` — Checks `emulator-5554`, installs `com.andx.andx_transfer`, verifies `am force-stop` + relaunch, and checks `adb logcat` for absence of plaintext bearer/refresh tokens (skips cleanly if no emulator is attached).
- `reports/` — Machine-readable and markdown QA execution outputs (`qa_execution_report.md`, `qa_results.json`).

## Quick Start

From repository root `/Users/sabarivasan/andX-task/andx_task/`:

```bash
# Run full QA suite (writes testing/reports/qa_execution_report.md & qa_results.json)
./testing/scripts/run_all_qa.sh

# Run individual checks
make test
./testing/scripts/test_dsa_cli.sh
./testing/scripts/test_mock_api_e2e.sh
./testing/scripts/test_emulator_smoke.sh
```
