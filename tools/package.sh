#!/usr/bin/env bash
# One zip per mod in dist/. Usage: tools/package.sh [release]  (default: SNAPSHOT.aaaammjj+SHA)
set -euo pipefail
cd "$(dirname "$0")/.."
SUFFIX=""
if [ "${1:-}" != "release" ]; then
  SUFFIX="-SNAPSHOT.$(date -u +%Y%m%d)+${PKG_SHA:-$(git rev-parse --short HEAD)}"
fi
rm -rf dist; mkdir -p dist
for M in WAFL_SupplyNetwork WAFL_SupplyNetworkDLAICompat WAFL_EvolvingCapDLAICompat; do
  V=$(sed -n 's/^version = \([0-9]*\)$/\1/p' "mod/$M/mod_info.lua")
  N="${M}_v$V$SUFFIX"
  mkdir -p "dist/$N"; cp -r "mod/$M" "dist/$N/"; cp README.md "dist/$N/README.md"
  (cd dist && zip -qr "$N.zip" "$N")
  echo "dist/$N.zip"
done
