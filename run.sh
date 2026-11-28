#!/bin/bash
# Tek komutla: güncelle → projeyi üret → simülatörde derle, kur, çalıştır.
# Kullanım: ./run.sh
set -euo pipefail
cd "$(dirname "$0")"

echo "▸ Güncelleniyor"
git pull --ff-only

command -v xcodegen >/dev/null || { echo "▸ XcodeGen kuruluyor"; brew install xcodegen; }
echo "▸ Proje üretiliyor"
rm -f Konsol/Info.plist Konsol/Konsol.entitlements Config/KonsolWidgets-Info.plist Config/KonsolWidgets.entitlements  # eski konumdan kalanlar
xcodegen generate --quiet

# Açık bir iPhone simülatörü varsa onu, yoksa ilk uygun iPhone'u kullan.
UDID=$(xcrun simctl list devices booted -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
print(next((x["udid"] for v in d.values() for x in v if x["name"].startswith("iPhone")), ""))')
if [ -z "$UDID" ]; then
  UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
print(next(x["udid"] for r,v in d.items() if "iOS" in r for x in v if x["name"].startswith("iPhone")))')
  echo "▸ Simülatör açılıyor"
  xcrun simctl boot "$UDID"
fi
open -a Simulator

echo "▸ Derleniyor"
xcodebuild -project Konsol.xcodeproj -scheme Konsol -configuration Debug \
  -destination "id=$UDID" -derivedDataPath build -quiet build

APP=build/Build/Products/Debug-iphonesimulator/Konsol.app
BUNDLE=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")

echo "▸ Kuruluyor"
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant location-always "$BUNDLE" || true
# Sabit konum (Kadıköy) → park halinde sayılır. Sürüş testi: Features → Location → Freeway Drive
xcrun simctl location "$UDID" set 40.9900,29.0280 || true

echo "▸ Başlatılıyor"
xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE"

echo "✓ Hazır. Simülatörde: I/O → External Displays → CarPlay"
