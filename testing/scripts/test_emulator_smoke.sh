#!/usr/bin/env bash
set -euo pipefail

# QA Script: Emulator smoke test (install, launch, am force-stop + relaunch, logcat token-leak check).
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"

PKG="com.andx.andx_transfer"
ACT="$PKG/.MainActivity"
APK="$ROOT_DIR/app/build/app/outputs/flutter-apk/app-debug.apk"

if ! command -v adb >/dev/null 2>&1; then
  echo "SKIPPED: adb not found on PATH"
  exit 0
fi

if ! adb devices | grep -q "emulator-5554[[:space:]]device"; then
  echo "SKIPPED: emulator-5554 not attached"
  exit 0
fi

if [ ! -f "$APK" ]; then
  echo "Building debug APK first..."
  (cd "$ROOT_DIR/app" && flutter build apk --debug)
fi

adb -s emulator-5554 install -r "$APK" >/dev/null
adb -s emulator-5554 logcat -c
adb -s emulator-5554 shell am start -W -n "$ACT" >/dev/null
sleep 2
PID_1="$(adb -s emulator-5554 shell pidof "$PKG" || true)"
if [ -z "$PID_1" ]; then
  echo "FAIL: App failed to start"
  exit 1
fi

adb -s emulator-5554 shell am force-stop "$PKG"
PID_KILLED="$(adb -s emulator-5554 shell pidof "$PKG" || true)"
if [ -n "$PID_KILLED" ]; then
  echo "FAIL: App still running after force-stop ($PID_KILLED)"
  exit 1
fi

adb -s emulator-5554 shell am start -W -n "$ACT" >/dev/null
sleep 2
PID_2="$(adb -s emulator-5554 shell pidof "$PKG" || true)"
if [ -z "$PID_2" ]; then
  echo "FAIL: App failed to relaunch after force-stop"
  exit 1
fi

# Verify no plaintext Bearer or refreshToken leaked into logcat
if adb -s emulator-5554 logcat -d | grep -E "Bearer [A-Za-z0-9._-]{10,}|refreshToken" >/dev/null 2>&1; then
  echo "FAIL: Potential plaintext token found in logcat!"
  exit 1
fi

echo "EMULATOR SMOKE QA PASSED: installed, launched (PID=$PID_1), force-stopped, relaunched (PID=$PID_2), 0 plaintext tokens in logcat."
