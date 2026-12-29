#!/usr/bin/env bash
set -euo pipefail
export_source="$(cd "$(dirname "$0")/../.." && pwd)/tools/civic-kit/palace-bytes.swift"
root="$(cd "${1:?usage: export-palace-bytes.sh PACKAGE_ROOT OUTPUT_BIN}" && pwd)"
cd "$root"
output="$2"
swift --version | head -1 | grep -q 'Swift version 6.4' || { echo 'Swift 6.4 is required' >&2; exit 1; }
swift build --target GamePresentation -Xswiftc -warnings-as-errors
bin="$(swift build --show-bin-path)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
source "$(dirname "$export_source")/../native-glass/build-inputs.sh"
native_glass_sdk_flags
native_glass_build_inputs "$root" "$bin"
swiftc -swift-version 6 -warnings-as-errors "${sdk_flags[@]}" "${includes[@]}" "$export_source" "${objects[@]}" -o "$work/scene-kit-export"
# Linked by hand, it has no resource bundle to find the packs in (decision 2372).
MAP3D_MESHPACK_DIR="$root/Sources/Map3DMeshData/Packs" "$work/scene-kit-export" "$output"

