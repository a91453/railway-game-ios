#!/usr/bin/env bash
# Sourced by both standalone checkers. SwiftBuild can emit a .swiftmodule
# directory and does not promise a particular package's intermediate name.
# Every target GamePresentation is built from is listed: importing it needs
# each one's module and linking each one's objects (Map3DMeshData since
# decision 1220 moved the mesh data out of GamePresentation; Map3DTrackLayout
# since decision 1366 split out the track layout target; GameText since
# decision 2483, Map3DKit since decision 2508).
native_glass_sdk_flags() {
 sdk_flags=()
 if [[ "$(uname -s)" == Darwin ]]; then
  sdk_flags=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target "$(uname -m)-apple-macosx14.0")
 fi
}

native_glass_build_inputs() {
 local build_root="$1" bin_path="$2" component module module_dir target found
 includes=(); objects=()
 # What is linked by hand has no resource bundle to find the mesh packs in (decision 2374).
 export MAP3D_MESHPACK_DIR="$build_root/Sources/Map3DMeshData/Packs"
 if [[ -d "$bin_path/GamePresentation.build" ]]; then
  includes=(-I "$bin_path/Modules")
  objects=("$bin_path"/GamePresentation.build/*.swift.o "$bin_path"/GameCore.build/*.swift.o "$bin_path"/Map3DTrackLayout.build/*.swift.o "$bin_path"/Map3DMeshData.build/*.swift.o "$bin_path"/GameText.build/*.swift.o "$bin_path"/Map3DKit.build/*.swift.o)
 else
  for component in GameCore Map3DTrackLayout Map3DMeshData GameText Map3DKit GamePresentation; do
   found=false
   while IFS= read -r -d '' module; do
    module_dir="${module%/$component.swiftmodule}"
    target="${module_dir%/Modules}"
    if [[ -e "$module" ]]; then
     includes+=(-I "$module_dir")
     objects+=("$target"/*.o)
     if [[ "$module_dir" != "$target" ]]; then objects+=("$module_dir"/*.o); fi
     found=true; break
    fi
   done < <(find "$build_root/.build" -path "*/Objects-normal/*/$component.swiftmodule" -print0)
   "$found" || { echo "Missing $component build in $build_root/.build" >&2; find "$build_root/.build" -name "$component.swiftmodule" -print >&2; return 1; }
  done
 fi
 [[ ${#objects[@]} -gt 0 ]] || { echo 'Missing native object files' >&2; return 1; }
}
