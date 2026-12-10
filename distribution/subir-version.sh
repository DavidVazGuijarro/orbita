#!/bin/bash
# Cambia el número de versión del proyecto y sube en 1 la compilación (Sparkle compara la compilación para saber qué es más nuevo).
# Uso, desde la raíz del repositorio:  ./distribution/subir-version.sh 1.0.1
set -euo pipefail
cd "$(dirname "$0")/.."
NEW="${1:-}"
[[ "$NEW" =~ ^[0-9]{1,3}\.[0-9]{1,3}(\.[0-9]{1,3})?$ ]] || { echo "Uso: $0 X.Y.Z   (por ejemplo 1.0.1)"; exit 1; }
P="Orbita.xcodeproj/project.pbxproj"
CUR="$(grep -m1 'CURRENT_PROJECT_VERSION' "$P" | sed 's/[^0-9]//g')"
BUILD=$((CUR + 1))
sed -i '' -E "s/(MARKETING_VERSION = )[^;]+;/\1$NEW;/; s/(CURRENT_PROJECT_VERSION = )[^;]+;/\1$BUILD;/" "$P"
echo "Versión $NEW, compilación $BUILD."
echo "Ahora: ./distribution/release.sh"
