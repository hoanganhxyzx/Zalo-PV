#!/bin/bash
set -euo pipefail
mkdir -p build
xcrun swiftc -swift-version 5 -parse-as-library Sources/Model.swift Sources/Original.swift Tests/Check.swift -o build/check
build/check
python3 - <<'PY'
from pathlib import Path
import zipfile,unicodedata
z = zipfile.ZipFile('build/fixture.zip')
print('ZIP entries', z.namelist())
assert len(z.namelist()) == 1 and unicodedata.normalize("NFC",z.namelist()[0]) == 'Ảnh thử.png'
assert z.testzip() is None and z.read(z.namelist()[0]) == Path('Icon.png').read_bytes()
assert z.infolist()[0].compress_type == zipfile.ZIP_STORED
print("PASS independent ZIP extraction, Vietnamese filename, CRC and byte-for-byte match")
PY
app=build/Payload/ZaloPV.app
mkdir -p "$app"
cp Info.plist "$app"
plutil -lint "$app/Info.plist"
sips -z 120 120 Icon.png --out "$app/Icon60@2x.png" >/dev/null
sips -z 180 180 Icon.png --out "$app/Icon60@3x.png" >/dev/null
cp "$app/Icon60@3x.png" "$app/PVMark.png"
xcrun --sdk iphoneos swiftc -swift-version 5 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios16.0 -parse-as-library -O -module-name ZaloPV Sources/*.swift -o "$app/ZaloPV"
# Share and Safari extensions live inside the app (built by Scripts/extensions.sh).
if [ -d build/PlugIns ]; then
  rm -rf "$app/PlugIns" && cp -R build/PlugIns "$app/PlugIns"
  for appex in "$app"/PlugIns/*.appex; do
    id=$(plutil -extract CFBundleIdentifier raw "$appex/Info.plist")
    case "$id" in "$(plutil -extract CFBundleIdentifier raw Info.plist)".*) ;; *) echo "bad extension id $id"; exit 1;; esac
  done
fi
codesign --force --sign - --timestamp=none --entitlements PV.entitlements "$app"
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
cd build
ditto -c -k --keepParent Payload "ZaloPV-Business-$version.ipa"
unzip -tq "ZaloPV-Business-$version.ipa"
shasum -a 256 "ZaloPV-Business-$version.ipa" > SHA256.txt
