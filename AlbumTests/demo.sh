#!/bin/bash
set -euo pipefail
sdk=iphoneos
triple=arm64-apple-ios15.1
app=build/preview/Payload/PVStyle.app
if [[ -n "${1:-}" ]]; then
  sdk=iphonesimulator
  triple="$(uname -m)-apple-ios15.1-simulator"
  app=build/PVStyle.app
fi
mkdir -p "$app"
python3 - "$app" <<'PY'
import sys, plistlib
with open(sys.argv[1]+'/Info.plist','wb') as f:
    plistlib.dump(dict(CFBundleIdentifier='com.iosvn.pvstyle.preview',CFBundleName='PV Style',
        CFBundleDisplayName='PV Style',CFBundleExecutable='PVStyle',CFBundlePackageType='APPL',
        CFBundleVersion='2',CFBundleShortVersionString='3.15.4',MinimumOSVersion='15.1',
        LSRequiresIPhoneOS=True,UIDeviceFamily=[1],UILaunchScreen={},
        UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait']),f)
PY
xcrun --sdk "$sdk" clang -isysroot "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "$triple" \
  -fobjc-arc -DPV_STYLE_DEMO=1 -IZaloTweak/src AlbumTests/StyleDemo.m -framework CoreGraphics \
  -framework QuartzCore -framework CallKit -framework ImageIO -framework UniformTypeIdentifiers \
  -framework UIKit -framework Foundation -framework AVFoundation -framework PhotosUI -framework Photos -framework CoreMedia \
  -o "$app/PVStyle"
plutil -lint "$app/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
if [[ "$sdk" = iphonesimulator ]]; then
  id=com.iosvn.pvstyle.preview
  xcrun simctl install "$1" "$app"
  dir="$(xcrun simctl get_app_container "$1" "$id" data)"
  xcrun simctl launch "$1" "$id"
  for _ in {1..60}; do
    test ! -s "$dir/Documents/demo-status" || break
    sleep .5
  done
  grep '^PASS' "$dir/Documents/demo-status"
  xcrun simctl terminate "$1" "$id"
  exit 0
fi
lipo "$app/PVStyle" -verify_arch arm64
cd build/preview
zip -qr ../PV-Style-Demo.ipa Payload
cd ..
shasum -a 256 PV-Style-Demo.ipa >> component.sha256
