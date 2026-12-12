#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodebuild >/dev/null || { echo 'Requires macOS and Xcode'; exit 1; }
command -v xcodegen >/dev/null || { echo 'Install XcodeGen: brew install xcodegen'; exit 1; }
mkdir -p build
python3 scripts/panoramas.py
cat HandCube/ThrowEstimator.swift scripts/test-throw-estimator.swift > build/ThrowEstimatorChecks.swift
xcrun --sdk macosx swift build/ThrowEstimatorChecks.swift
cat HandCube/BimanualScale.swift scripts/test-bimanual-scale.swift > build/BimanualScaleChecks.swift
xcrun --sdk macosx swift build/BimanualScaleChecks.swift
cat HandCube/YouTubeVideoURL.swift scripts/test-youtube-url.swift > build/YouTubeURLChecks.swift
xcrun --sdk macosx swift build/YouTubeURLChecks.swift
cat HandCube/WallSnap.swift scripts/test-wall-snap.swift > build/WallSnapChecks.swift
xcrun --sdk macosx swift build/WallSnapChecks.swift
cat HandCube/ResizeArcGeometry.swift scripts/test-resize-arc.swift > build/ResizeArcChecks.swift
xcrun --sdk macosx swift build/ResizeArcChecks.swift
cat HandCube/InteractionMath.swift scripts/test-interaction-math.swift > build/InteractionMathChecks.swift
xcrun --sdk macosx swift build/InteractionMathChecks.swift
cat HandCube/BackHandTapGate.swift scripts/test-back-hand.swift > build/BackHandChecks.swift
xcrun --sdk macosx swift build/BackHandChecks.swift
cat HandCube/HandRoleTracker.swift scripts/test-hand-roles.swift > build/HandRoleChecks.swift
xcrun --sdk macosx swift build/HandRoleChecks.swift
cat HandCube/TwoHandCreationGate.swift scripts/test-two-hand-creation.swift > build/TwoHandCreationChecks.swift
xcrun --sdk macosx swift build/TwoHandCreationChecks.swift
cat HandCube/PinchState.swift scripts/test-pinch-state.swift > build/PinchChecks.swift
xcrun --sdk macosx swift build/PinchChecks.swift
cat HandCube/DriveInputState.swift scripts/test-drive-input.swift > build/DriveInputChecks.swift
xcrun --sdk macosx swift build/DriveInputChecks.swift
cat HandCube/HandDepthCluster.swift scripts/test-hand-depth-cluster.swift > build/HandDepthClusterChecks.swift
xcrun --sdk macosx swift build/HandDepthClusterChecks.swift
cat HandCube/AmbientFillMath.swift scripts/test-ambient-fill.swift > build/AmbientFillChecks.swift
xcrun --sdk macosx swift build/AmbientFillChecks.swift
cat HandCube/FootMotion.swift scripts/test-foot-motion.swift > build/FootMotionChecks.swift
xcrun --sdk macosx swift build/FootMotionChecks.swift
cat HandCube/HandContactMath.swift scripts/test-hand-contact.swift > build/HandContactChecks.swift
xcrun --sdk macosx swift build/HandContactChecks.swift
cat HandCube/HandContactMath.swift HandCube/SpatialHandSample.swift HandCube/PalmSupportGeometry.swift scripts/test-palm-support.swift > build/PalmSupportChecks.swift
xcrun --sdk macosx swift build/PalmSupportChecks.swift
cat HandCube/MediaProjection.swift scripts/test-media-projection.swift > build/MediaProjectionChecks.swift
xcrun --sdk macosx swift build/MediaProjectionChecks.swift
python3 scripts/check-media-scripts.py
cat HandCube/CameraImageMapping.swift scripts/test-camera-image-mapping.swift > build/CameraMappingChecks.swift
xcrun --sdk macosx swift build/CameraMappingChecks.swift
cat HandCube/PanelPlacement.swift scripts/test-panel-placement.swift > build/PanelPlacementChecks.swift
xcrun --sdk macosx swift build/PanelPlacementChecks.swift
xcodegen generate --spec project.yml
bash scripts/test-ios-collision.sh
xcodebuild -project HandCube.xcodeproj -scheme HandCube -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
APP="build/DerivedData/Build/Products/Release-iphoneos/HandCube.app"
test -x "$APP/HandCube"
for photo in misty_pines lakeside_sunrise lago_disola; do
  test -s "$APP/pano_${photo}.jpg"
done
file "$APP/HandCube"
lipo "$APP/HandCube" -verify_arch arm64
plutil -lint "$APP/Info.plist"
mkdir -p build/package/Payload
rm -rf build/package/Payload/HandCube.app
cp -R "$APP" build/package/Payload/
rm -f build/HandCube-unsigned.ipa
(cd build/package && /usr/bin/zip -qry ../HandCube-unsigned.ipa Payload)
unzip -t build/HandCube-unsigned.ipa
shasum -a 256 build/HandCube-unsigned.ipa > build/HandCube-unsigned.ipa.sha256
echo 'Ready: build/HandCube-unsigned.ipa'
