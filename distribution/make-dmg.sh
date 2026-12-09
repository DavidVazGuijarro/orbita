#!/bin/bash
# Crea Orbita.dmg (canal directo) con fondo que explica, en varios idiomas, que hay que arrastrar la app a Aplicaciones.
# Uso, desde la raíz del repositorio y tras compilar con ORBITA_DIRECT:  ./distribution/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Build/Products/Release/Orbita.app"
VOL="Órbita"
OUT="Orbita.dmg"
[ -d "$APP" ] || { echo "No encuentro $APP. Compila primero con xcodebuild."; exit 1; }

# Si ya hay un volumen "Órbita" montado (p. ej. de una prueba anterior), macOS montaría el nuevo como "Órbita 2"
# y Finder se confundiría de disco. Se expulsan antes.
# (macOS guarda los nombres con otra normalización de Unicode, así que se busca con `mount` en vez de con un glob.)
mount | sed -n 's|^.* on \(/Volumes/.*\) (.*$|\1|p' | grep -i 'rbita' | while IFS= read -r v; do
  echo "Expulsando $v"
  hdiutil detach "$v" >/dev/null 2>&1 || hdiutil detach "$v" -force >/dev/null 2>&1 || true
done || true

WORK="$(mktemp -d)"
MOUNT=""
cleanup() { [ -n "$MOUNT" ] && hdiutil detach "$MOUNT" -force >/dev/null 2>&1; rm -rf "$WORK"; }
trap cleanup EXIT
SRC="$WORK/src"
mkdir -p "$SRC/.background"
cp -R "$APP" "$SRC/Orbita.app"
ln -s /Applications "$SRC/Applications"
# Fondo en alta resolución (Retina) si existe tiffutil; si no, el normal.
if command -v tiffutil >/dev/null 2>&1; then
  tiffutil -cathidpicheck distribution/dmg/background.png distribution/dmg/background@2x.png -out "$SRC/.background/background.tiff"
else
  cp distribution/dmg/background.png "$SRC/.background/background.tiff"
fi

RW="$WORK/rw.dmg"
hdiutil create -srcfolder "$SRC" -volname "$VOL" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
MOUNT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | grep -o '/Volumes/.*' | head -1)"
echo "Montado en $MOUNT"
[ "$MOUNT" = "/Volumes/$VOL" ] || { echo "El volumen no se montó como /Volumes/$VOL (se montó en $MOUNT). Expulsa los volúmenes Órbita y reintenta."; exit 1; }

# Posición de los iconos y fondo (Finder pide permiso de automatización la primera vez).
osascript <<OSA
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set background picture of opts to file ".background:background.tiff"
    set position of item "Orbita.app" of container window to {170, 200}
    set position of item "Applications" of container window to {490, 200}
    update without registering applications
    delay 2
    close
  end tell
end tell
OSA

sync
hdiutil detach "$MOUNT" >/dev/null || { sleep 3; hdiutil detach "$MOUNT" -force >/dev/null; }
MOUNT=""
rm -f "$OUT"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT" >/dev/null
echo "Listo: $OUT"
