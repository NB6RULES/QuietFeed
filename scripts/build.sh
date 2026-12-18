#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-$(python3 scripts/release.py next)}"
build="${2:-1}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcodebuild -quiet -project QuietFeed.xcodeproj -target QuietFeed \
  -sdk iphoneos -configuration Release \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
  CONFIGURATION_BUILD_DIR="$work/Products" OBJROOT="$work/Intermediates" build
xcrun lipo "$work/Products/QuietFeed.app/QuietFeed" -verify_arch arm64
mkdir "$work/Payload"
mv "$work/Products/QuietFeed.app" "$work/Payload/"
(cd "$work" && /usr/bin/zip -qry QuietFeed.ipa Payload)
mv "$work/QuietFeed.ipa" .
python3 scripts/release.py publish "$version" "$build"
