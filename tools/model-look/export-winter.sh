#!/usr/bin/env bash
# tools/model-look: the winter event's looks as .m3dmodel files for shoot.mjs.
#   export-winter.sh lights OUTPUT_DIRECTORY [before]
#     every kind of station building and the kit's exits with the lights hung on them
#   export-winter.sh options OUTPUT_DIRECTORY [ROUND [VARIANT,VARIANT...]]
#     decision 806: nine trains plain and in each decoration option, by day and night, for shoot-livery.mjs;
#     `3 plain,opening` for the opening livery (decision 2173)
#   export-winter.sh livery OUTPUT_DIRECTORY [MODEL_NAME...]
#     prints each running car's snowed roof faces and decoration triangles (decision 806); writes the named cars plain and in the Christmas livery
set -euo pipefail
cd "$(dirname "$0")/../.."
kind="${1:?usage: export-winter.sh lights|livery|options OUTPUT_DIRECTORY ...}"; out="${2:?usage: export-winter.sh lights|livery|options OUTPUT_DIRECTORY ...}"; shift 2
swift build >&2
bin="$(swift build --show-bin-path)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
if [[ -d "$bin/GamePresentation.build" ]]; then
  includes=(-I "$bin/Modules"); objects=("$bin"/{GamePresentation,GameCore,Map3DTrackLayout,Map3DMeshData}.build/*.swift.o)
else
  includes=(-I "$bin"); objects=("$bin"/{GamePresentation,GameCore,Map3DTrackLayout,Map3DMeshData}.o)
fi
swiftc -swift-version 6 -use-ld=lld "${includes[@]}" "tools/model-look/export-winter-$kind.swift" "${objects[@]}" -o "$tmp/export"
# Linked by hand, it has no resource bundle to find the mesh packs in (decision 2374).
MAP3D_MESHPACK_DIR="$PWD/Sources/Map3DMeshData/Packs" "$tmp/export" "$out" "$@"
