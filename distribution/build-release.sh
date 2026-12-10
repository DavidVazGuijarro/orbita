#!/bin/bash
# Compila Órbita (canal directo, ORBITA_DIRECT) en Release en build/Build/Products/Release/Orbita.app
# Uso, desde la raíz del repositorio:  ./distribution/build-release.sh   y después   ./distribution/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build
xcodebuild -project Orbita.xcodeproj -scheme Orbita -configuration Release -derivedDataPath build \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) ORBITA_DIRECT' build | tail -n 5
[ -d build/Build/Products/Release/Orbita.app ] && echo "Compilado: build/Build/Products/Release/Orbita.app"
