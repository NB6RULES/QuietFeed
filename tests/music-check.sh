#!/bin/bash
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
available = [(tuple(map(int, runtime.split("iOS-")[1].split("-"))), d["udid"])
             for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS-" in runtime
             for d in devices if d["name"].startswith("iPhone")]
print(max(available)[1])')
echo "Testing on $device"
trap 'dir=$(xcrun simctl get_app_container "$device" com.nb6rules.quietfeed data); cat "$dir"/Documents/music*.txt || true' EXIT
xcodebuild -project QuietFeed.xcodeproj -scheme MusicChecks -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES ARCHS=arm64 test | grep -E 'MUSIC|error:|Testing|Test Case|Test Suite|failed|Failure'
