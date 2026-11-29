#!/bin/bash
# Gerçek iPhone'a kabloyla kurulum için projeyi üretir.
# CarPlay yetkisi Apple onaylayana kadar çıkarılır (onaydan sonra: ./phone.sh carplay).
# App Group (widget verisi) ücretli hesapta çalışır; ücretsiz hesapta: ./phone.sh free
# Kullanım: ./phone.sh [free|carplay]   → sonra Xcode'da iPhone'u seç, ▶
# Simülatöre geri dönmek için: ./run.sh
set -euo pipefail
cd "$(dirname "$0")"
MODE="${1:-paid}"

git pull --ff-only || true
command -v xcodegen >/dev/null || brew install xcodegen

# Takım kimliği bir kez sorulur, .team dosyasında saklanır (git'e girmez).
if [ ! -s .team ]; then
  echo "Team ID gerekli: developer.apple.com/account → Membership details → Team ID (10 karakter)"
  read -r -p "Team ID: " TEAM
  echo "$TEAM" > .team
fi
TEAM=$(tr -d '[:space:]' < .team)

echo "▸ iPhone projesi üretiliyor (mod: $MODE, takım: $TEAM)"
MODE="$MODE" TEAM="$TEAM" python3 - <<'EOF'
import os
mode, team = os.environ["MODE"], os.environ["TEAM"]
s = open("project.yml").read()
if mode != "carplay":
    s = s.replace("        com.apple.developer.carplay-maps: true\n", "")
if mode == "free":
    s = s.replace("        com.apple.security.application-groups: [group.app.cabio]\n", "        {}\n")
    s = s.replace("      properties:\n        {}\n", "      properties: {}\n")
s = s.replace('DEVELOPMENT_TEAM: ""', f'DEVELOPMENT_TEAM: "{team}"')
open(".project-phone.yml", "w").write(s)
EOF
rm -f Config/Konsol.entitlements Config/KonsolWidgets.entitlements
xcodegen generate --quiet --spec .project-phone.yml --project .
rm -f .project-phone.yml

open Konsol.xcodeproj
cat <<'MSG'

✓ Hazır. Xcode'da:
  1) iPhone'u kabloyla tak; üstteki cihaz listesinden iPhone'unu seç, ▶
     (Signing hatası çıkarsa: Konsol ve KonsolWidgets → Signing & Capabilities →
      "Automatically manage signing" açık, Team seçili olsun.)
  2) İlk seferde iPhone'da: Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu → Aç (yeniden başlar)
MSG
