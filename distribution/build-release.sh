#!/bin/bash
# Compila Órbita (canal directo, ORBITA_DIRECT) en Release en build/Build/Products/Release/Orbita.app
# Uso, desde la raíz del repositorio:  ./distribution/build-release.sh   y después   ./distribution/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build
# Versión y compilación opcionales (las pone release.sh): ORBITA_VERSION=1.0.1 ORBITA_BUILD=2
EXTRA=()
[ -n "${ORBITA_VERSION:-}" ] && EXTRA+=("MARKETING_VERSION=$ORBITA_VERSION")
[ -n "${ORBITA_BUILD:-}" ] && EXTRA+=("CURRENT_PROJECT_VERSION=$ORBITA_BUILD")
xcodebuild -project Orbita.xcodeproj -scheme Orbita -configuration Release -derivedDataPath build \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) ORBITA_DIRECT' ${EXTRA[@]+"${EXTRA[@]}"} build | tail -n 5
[ -d build/Build/Products/Release/Orbita.app ] && echo "Compilado: build/Build/Products/Release/Orbita.app"
