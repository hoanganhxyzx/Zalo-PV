#!/bin/bash
set -euo pipefail
device="$(xcrun simctl list -j devices available | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "iPhone" in d["name"]))')"
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
app=build/sim/ZaloPV.app
mkdir -p "$app"
cp Info.plist build/Payload/ZaloPV.app/*.png build/PlugIns/PVBlocker.appex/rules.json "$app/"
xcrun --sdk iphonesimulator swiftc -swift-version 5 -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target "$(uname -m)-apple-ios16.0-simulator" -D PV_EXTENSION -parse-as-library -module-name ZaloPV Sources/*.swift Extension/Share.swift Extension/Preview.swift -o "$app/ZaloPV"
codesign --force --sign - --timestamp=none "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
id=com.iosvn.zalopv.business
xcrun simctl launch "$device" "$id" -preview
path="$(xcrun simctl get_app_container "$device" "$id" data)/Documents/verified"
for count in {1..40}; do
  if [[ -f "$path" ]]; then break; fi
  sleep 1
done
sleep 2
xcrun simctl io "$device" screenshot build/PVShare.png
grep -q PASS "$path"
echo SIMULATOR_SHARE_AND_WEBKIT_PASS
