#!/bin/bash
set -euo pipefail
# Run the real SceneKit collision regression on the first available iPhone simulator.
SIMULATOR_ID=$(xcrun simctl list devices available -j | python3 -c 'import sys,json; d=json.load(sys.stdin); ids=[x["udid"] for group in d["devices"].values() for x in group if x.get("isAvailable") and x["name"].startswith("iPhone")]; print(ids[0] if ids else "")')
if [ -z "$SIMULATOR_ID" ]; then
  echo 'No available iPhone simulator for scaled-collision tests.' >&2
  exit 1
fi
xcodebuild test -quiet -project HandCube.xcodeproj -scheme HandCube \
  -parallel-testing-enabled NO \
  -sdk iphonesimulator -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -derivedDataPath build/TestDerivedData -resultBundlePath build/CollisionTests.xcresult \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' || {
    xcrun xcresulttool get test-results summary --path build/CollisionTests.xcresult || true
    exit 1
  }
