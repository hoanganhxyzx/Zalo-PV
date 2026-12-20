#!/bin/bash
set -euo pipefail
device="$(xcrun simctl list -j devices available | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "iPhone" in d["name"]))')"
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
app=build/sim/ZaloPV.app
mkdir -p "$app"
cp Info.plist build/Payload/ZaloPV.app/*.png "$app/"
xcrun --sdk iphonesimulator swiftc -swift-version 5 -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target "$(uname -m)-apple-ios16.0-simulator" -parse-as-library -module-name ZaloPV Sources/*.swift -o "$app/ZaloPV"
codesign --force --sign - --timestamp=none "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
for screen in home dark archive audio tools; do
 if [ "$screen" = "home" ]; then
  xcrun simctl ui "$device" appearance light
 else
  xcrun simctl ui "$device" appearance dark
 fi
 xcrun simctl launch "$device" com.iosvn.zalopv.business -preview "-$screen"
 sleep 6
 xcrun simctl io "$device" screenshot "build/$screen.png"
 xcrun simctl terminate "$device" com.iosvn.zalopv.business
done
echo SIMULATOR_PASS
