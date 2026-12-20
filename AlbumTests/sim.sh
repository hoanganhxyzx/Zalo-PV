#!/bin/bash
set -euo pipefail
device="$(xcrun simctl list -j devices available | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if "iPhone" in d["name"]))')"
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
app=build/AlbumCheck.app
mkdir -p "$app"
cp build/converted.mp4 "$app/"
id=com.iosvn.testing.album
python3 - <<'PY'
import plistlib
with open('build/AlbumCheck.app/Info.plist','wb') as f:
    plistlib.dump(dict(CFBundleIdentifier='com.iosvn.testing.album', CFBundleName='AlbumCheck',CFBundleExecutable='AlbumCheck',
        CFBundlePackageType='APPL', CFBundleVersion='1',CFBundleShortVersionString='1.0',MinimumOSVersion='15.1',UILaunchScreen={},
        NSPhotoLibraryUsageDescription='Verify the synthetic test movie.',NSPhotoLibraryAddUsageDescription='Save the synthetic test movie.'),f)
PY
xcrun --sdk iphonesimulator clang -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target "$(uname -m)-apple-ios15.1-simulator" -fobjc-arc -Wno-deprecated-declarations -IZaloTweak/src AlbumTests/Simulator.m ZaloTweak/src/PVAlbum.m -framework UIKit -framework Foundation -framework AVFoundation -framework Photos -framework CoreMedia -o "$app/AlbumCheck"
codesign --force --sign - --timestamp=none "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
dir="$(xcrun simctl get_app_container "$device" "$id" data)"
for state in grant revoke; do
  xcrun simctl privacy "$device" "$state" photos-add "$id"
  xcrun simctl privacy "$device" "$state" photos "$id"
  if [ "$state" = grant ]; then flag=-allowed; else flag=-denied; fi
  xcrun simctl launch --stdout="$PWD/build/stdout" --stderr="$PWD/build/stderr" "$device" "$id" "$flag"
  dir="$(xcrun simctl get_app_container "$device" "$id" data)"
  marker="$dir/Documents/album-status"
  for i in {1..55}; do test ! -s "$marker" || break; sleep 1; done
  cat "$dir/Documents/step" || true; echo
  if [[ ! -s "$marker" ]]; then
    tail -30 build/stderr || true
    xcrun simctl spawn "$device" log show --style compact --last 120s --predicate 'process == "AlbumCheck"' | tail -18 || true
  fi
  cat "$marker"; echo
  grep -q '^PASS' "$marker"
  mv "$marker" "build/$state.txt"
  xcrun simctl terminate "$device" "$id" || true
done
