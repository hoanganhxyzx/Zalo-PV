#!/bin/bash
set -euo pipefail
python3 Extension/metadata.py
for module in PVShare PVBlocker; do
  dir="build/PlugIns/$module.appex"
  plutil -lint "$dir/Info.plist"
  if [[ "$module" == PVShare ]]; then
    sources=(Sources/*.swift Extension/Share.swift)
    sips -z 180 180 Icon.png --out "$dir/PVMark.png" >/dev/null
  else
    sources=(Extension/Blocker.swift)
  fi
  xcrun --sdk iphoneos swiftc -swift-version 5 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -target arm64-apple-ios16.0 -application-extension -parse-as-library -D PV_EXTENSION \
    -O -module-name "$module" "${sources[@]}" -Xlinker -e -Xlinker _NSExtensionMain -o "$dir/$module"
  codesign --force --sign - --timestamp=none --entitlements PV.entitlements "$dir"
  codesign --verify --strict "$dir"
done
cd build
zip -qr PVExtensions.zip PlugIns
shasum -a 256 PVExtensions.zip > checksums.txt
