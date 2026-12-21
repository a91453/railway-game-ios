#!/bin/sh
# Builds GameCore's C interface for the Android app (decision 1117) and puts
# it, with the Swift runtime libraries it needs and the NDK's libc++, into
# Android/app/src/main/jniLibs/<abi>/, stripped.
#
#   tools/android-probe/build-jnilibs.sh [arm64-v8a] [x86_64]     (default: both)
#
# Needs: SWIFT (the swift of the 6.4.4 toolchain; default `swift`),
# SWIFT_ANDROID_BUNDLE (the installed swift-6.4.4-RELEASE_android.artifactbundle;
# found under ~/Library/org.swift.swiftpm or ~/.swiftpm when not given), and
# ANDROID_NDK_HOME (NDK r30).
#
# Decision 1739: SYMBOLS_DIR (default: unset, nothing kept) keeps each library
# as built, before it is stripped, in $SYMBOLS_DIR/<abi>/, for a release's
# native debug symbols. A relative SYMBOLS_DIR is from the repository's root.
set -eu

cd "$(dirname "$0")/../.."
SWIFT="${SWIFT:-swift}"
API=33
[ $# -gt 0 ] || set -- arm64-v8a x86_64

if [ -z "${SWIFT_ANDROID_BUNDLE:-}" ]; then
    SWIFT_ANDROID_BUNDLE="$(find "$HOME/Library/org.swift.swiftpm" "$HOME/.swiftpm" "$HOME/.config/swiftpm" /root/.swiftpm \
        -maxdepth 4 -type d -name 'swift-*-RELEASE_android.artifactbundle' 2>/dev/null | head -1)"
fi
[ -d "$SWIFT_ANDROID_BUNDLE" ] || { echo "Swift SDK for Android not found; set SWIFT_ANDROID_BUNDLE" >&2; exit 1; }
[ -d "${ANDROID_NDK_HOME:-}" ] || { echo "set ANDROID_NDK_HOME to NDK r30" >&2; exit 1; }
prebuilt="$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*)"
readelf="$prebuilt/bin/llvm-readelf"
strip="$prebuilt/bin/llvm-strip"

for abi in "$@"; do
    case "$abi" in
        arm64-v8a) arch=aarch64 ;;
        x86_64) arch=x86_64 ;;
        *) echo "unknown ABI $abi (arm64-v8a, x86_64)" >&2; exit 1 ;;
    esac
    "$SWIFT" build --swift-sdk "$arch-unknown-linux-android$API" --product GameCoreC -c release
    products=".build/out/Products/Release-android-$arch"
    runtime="$SWIFT_ANDROID_BUNDLE/swift-android/swift-resources/usr/lib/swift-$arch/android"
    ndk="$prebuilt/sysroot/usr/lib/$arch-linux-android"
    out="Android/app/src/main/jniLibs/$abi"
    rm -rf "$out"
    mkdir -p "$out"
    if [ -n "${SYMBOLS_DIR:-}" ]; then
        rm -rf "$SYMBOLS_DIR/$abi"
        mkdir -p "$SYMBOLS_DIR/$abi"
    fi

    # The library and every library it needs, and theirs: the system's own
    # (libc, libm, libdl, liblog, libandroid) are found nowhere here and stay out.
    queue="libGameCoreC.so"
    while [ -n "$queue" ]; do
        name="${queue%% *}"
        queue="${queue#"$name"}"; queue="${queue# }"
        [ -e "$out/$name" ] && continue
        for folder in "$products" "$runtime" "$ndk"; do
            if [ -f "$folder/$name" ]; then
                cp "$folder/$name" "$out/$name"
                [ -z "${SYMBOLS_DIR:-}" ] || cp "$folder/$name" "$SYMBOLS_DIR/$abi/$name"
                "$strip" --strip-unneeded "$out/$name"
                needed="$("$readelf" -d "$out/$name" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | tr '\n' ' ')"
                queue="${queue:+$queue }$needed"; queue="${queue% }"
                break
            fi
        done
    done
    [ -f "$out/libGameCoreC.so" ] || { echo "libGameCoreC.so was not built in $products" >&2; exit 1; }

    # Android 15's 16 KB pages: every loadable segment aligned to a power of
    # two of 16 KB or more (0x4000, or 0x10000 should the toolchain move to
    # 64 KB); 4 KB stops the build (decision 1704).
    for file in "$out"/*.so; do
        aligns="$("$readelf" -lW "$file" | awk '$1 == "LOAD" { print $NF }')"
        [ -n "$aligns" ] || { echo "$file has no loadable segment" >&2; exit 1; }
        for align in $aligns; do
            case "$align" in 0x[0-9a-fA-F]*) ;; *) echo "$file: unreadable alignment $align" >&2; exit 1 ;; esac
            value=$((align))
            if [ "$value" -lt 16384 ] || [ $((value & (value - 1))) -ne 0 ]; then
                echo "$file is not aligned to 16 KB pages (a LOAD aligned to $align)" >&2; exit 1
            fi
        done
    done
    echo "$abi:"
    ls -l "$out" | awk 'NR > 1 { printf "  %9d  %s\n", $5, $NF; total += $5 } END { printf "  %9d  in all\n", total }'
    if [ -n "${SYMBOLS_DIR:-}" ]; then
        echo "  unstripped: $(ls "$SYMBOLS_DIR/$abi" | wc -l | tr -d ' ') libraries kept in $SYMBOLS_DIR/$abi"
    fi
done
