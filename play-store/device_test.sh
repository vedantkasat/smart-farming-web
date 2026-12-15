#!/usr/bin/env bash
# Runs inside the Android emulator job of .github/workflows/flutter.yml.
#   play-store/device_test.sh path/to/app-release.apk
# 1. On-phone tests (leaf model on the device) and the Play Store screenshots,
#    with the screen set to 1080x1920 (Play allows at most 2:1).
# 2. The release APK (shrunk and obfuscated by R8, the same code as the bundle)
#    with the network off, so it cannot reach the live Firebase database: it must
#    start, stay up and draw its first screen without a crash.
set -uo pipefail
APK="$(realpath "$1")"
OUT="$PWD/flutter_app/build/device"
mkdir -p "$OUT"
PKG=com.aissmsioit.b18.smartfarming
fail=0

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done'
adb shell wm size 1080x1920
adb shell wm density 420
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0

echo "::group::On-phone tests and screenshots"
( cd flutter_app && flutter drive --driver=test_driver/integration_test.dart \
    --target=integration_test/app_test.dart -d emulator-5554 ) 2>&1 | tee "$OUT/integration-test.log"
if [ "${PIPESTATUS[0]}" != 0 ]; then echo "::error::On-phone tests failed"; fail=1; fi
grep -h 'LEAF MODEL:' "$OUT/integration-test.log" || true
echo "::endgroup::"
adb uninstall "$PKG" >/dev/null 2>&1 || true

echo "::group::Release APK start-up, network off"
adb shell svc wifi disable; adb shell svc data disable
adb install -r "$APK" || { echo "::error::release APK did not install"; exit 1; }
adb logcat -c
adb shell am start -W -n "$PKG/.MainActivity" | tee "$OUT/am-start.txt"
sleep 25
if adb shell pidof "$PKG" >/dev/null; then echo "app still running after 25 s"; else echo "::error::the release app is not running"; fail=1; fi
adb exec-out screencap -p > "$OUT/release-first-screen.png"
adb logcat -d > "$OUT/logcat.txt"
if grep -E "FATAL EXCEPTION|AndroidRuntime: |F/libc|Fatal signal" "$OUT/logcat.txt"; then
  echo "::error::crash in the release app (see logcat.txt)"; fail=1
fi
grep -E "flutter|SmartFarming|Displayed $PKG" "$OUT/logcat.txt" | tail -40 || true
echo "::endgroup::"
adb shell svc wifi enable; adb shell svc data enable
exit $fail
