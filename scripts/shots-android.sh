#!/bin/bash
# Runs the app in an emulator and photographs the main screens.
set -euo pipefail
cd "$(dirname "$0")/.."
app=com.nb6rules.quietfeed
mkdir -p shots
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
snap() { name=$1; wait=$2; shift 2; adb shell am start -S -W -n $app/.MainActivity "$@"; sleep "$wait"; adb exec-out screencap -p > "shots/$name.png"; }
snap 1-first 8
snap 2-youtube 30 --es open youtube
snap 3-menu 12 --es open youtube --es menu 1
# Turn the Open App filter off from the menu, for comparison.
adb shell input tap 285 1616; sleep 2; adb shell input keyevent 4; sleep 4; adb exec-out screencap -p > shots/3b-nag.png
adb shell am start -S -W -n $app/.MainActivity --es open youtube --es menu 1; sleep 12; adb shell input tap 285 1616; sleep 1
snap 4-home 4
adb shell cmd uimode night yes
snap 5-dark 4
snap 6-reddit 25 --es open reddit
adb shell input keyevent 4; sleep 2; adb exec-out screencap -p > shots/7-back.png
adb logcat -d -b crash > shots/crash.txt
if [ -s shots/crash.txt ]; then cat shots/crash.txt; grep -q $app shots/crash.txt && exit 1; fi
adb shell pidof $app
