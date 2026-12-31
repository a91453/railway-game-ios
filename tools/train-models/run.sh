#!/bin/sh
# Build the exporter against the package and run it (Linux or macOS, Swift 6.4):
#   tools/train-models/run.sh OUT [export.swift arguments...]
# e.g. tools/train-models/run.sh /tmp/after --tag after
#      tools/train-models/run.sh /tmp/x --lock tools/train-models/hashes.lock.json   (write the lock)
# `@testable import` needs the debug build, so this builds debug.
set -eu
repo="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo"
swift --version | head -1 | grep -q "Swift version 6.4" || exit 1
swift build --target GamePresentation -Xswiftc -warnings-as-errors -j 4 >&2
bin="$(swift build --show-bin-path)"
out="$1"; shift
# Generic formation definitions are consumed after the Swift unit export.
# --assembly taipei610 remains a legacy compatibility path; new vehicles use
# --assembly-spec FILE without adding a vehicle-specific Swift branch.
assembly_spec=""
previous=""
for argument in "$@"; do
  if [ "$previous" = "--assembly-spec" ]; then assembly_spec="$argument"; fi
  previous="$argument"
done
if [ "$previous" = "--assembly-spec" ]; then echo 'missing --assembly-spec file' >&2; exit 2; fi
mkdir -p "$out"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Linked by hand, the exporter has no resource bundle to find the mesh packs in (decision 2374).
export MAP3D_MESHPACK_DIR="$PWD/Sources/Map3DMeshData/Packs"
if [ -d "$bin/GamePresentation.build" ]; then
  swiftc -swift-version 6 -warnings-as-errors -I "$bin/Modules" tools/train-models/export.swift "$bin"/GamePresentation.build/*.swift.o "$bin"/GameCore.build/*.swift.o "$bin"/Map3DTrackLayout.build/*.swift.o "$bin"/Map3DMeshData.build/*.swift.o "$bin"/GameText.build/*.swift.o "$bin"/Map3DKit.build/*.swift.o -o "$work/export"
else
  set -- "$out" "$@"
  # Swift 6.4's integrated build backend uses Objects-normal modules.
  # Its .swiftmodule is in Objects-normal/<arch>/Modules on some
  # toolchains and straight in Objects-normal/<arch> on others (the Mac's
  # Swift 6.4.2); the objects are in Objects-normal/<arch> either way.
  modules="$(find .build/out/Intermediates.noindex -path '*/GamePresentation-t.build/Objects-normal/*/GamePresentation.swiftmodule' | head -1)"
  objects="${modules%/GamePresentation.swiftmodule}"; objects="${objects%/Modules}"
  coremodules="$(find .build/out/Intermediates.noindex -path '*/GameCore-t.build/Objects-normal/*/GameCore.swiftmodule' | head -1)"
  coreobjects="${coremodules%/GameCore.swiftmodule}"; coreobjects="${coreobjects%/Modules}"
  # Decision 1366 moved track layout types to Map3DTrackLayout.
  layoutmodules="$(find .build/out/Intermediates.noindex -path '*/Map3DTrackLayout-t.build/Objects-normal/*/Map3DTrackLayout.swiftmodule' | head -1)"
  layoutobjects="${layoutmodules%/Map3DTrackLayout.swiftmodule}"; layoutobjects="${layoutobjects%/Modules}"
  # Decision 1220 moved the encoded meshes to their own target,
  # Map3DMeshData, which GamePresentation imports (decision 1274: the
  # exporter did not link without it).
  meshmodules="$(find .build/out/Intermediates.noindex -path '*/Map3DMeshData-t.build/Objects-normal/*/Map3DMeshData.swiftmodule' | head -1)"
  meshobjects="${meshmodules%/Map3DMeshData.swiftmodule}"; meshobjects="${meshobjects%/Modules}"
  # Decisions 2483 and 2508: the translations and the 3D base files are
  # targets of their own, GameText and Map3DKit.
  textmodules="$(find .build/out/Intermediates.noindex -path '*/GameText-t.build/Objects-normal/*/GameText.swiftmodule' | head -1)"
  textobjects="${textmodules%/GameText.swiftmodule}"; textobjects="${textobjects%/Modules}"
  kitmodules="$(find .build/out/Intermediates.noindex -path '*/Map3DKit-t.build/Objects-normal/*/Map3DKit.swiftmodule' | head -1)"
  kitobjects="${kitmodules%/Map3DKit.swiftmodule}"; kitobjects="${kitobjects%/Modules}"
  extra="$(find "$objects/Modules" "$coreobjects/Modules" "$layoutobjects/Modules" "$meshobjects/Modules" "$textobjects/Modules" "$kitobjects/Modules" -name '*.o' 2>/dev/null || true)"
  # shellcheck disable=SC2086
  swiftc -swift-version 6 -warnings-as-errors -I "$objects" -I "$objects/Modules" -I "$coreobjects" -I "$coreobjects/Modules" \
    -I "$layoutobjects" -I "$layoutobjects/Modules" -I "$meshobjects" -I "$meshobjects/Modules" \
    -I "$textobjects" -I "$textobjects/Modules" -I "$kitobjects" -I "$kitobjects/Modules" \
    tools/train-models/export.swift "$objects"/*.o "$coreobjects"/*.o "$layoutobjects"/*.o "$meshobjects"/*.o "$textobjects"/*.o "$kitobjects"/*.o $extra -o "$work/export"
  "$work/export" "$@"
  if [ -n "$assembly_spec" ]; then node tools/train-models/assemble.mjs "$out" "$assembly_spec"; fi
  exit
fi
"$work/export" "$out" "$@"
if [ -n "$assembly_spec" ]; then node tools/train-models/assemble.mjs "$out" "$assembly_spec"; fi
