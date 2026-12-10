#!/bin/bash
# Actualiza desde GitHub, compila en Release, crea el DMG, lo firma (Sparkle) y lo publica en la web.
# Uso, desde la raíz del repositorio:  ./distribution/release.sh           (compila y publica)
#                                      ./distribution/release.sh --local   (solo compila, no publica)
# Para publicar hace falta el token de publicación: variable ORBITA_RELEASE_TOKEN o archivo ~/.orbita-release-token
# Novedades de la versión (opcional): distribution/novedades.json  ->  {"es":{"added":[],"improved":[],"fixed":[],"removed":[]},"en":{...}}
set -euo pipefail
cd "$(dirname "$0")/.."
URL="https://davidvazguijarro.es/proyectos/orbita/publicar.php"
git pull --ff-only
./distribution/build-release.sh
./distribution/make-dmg.sh
open -R Orbita.dmg
echo

APP="build/Build/Products/Release/Orbita.app/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP")"
SIG=""
if [ -x Vendor/SparkleTools/sign_update ]; then
  OUT="$(Vendor/SparkleTools/sign_update Orbita.dmg 2>/dev/null || true)"
  SIG="$(printf '%s' "$OUT" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
fi
echo "Versión $VERSION (compilación $BUILD)"
[ -n "$SIG" ] && echo "Firma: $SIG" || echo "Aviso: no se pudo firmar. ¿Has ejecutado ./distribution/sparkle-keys.sh?"

[ "${1:-}" = "--local" ] && { echo "Solo local: no se publica."; exit 0; }

TOKEN="${ORBITA_RELEASE_TOKEN:-}"
[ -z "$TOKEN" ] && [ -f "$HOME/.orbita-release-token" ] && TOKEN="$(tr -d '[:space:]' < "$HOME/.orbita-release-token")"
if [ -z "$TOKEN" ]; then
  echo
  echo "No hay token de publicación, así que no se ha subido nada."
  echo "Guárdalo una vez con:  echo 'TU_TOKEN' > ~/.orbita-release-token && chmod 600 ~/.orbita-release-token"
  echo "(es el valor de release_token en orbita-private.php del servidor). Mientras, sube Orbita.dmg y la firma desde el panel de administración."
  exit 0
fi

NOTES=""
[ -f distribution/novedades.json ] && NOTES="$(cat distribution/novedades.json)"
echo
echo "Publicando en la web…"
RESP="$(curl -sS --fail-with-body -m 600 -X POST "$URL" \
  -F "token=$TOKEN" -F "version=$VERSION" -F "build=$BUILD" -F "sig=$SIG" -F "notes=$NOTES" \
  -F "file=@Orbita.dmg")" || { echo "Error al publicar: $RESP"; exit 1; }
echo "$RESP"
echo "Listo: la versión $VERSION ya está publicada y marcada como actual."
