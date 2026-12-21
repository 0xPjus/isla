#!/bin/bash
# Packs the app from build.sh into build/Isla.dmg. Needs dmgbuild (pip install dmgbuild).
set -euo pipefail
cd "$(dirname "$0")/.."
rm -f "build/Isla.dmg"
dmgbuild -s Scripts/dmg/settings.py "Isla" "build/Isla.dmg"
(cd build && shasum -a 256 "Isla.dmg" > "Isla.dmg.sha256")
