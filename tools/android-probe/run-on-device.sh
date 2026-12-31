#!/usr/bin/env bash
# Decision 1103 (Android Spike 1). Runs the package's tests, cross-compiled
# for Android, on a connected emulator or rooted device, at the same absolute
# paths as on the host, so #filePath finds the fixtures.
#
# usage: tools/android-probe/run-on-device.sh TEST_BINARY LIB_DIR FILTER...
#   TEST_BINARY  a cross-compiled test runner (GameCoreTests-test-runner);
#                the .so files beside it go along
#   LIB_DIR      a directory of the shared libraries it needs: the Swift
#                SDK's runtime (swift-resources/usr/lib/swift-<arch>/android/
#                *.so, XCTest among them) and the NDK's libc++_shared.so
#   FILTER       XCTest filters, e.g. GameCoreTests.GoldenScenarioTests
#
# Needs `adb` on PATH and a device where `adb root` works (an emulator's
# google_apis image). Copies the tracked files tests read (not the app's
# Resources, the web pages or the docs) and the binary into the chroot.
set -euo pipefail
binary="${1:?usage: run-on-device.sh TEST_BINARY LIB_DIR FILTER...}"
libdir="${2:?usage: run-on-device.sh TEST_BINARY LIB_DIR FILTER...}"
shift 2
[[ $# -gt 0 ]] || { echo "give at least one test filter" >&2; exit 2; }

checkout="$(git rev-parse --show-toplevel)"
# Where the binaries were built, when that is not this checkout (CI builds in
# a container at /__w/..., runs on the host); the chroot mirrors this path.
root="${HOST_ROOT:-$checkout}"
here="$(cd "$(dirname "$0")" && pwd)"
chroot_root=/data/local/tmp/hostroot

adb root >/dev/null
adb wait-for-device
adb push "$here/mkroot.sh" /data/local/tmp/mkroot.sh >/dev/null
adb shell sh /data/local/tmp/mkroot.sh "$root"

# The fixtures and sources the tests read, at their host paths.
# Exclude unpacked CI build artifacts (android-probe.tar, android-libs/) so the
# tarball pushed to the emulator's /data/local/tmp stays small (~170 MB) even
# after GamePresentationTests splits into two test-runner binaries (Decision 1967).
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$checkout" && { git ls-files; git ls-files --others --exclude-standard; } \
  | grep -v -E '^(RailwayGameApp/|Web/|docs/|website/|\.github/|android-libs/|android-probe\.tar$)' \
  | COPYFILE_DISABLE=1 tar -cf "$work/tree.tar" -T -)
adb push "$work/tree.tar" /data/local/tmp/tree.tar >/dev/null
# COPYFILE_DISABLE keeps macOS tar from adding ._ files the fixture tests
# would read as fixtures; the tree is replaced whole each run.
adb shell "rm -rf $chroot_root$root && mkdir -p $chroot_root$root && cd $chroot_root$root && tar -xf /data/local/tmp/tree.tar && rm /data/local/tmp/tree.tar"

hostbin="$(cd "$(dirname "$binary")" && pwd)"
bindir="$root/${hostbin#"$checkout"/}"
adb shell mkdir -p "$chroot_root$bindir"
adb push "$binary" "$hostbin"/*.so "$libdir"/*.so "$chroot_root$bindir/" >/dev/null

# Decision 2436: SwiftPM target resource bundles (e.g.
# RailwayGame_Map3DMeshData.bundle on Android / *.resources on Linux for M3MP
# packs read via Bundle.module) sit beside the test runner. Send them as one
# tarball rather than hundreds of individual `adb push` calls.
shopt -s nullglob
resource_bundles=("$hostbin"/*.bundle "$hostbin"/*.resources)
shopt -u nullglob
if (( ${#resource_bundles[@]} > 0 )); then
  resource_names=()
  for bundle in "${resource_bundles[@]}"; do
    resource_names+=("$(basename "$bundle")")
  done
  COPYFILE_DISABLE=1 tar -C "$hostbin" -cf "$work/resources.tar" "${resource_names[@]}"
  adb push "$work/resources.tar" /data/local/tmp/resources.tar >/dev/null
  adb shell "cd $chroot_root$bindir && tar -xf /data/local/tmp/resources.tar && rm /data/local/tmp/resources.tar"
fi

name="$(basename "$binary")"
status=0
for filter in "$@"; do
  echo "=== $filter"
  adb shell "chroot $chroot_root /system/bin/sh -c 'cd $root && LD_LIBRARY_PATH=$bindir $bindir/$name $filter'" || status=1
done
exit $status
