#!/bin/bash
set -euo pipefail
mkdir -p build
xcrun swiftc -swift-version 5 -parse-as-library Sources/Model.swift Tests/Check.swift -o build/check
build/check
app=build/Payload/ZaloPV.app
mkdir -p "$app"
cp Info.plist "$app"
plutil -lint "$app/Info.plist"
sips -z 120 120 Icon.png --out "$app/Icon60@2x.png" >/dev/null
sips -z 180 180 Icon.png --out "$app/Icon60@3x.png" >/dev/null
xcrun --sdk iphoneos swiftc -swift-version 5 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios16.0 -parse-as-library -O -module-name ZaloPV Sources/*.swift -o "$app/ZaloPV"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
cd build
ditto -c -k --keepParent Payload ZaloPV-1.0.0.ipa
unzip -tq ZaloPV-1.0.0.ipa
shasum -a 256 ZaloPV-1.0.0.ipa > SHA256.txt
