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
snap 3b-watch 35 --es open youtube --es watch RsmYsMzIZLA
snap 3c-mini 38 --es open youtube --es watch RsmYsMzIZLA --es mini 1
snap 4-home 4
adb shell input tap 960 170; sleep 2; adb exec-out screencap -p > shots/4b-settings.png
adb shell cmd uimode night yes
snap 5-dark 4
snap 6b-music 26 --es open ytmusic
snap 6-reddit 25 --es open reddit
adb shell input keyevent 4; sleep 2; adb exec-out screencap -p > shots/7-back.png
adb logcat -d -b crash > shots/crash.txt
if [ -s shots/crash.txt ]; then cat shots/crash.txt; grep -q $app shots/crash.txt && exit 1; fi
adb shell pidof $app
