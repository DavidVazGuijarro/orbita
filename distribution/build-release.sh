#!/bin/bash
# Compila Órbita (canal directo, ORBITA_DIRECT) en Release en build/Build/Products/Release/Orbita.app
# Uso, desde la raíz del repositorio:  ./distribution/build-release.sh   y después   ./distribution/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."
# Se borra todo salvo la memoria de la barra de progreso
mkdir -p build && find build -mindepth 1 -maxdepth 1 ! -name .pasos -exec rm -rf {} +
# Versión y compilación opcionales (las pone release.sh): ORBITA_VERSION=1.0.1 ORBITA_BUILD=2
EXTRA=()
[ -n "${ORBITA_VERSION:-}" ] && EXTRA+=("MARKETING_VERSION=$ORBITA_VERSION")
[ -n "${ORBITA_BUILD:-}" ] && EXTRA+=("CURRENT_PROJECT_VERSION=$ORBITA_BUILD")
./distribution/xcodebuild-barra.sh -project Orbita.xcodeproj -scheme Orbita -configuration Release -derivedDataPath build \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) ORBITA_DIRECT' ${EXTRA[@]+"${EXTRA[@]}"} build
[ -d build/Build/Products/Release/Orbita.app ] && echo "Compilado: build/Build/Products/Release/Orbita.app"
