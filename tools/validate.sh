#!/usr/bin/env bash
# mod_info consistency (integer version, uid = prefix + vN, author) for every mod.
set -euo pipefail
cd "$(dirname "$0")/.."
check() { # folder uid-prefix
  local F="mod/$1/mod_info.lua" V
  V=$(sed -n 's/^version = \([0-9]*\)$/\1/p' "$F")
  [ -n "$V" ] || { echo "$1: no integer version"; exit 1; }
  grep -Eq "^uid = \"$2$V\"$" "$F" || { echo "$1: uid != $2$V"; exit 1; }
  grep -q 'author = "Wafèlmolt"' "$F" || { echo "$1: author != Wafèlmolt"; exit 1; }
  echo "$1 v$V"
}
check WAFL_SupplyNetwork 5b7d42a6-5719-wafl-40f7-9ec1e5dev
check WAFL_SupplyNetworkDLAICompat df5e623b-21be-wafl-4795-8a343f79v
check WAFL_EvolvingCapDLAICompat b5f55c03-b3d0-wafl-a98d-b93d386d4v
