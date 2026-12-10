#!/bin/bash
# Actualiza desde GitHub, compila en Release, crea el DMG y calcula su firma de actualización automática (Sparkle).
# Uso, desde la raíz del repositorio:  ./distribution/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
git pull --ff-only
./distribution/build-release.sh
./distribution/make-dmg.sh
open -R Orbita.dmg
echo
if [ -x Vendor/SparkleTools/sign_update ]; then
  echo "Firma para el panel (Versiones > Firma). Si es la primera vez, antes ejecuta ./distribution/sparkle-keys.sh"
  Vendor/SparkleTools/sign_update Orbita.dmg || echo "No se pudo firmar: ¿has generado la clave con ./distribution/sparkle-keys.sh?"
fi
