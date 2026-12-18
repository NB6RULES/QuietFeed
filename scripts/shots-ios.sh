#!/bin/bash
# Runs the app in a simulator and photographs the main screens.
set -euo pipefail
cd "$(dirname "$0")/.."
id=com.nb6rules.quietfeed
mkdir -p shots
xcodebuild -quiet -project QuietFeed.xcodeproj -target QuietFeed -sdk iphonesimulator -configuration Debug \
  CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO ARCHS=arm64 CONFIGURATION_BUILD_DIR="$PWD/build/sim" build
device=$(xcrun simctl list devices available | grep -m1 -E 'iPhone 1[67] \(' | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device"
xcrun simctl install "$device" build/sim/QuietFeed.app
snap() { name=$1; wait=$2; shift 2; xcrun simctl launch --terminate-running-process "$device" $id "$@"; sleep "$wait"; xcrun simctl io "$device" screenshot "shots/$name.png"; }
snap 1-first 12
snap 2-youtube 25 -open youtube
snap 3-menu 15 -open youtube -menu YES
snap 4-home 5
xcrun simctl ui "$device" appearance dark
snap 5-dark 5
snap 6-reddit 20 -open reddit
for f in shots/*.png; do sips -Z 1100 "$f" >/dev/null; done
