#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1
app=build/root/AmberEye.app
mkdir -p "$app/Contents"/{MacOS,Resources} dist
for cpu in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -target "$cpu-apple-macosx14.0" macos/{main,Gaze}.swift -o "build/$cpu"
done
lipo -create build/{arm64,x86_64} -output "$app/Contents/MacOS/AmberWall"
cp macos/Info.plist "$app/Contents/"
cp macos/{Amber.icns,eye.metal} assets/{eye,moor,shut,clear}.png "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/"
codesign --force --sign - --identifier org.ambereyewallpaper.AmberEye "$app"
codesign --verify --strict --deep "$app"
pkgbuild --analyze --root build/root build/components.plist
plutil -replace 0.BundleIsRelocatable -bool false build/components.plist
pkgbuild --root build/root --component-plist build/components.plist --install-location /Applications \
  --scripts macos/scripts --identifier org.ambereyewallpaper.AmberEye.pkg \
  --version 1.0.0 dist/AmberEye-macOS-universal.pkg
