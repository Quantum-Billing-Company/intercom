#!/usr/bin/env bash
# Records the screen video for the Google Play foreground service declaration.
# Runs integration_test/fgs_demo_test.dart and, at its FGS_* log markers,
# allows the permission dialogs, leaves the app, shows the notification and
# comes back. Output: fgs-demo.mp4 and drive.log. Used by fgs-demo.yml.
set -u
PKG=com.quantumbilling.intercom
adb logcat -c
flutter drive --no-enable-impeller --driver=test_driver/integration_test.dart \
  --target=integration_test/fgs_demo_test.dart -d emulator-5554 > drive.log 2>&1 &
DRIVE=$!

mark() { adb logcat -d -s flutter:I 2>/dev/null | grep -q "$1"; }
until_mark() {
  for _ in $(seq 1 "$2"); do
    mark "$1" && return 0
    kill -0 $DRIVE 2>/dev/null || return 1
    sleep 1
  done
  return 1
}
# Taps "While using the app" or "Allow" when Android asks for a permission.
allow() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 0
  adb exec-out cat /sdcard/ui.xml > ui.xml 2>/dev/null || return 0
  python3 - <<'P'
import re, subprocess
x = open('ui.xml', encoding='utf-8', errors='ignore').read()
for m in re.finditer(r'<node [^>]*>', x):
    n = m.group(0)
    if 'permissioncontroller' in n and re.search(r'text="(While using the app|Allow)"', n):
        x1, y1, x2, y2 = map(int, re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n).groups())
        subprocess.run(['adb', 'shell', 'input', 'tap', str((x1 + x2) // 2), str((y1 + y2) // 2)])
        print('allowed a permission')
        break
P
}

until_mark FGS_START 1200 || { echo 'the test did not start'; tail -80 drive.log; exit 1; }
# The test waits 4 s before the app starts: grant what it will ask for, so
# no dialog covers the screen, and close any "isn't responding" dialog the
# slow emulator left behind.
for p in RECORD_AUDIO POST_NOTIFICATIONS CAMERA BLUETOOTH_CONNECT; do adb shell pm grant $PKG android.permission.$p; done
closedialogs() { adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1; }
closedialogs
adb shell screenrecord --bit-rate 6000000 --time-limit 180 /sdcard/fgs-demo.mp4 &
REC=$!

while ! mark FGS_HOME; do
  kill -0 $DRIVE 2>/dev/null || { echo 'the test ended early'; tail -80 drive.log; break; }
  allow
  sleep 1
done
closedialogs
sleep 2
adb shell input keyevent KEYCODE_HOME
sleep 5
adb shell cmd statusbar expand-notifications
sleep 9
adb shell cmd statusbar collapse
sleep 4
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 2
closedialogs

until_mark FGS_END 120 || echo 'no FGS_END'
sleep 2
adb shell pkill -INT screenrecord
sleep 4
wait $REC 2>/dev/null
adb pull /sdcard/fgs-demo.mp4 fgs-demo.mp4
wait $DRIVE; echo "drive exit $?"
tail -30 drive.log
