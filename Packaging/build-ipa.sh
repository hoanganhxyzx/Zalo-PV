#!/bin/bash
# Builds Zalỏ.ipa: original Zalo + ZaloPV.dylib (app) + ZaloPVCompat.dylib
# (app and every extension) + Liquid Glass + name/icon.
set -euo pipefail
ORIG="/mnt/user-data/uploads/Telegram/_ Zalo_v26.12.02.1-AppAssassin.ipa"
OUT="/home/claude/zalo-orig/out/Zalỏ.ipa"
T=/usr/local/lib/python3.13/site-packages/cyan/tools/Linux/x86_64
W=$(mktemp -d)
cp /home/claude/zalo-call/tweak/.theos/obj/ZaloPV.dylib "$W/ZaloPV.dylib"
cp /home/claude/zalo-call/compat/.theos/obj/ZaloPVCompat.dylib "$W/ZaloPVCompat.dylib"
PATH=/usr/bin:$PATH cyan -i "$ORIG" -o "$W/stage.ipa" -f "$W/ZaloPV.dylib" "$W/ZaloPVCompat.dylib" \
  -n "Zalỏ" -k /tmp/zi/Zalo-iOSVN-Icon.png -l /home/claude/zalo-call/pkg/liquidglass.plist -s >/dev/null
mkdir "$W/x" && cd "$W/x" && unzip -q ../stage.ipa
APP=Payload/Zalo.app
for appex in "$APP"/PlugIns/*.appex; do
  exe=$(/usr/bin/python3 -c "import plistlib,sys;print(plistlib.load(open(sys.argv[1],'rb'))['CFBundleExecutable'])" "$appex/Info.plist")
  bin="$appex/$exe"
  "$T/ldid" -e "$bin" > "$W/ents.plist" 2>/dev/null || true
  "$T/insert_dylib" --weak --inplace --all-yes "@executable_path/../../Frameworks/ZaloPVCompat.dylib" "$bin" >/dev/null
  if [ -s "$W/ents.plist" ]; then "$T/ldid" -S"$W/ents.plist" "$bin"; else "$T/ldid" -S "$bin"; fi
  echo "extension: $(basename "$appex")"
done
rm -f "$OUT" && zip -qry "$OUT" Payload
cd / && rm -rf "$W"
echo "built $OUT"
