#!/bin/bash
# Actualiza desde GitHub, pregunta la versión, compila en Release, crea el DMG, lo firma (Sparkle) y lo publica en la web.
# Uso, desde la raíz del repositorio:  ./distribution/release.sh           (pregunta la versión, compila y publica)
#                                      ./distribution/release.sh --local   (solo compila con la versión del proyecto, no publica)
# Para publicar hace falta el token de publicación: variable ORBITA_RELEASE_TOKEN o archivo ~/.orbita-release-token
# Novedades de la versión (opcional): distribution/novedades.json  ->  {"es":{"added":[],"improved":[],"fixed":[],"removed":[]},"en":{...}}
set -euo pipefail
cd "$(dirname "$0")/.."
URL="https://davidvazguijarro.es/proyectos/orbita/publicar.php"
LOCAL=0; [ "${1:-}" = "--local" ] && LOCAL=1

TOKEN="${ORBITA_RELEASE_TOKEN:-}"
[ -z "$TOKEN" ] && [ -f "$HOME/.orbita-release-token" ] && TOKEN="$(tr -d '[:space:]' < "$HOME/.orbita-release-token")"

git pull --ff-only

# ---- Versión ----
if [ "$LOCAL" = "0" ] && [ -n "$TOKEN" ]; then
  STATE="$(curl -sS -m 30 -X POST "$URL" -F "token=$TOKEN" -F "accion=estado" || true)"
  CUR_V="$(printf '%s' "$STATE" | sed -n 's/.*"mas_alta":{"version":"\([^"]*\)","build":\([0-9]*\)}.*/\1/p')"
  CUR_B="$(printf '%s' "$STATE" | sed -n 's/.*"mas_alta":{"version":"\([^"]*\)","build":\([0-9]*\)}.*/\2/p')"
  if ! printf '%s' "$STATE" | grep -q '"ok":true'; then
    echo "No se pudo consultar la versión publicada: $STATE"; exit 1
  fi
  if [ -z "$CUR_V" ]; then
    echo "Todavía no hay ninguna versión publicada."
    read -r -p "Versión que vas a publicar (por ejemplo 1.0): " NEW_V
    NEW_B=1
  else
    echo "Versión publicada actualmente: $CUR_V (compilación $CUR_B)"
    read -r -p "Versión nueva (mayor que $CUR_V; si repites $CUR_V la sustituyes): " NEW_V
    [[ "$NEW_V" =~ ^[0-9]{1,3}\.[0-9]{1,3}(\.[0-9]{1,3})?$ ]] || { echo "Formato no válido. Usa por ejemplo 1.0.1"; exit 1; }
    if [ "$NEW_V" = "$CUR_V" ]; then
      read -r -p "La $CUR_V ya está publicada. ¿Quieres SUSTITUIR su DMG por esta compilación? (s/N): " OK
      [[ "$OK" =~ ^[sSyY]$ ]] || { echo "Cancelado. No se ha hecho nada."; exit 1; }
    else
      HIGHEST="$(printf '%s\n%s\n' "$CUR_V" "$NEW_V" | sort -V | tail -n 1)"
      if [ "$HIGHEST" != "$NEW_V" ]; then
        echo "Error: la $NEW_V es inferior a la $CUR_V ya publicada. No se puede publicar una versión más baja."
        exit 1
      fi
    fi
    if [ "$NEW_V" = "$CUR_V" ]; then
      read -r -p "Compilación [Intro = mantener la $CUR_B]: " ASK_B
      NEW_B="${ASK_B:-$CUR_B}"
      [[ "$NEW_B" =~ ^[0-9]{1,6}$ ]] && [ "$NEW_B" -ge 1 ] || { echo "La compilación debe ser un número."; exit 1; }
      if [ "$NEW_B" -ne "$CUR_B" ]; then echo "Se cambiará la compilación de $CUR_B a $NEW_B."; fi
    else
      read -r -p "Compilación [Intro = $((CUR_B + 1))]: " ASK_B
      NEW_B="${ASK_B:-$((CUR_B + 1))}"
      [[ "$NEW_B" =~ ^[0-9]{1,6}$ ]] || { echo "La compilación debe ser un número."; exit 1; }
      if [ "$NEW_B" -le "$CUR_B" ]; then
        echo "Error: la compilación debe ser mayor que la $CUR_B de la versión publicada (Sparkle la usa para saber qué es más nuevo)."
        exit 1
      fi
    fi
  fi
  [[ "$NEW_V" =~ ^[0-9]{1,3}\.[0-9]{1,3}(\.[0-9]{1,3})?$ ]] || { echo "Formato de versión no válido."; exit 1; }
  export ORBITA_VERSION="$NEW_V" ORBITA_BUILD="$NEW_B"
  echo "Se compilará la versión $NEW_V (compilación $NEW_B)."
fi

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

[ "$LOCAL" = "1" ] && { echo "Solo local: no se publica."; exit 0; }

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
echo "Listo: la versión $VERSION ya está publicada."
