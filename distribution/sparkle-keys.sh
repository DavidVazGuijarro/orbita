#!/bin/bash
# Genera (una sola vez) la clave de firma de las actualizaciones automáticas y escribe la pública en Info.plist.
# La clave PRIVADA queda en el llavero de tu Mac: guárdala también en un gestor de contraseñas (si la pierdes, las apps instaladas ya no podrán actualizarse solas).
set -euo pipefail
cd "$(dirname "$0")/.."
xattr -dr com.apple.quarantine Vendor 2>/dev/null || true
Vendor/SparkleTools/generate_keys
PUB="$(Vendor/SparkleTools/generate_keys -p)"
[ -n "$PUB" ] || { echo "No se obtuvo la clave pública."; exit 1; }
/usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $PUB" Info.plist
echo "Clave pública guardada en Info.plist: $PUB"
echo "Haz commit de Info.plist (git add Info.plist && git commit -m 'Clave pública de actualizaciones' && git push)."
echo "Para guardar la privada como copia de seguridad: Vendor/SparkleTools/generate_keys -x clave-privada.txt  (guárdala fuera del repositorio)."
