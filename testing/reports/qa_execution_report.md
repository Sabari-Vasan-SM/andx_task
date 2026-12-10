# QA Execution Report

- **Timestamp (UTC):** `2026-12-10T14:20:18Z`
- **Overall Status:** `PASSED`

| Step | Command | Status | Duration (s) |
| --- | --- | --- | ---: |
| `flutter_analyze` | `flutter analyze` | `passed` | 2.56 |
| `make_test` | `make test` | `passed` | 5.48 |
| `dsa_cli_e2e` | `/Users/sabarivasan/andX-task/andx_task/testing/scripts/test_dsa_cli.sh` | `passed` | 0.45 |
| `mock_api_e2e` | `/Users/sabarivasan/andX-task/andx_task/testing/scripts/test_mock_api_e2e.sh` | `passed` | 3.36 |
| `mobile_build` | `make mobile-build` | `passed` | 3.33 |
| `emulator_smoke` | `/Users/sabarivasan/andX-task/andx_task/testing/scripts/test_emulator_smoke.sh` | `skipped` | 0.02 |

## Step Output Excerpts

### flutter_analyze (`passed`)
```text
  stack_trace 1.12.1 (1.12.2 available)
  test 1.31.0 (1.34.0 available)
  test_api 0.7.11 (0.7.16 available)
  test_core 0.6.17 (0.6.22 available)
  vector_math 2.2.0 (2.4.4 available)
  web 1.1.1 (1.1.2 available)
  xml 7.0.1 (7.2.0 available)
Got dependencies!
27 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
Analyzing app...                                                
No issues found! (ran in 1.4s)
```

### make_test (`passed`)
```text
00:00 +37: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level success flow: sign in as alice and complete transfer
00:00 +38: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level success flow: sign in as alice and complete transfer
00:00 +39: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level success flow: sign in as alice and complete transfer
00:01 +40: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level success flow: sign in as alice and complete transfer
00:01 +41: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level success flow: sign in as alice and complete transfer
00:01 +42: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level success flow: sign in as alice and complete transfer
00:01 +43: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: App-level recovery flow: lost response shows Unknown then reconciles cleanly
00:02 +44: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: Large-text accessibility scale (2.0x) renders without overflow
00:02 +45: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: Splash screen & skeleton loading placeholders render cleanly
00:02 +46: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: TransferSubmittingSkeleton renders cleanly in monochrome theme
00:02 +47: /Users/sabarivasan/andX-task/andx_task/app/test/widget_test.dart: Expandable Recent Activity card reveals full details and collapses on second tap
00:03 +48: All tests passed!
```

### dsa_cli_e2e (`passed`)
```text
DSA CLI QA PASSED: 15 fixture cases + 11 boundary/invalid cases verified.
```

### mock_api_e2e (`passed`)
```text
MOCK API E2E QA PASSED: health, auth/refresh rotation, 201/200/409/422, drop-after-commit/by-key, pagination & versioning verified.
 Image andx-mobile-assessment-mock-api Building 
 Image andx-mobile-assessment-mock-api Built 
 Container andx-mobile-assessment-mock-api-1 Running 
 Container andx-mobile-assessment-mock-api-1 Waiting 
 Container andx-mobile-assessment-mock-api-1 Healthy 
 Image andx-mobile-assessment-mock-api Building 
 Image andx-mobile-assessment-mock-api Built 
 Container andx-mobile-assessment-mock-api-1 Running 
 Container andx-mobile-assessment-mock-api-1 Waiting 
 Container andx-mobile-assessment-mock-api-1 Healthy
```

### mobile_build (`passed`)
```text
  stack_trace 1.12.1 (1.12.2 available)
  test 1.31.0 (1.34.0 available)
  test_api 0.7.11 (0.7.16 available)
  test_core 0.6.17 (0.6.22 available)
  vector_math 2.2.0 (2.4.4 available)
  web 1.1.1 (1.1.2 available)
  xml 7.0.1 (7.2.0 available)
Got dependencies!
27 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
Running Gradle task 'assembleDebug'...                           1,584ms
✓ Built build/app/outputs/flutter-apk/app-debug.apk
```

### emulator_smoke (`skipped`)
```text
SKIPPED: emulator-5554 not attached
```
