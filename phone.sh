#!/bin/bash
# Telefona kabloyla kurmak için (ücretsiz Apple ID ile).
# CarPlay ve App Group yetkileri çıkarılır: CarPlay görünmez, telefon tarafı çalışır.
# Kullanım: ./phone.sh   → sonra Xcode'da Team seç, iPhone'u seç, ▶
# Simülatöre geri dönmek için: ./run.sh
set -euo pipefail
cd "$(dirname "$0")"

git pull --ff-only || true
command -v xcodegen >/dev/null || brew install xcodegen

echo "▸ Telefon testi projesi üretiliyor (CarPlay/App Group yetkisiz)"
python3 - <<'EOF'
import re
s = open("project.yml").read()
s = s.replace("        com.apple.developer.carplay-maps: true\n", "")
s = s.replace("        com.apple.security.application-groups: [group.app.cabio]\n", "        {}\n")
s = s.replace("      properties:\n        {}\n", "      properties: {}\n")
open(".project-phone.yml", "w").write(s)
EOF
rm -f Config/Konsol.entitlements Config/KonsolWidgets.entitlements
xcodegen generate --quiet --spec .project-phone.yml --project .
rm -f .project-phone.yml

open Konsol.xcodeproj
cat <<'MSG'

✓ Hazır. Xcode'da:
  1) Sol üstte Konsol projesi → TARGETS: Konsol → Signing & Capabilities
     Team: kendi Apple ID'n (Personal Team). Aynısını KonsolWidgets için de yap.
  2) iPhone'u kabloyla tak, üstteki cihaz listesinden iPhone'unu seç, ▶
  3) İlk seferde iPhone'da: Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu → Aç (yeniden başlar)
     Sonra Ayarlar → Genel → VPN ve Cihaz Yönetimi → Apple ID'ne güven.
  Not: Ücretsiz hesapta uygulama 7 gün çalışır; sonra yine ▶.
MSG
