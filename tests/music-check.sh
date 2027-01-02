#!/bin/bash
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
available = [(tuple(map(int, runtime.split("iOS-")[1].split("-"))), d["udid"])
             for runtime, devices in json.load(sys.stdin)["devices"].items() if runtime.endswith("iOS-18-5")
             for d in devices if d["name"]=="iPhone 16"]
print(sorted(d for v,d in available if v==max(available)[0])[0])')
echo "Testing on $device"
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b
trap 'dir=$(xcrun simctl get_app_container "$device" com.nb6rules.quietfeed data || true); cat "$dir"/Documents/music*.txt || true' EXIT
xcodebuild -project QuietFeed.xcodeproj -scheme MusicChecks -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES ARCHS=arm64 test | grep -E 'MUSIC|error:|Test Case|Test Suite|failed|Failure'
