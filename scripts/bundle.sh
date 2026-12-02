#!/bin/sh
# Builds a release of the app and copies it to dist/GitGrail.app.
set -e
cd "$(dirname "$0")/.."
xcodebuild -project GitGrail.xcodeproj -scheme GitGrail -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath .build/xcode -quiet build
rm -rf dist/GitGrail.app
mkdir -p dist
cp -R .build/xcode/Build/Products/Release/GitGrail.app dist/
echo "Built dist/GitGrail.app"
