#!/bin/sh
# Builds a release of the app and copies it to dist/GitGrail.app.
# The build number is the number of commits. The About panel also shows the commit.
set -e
cd "$(dirname "$0")/.."
commit=$(git rev-parse --short HEAD)
[ -z "$(git status --porcelain)" ] || commit="$commit with changes"
xcodebuild -project GitGrail.xcodeproj -scheme GitGrail -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath .build/xcode -quiet build \
    CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" GIT_COMMIT="$commit"
rm -rf dist/GitGrail.app
mkdir -p dist
cp -R .build/xcode/Build/Products/Release/GitGrail.app dist/
echo "Built dist/GitGrail.app"
