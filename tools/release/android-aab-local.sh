#!/usr/bin/env bash
# Builds the signed Google Play bundle (AAB) on the owner's Mac. The bundle
# carries the released game's name and application ID, and this repository's
# Actions artifacts are public, so it is never made or uploaded there
# (decision 2551). GitHub Actions makes only the neutral parts:
# android-release-aab.yml with parts_only on. The steps and their order
# follow that workflow's bundle-release job.
#
#   tools/release/android-aab-local.sh (--run-id N | --parts-dir DIR)
#       --version-name X.Y.Z --version-code N --keystore FILE
#       [--alias NAME] [--out-dir DIR] [--brand FILE]
#
#   --run-id N       the android-release-aab.yml run whose parts to download
#                    (GitHub keeps the native libraries for 3 days)
#   --parts-dir DIR  parts already downloaded with `gh run download N`: DIR holds
#                    android-release-native-debug-symbols/ and
#                    android-release-regional-3d-packs/
#   --version-name   versionName, for example 0.9.0
#   --version-code   versionCode, 2 or more and above any upload before
#   --keystore FILE  the upload key, kept outside this repository
#   --alias NAME     the key's alias (default: upload)
#   --out-dir DIR    default: $HOME/RailwayAndroidRelease/<versionCode>
#   --brand FILE     default: branding/game-brand.json of the private assets
#                    checkout beside the main repo, in ~/Developer or beside
#                    this checkout
#
# Needs: a clean checkout of the commit the parts were built from (or one with
# the same Sources/), JDK 17 or later, the Android SDK with NDK 30.0.16248370,
# and gh signed in for --run-id.
#
# The passwords come from ANDROID_KEYSTORE_PASSWORD and ANDROID_KEY_PASSWORD,
# or are asked for without being shown. They reach keytool and Gradle as
# environment variables only, never a command line, a file or the output.
#
# On exit, also after a failure or Ctrl-C, the working copy is put back: the
# brand, the native libraries, the staged packs and the downloads are removed.
# Nothing is uploaded: the owner gives the bundle to Play Console.
set -euo pipefail
set +x # never trace a password

store_password="${ANDROID_KEYSTORE_PASSWORD:-}"
key_password="${ANDROID_KEY_PASSWORD:-}"
# Only the commands that sign get them back.
unset ANDROID_KEYSTORE_PATH ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD

ndk_version=30.0.16248370
symbols_name=android-release-native-debug-symbols
packs_name=android-release-regional-3d-packs

step() { printf '\n== %s\n' "$1"; }
die() { echo "error: $1" >&2; exit 1; }
usage() {
  echo "usage: $0 (--run-id N | --parts-dir DIR) --version-name X.Y.Z --version-code N --keystore FILE [--alias NAME] [--out-dir DIR] [--brand FILE]" >&2
  exit 64
}
# Echo goes off before the prompt shows: `read -s` alone turns it off after,
# and would show a password pasted at once. put_back turns it on again.
ask_hidden() {
  stty -echo
  read -r -s -p "$1" answer
  stty echo
  echo
}
# Paths are given from where the script was started, not from the repository.
absolute() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac; }

run_id=""
parts_dir=""
version_name=""
version_code=""
keystore=""
key_alias=upload
out_dir=""
brand=""
while (($#)); do
  (($# >= 2)) && [[ -n "$2" ]] || usage
  case "$1" in
    --run-id) run_id="$2" ;;
    --parts-dir) parts_dir="$(absolute "$2")" ;;
    --version-name) version_name="$2" ;;
    --version-code) version_code="$2" ;;
    --keystore) keystore="$(absolute "$2")" ;;
    --alias) key_alias="$2" ;;
    --out-dir) out_dir="$(absolute "$2")" ;;
    --brand) brand="$(absolute "$2")" ;;
    *) usage ;;
  esac
  shift 2
done
[[ -n "$version_name" && -n "$version_code" && -n "$keystore" ]] || usage
[[ -n "$run_id" || -n "$parts_dir" ]] || usage
[[ -z "$run_id" || -z "$parts_dir" ]] || usage

repo="$(cd "$(dirname "$0")/../.." && pwd -P)"
cd "$repo"
jni_libs="$repo/Android/app/src/main/jniLibs"
bundle_dir="$repo/Android/app/build/outputs/bundle/release"

step "Checks"
[[ -z "$(git status --porcelain)" ]] || die "the working copy has changes; release from a clean checkout."
[[ ! -e "$jni_libs" ]] || die "Android/app/src/main/jniLibs exists (git ignores it); move it away first, for this script removes that folder when it ends."
[[ -z "$run_id" || "$run_id" =~ ^[0-9]+$ ]] || die "--run-id takes a run's number."
# The same limits as the workflow's (decision 1986).
if ! [[ "$version_code" =~ ^[1-9][0-9]{0,9}$ ]] || ((version_code < 2 || version_code > 2100000000)); then
  die "--version-code must be a whole number from 2 to 2100000000."
fi
[[ "$version_name" =~ ^[0-9A-Za-z][0-9A-Za-z._+-]{0,49}$ ]] \
  || die "--version-name may hold only letters, digits and . _ + - (at most 50)."
[[ -f "$keystore" && -r "$keystore" ]] || die "--keystore names no readable file."

if [[ ! -x "${JAVA_HOME:-}/bin/jarsigner" ]]; then
  JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
fi
[[ -x "$JAVA_HOME/bin/jarsigner" ]] || die "no JDK: set JAVA_HOME, or brew install openjdk@21."
ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
[[ -d "$ANDROID_HOME" ]] || die "no Android SDK: set ANDROID_HOME."
[[ -x "$ANDROID_HOME/ndk/$ndk_version/ndk-build" ]] || die "NDK $ndk_version is missing: sdkmanager --install \"ndk;$ndk_version\"."
export JAVA_HOME ANDROID_HOME

out_dir="${out_dir:-$HOME/RailwayAndroidRelease/$version_code}"
mkdir -p "$out_dir"
out_dir="$(cd "$out_dir" && pwd -P)"
case "$out_dir/" in
  "$repo"/*) die "--out-dir is inside this public repository's checkout; choose a folder outside it." ;;
esac
[[ ! -e "$out_dir/app-release.aab" ]] || die "$out_dir already holds an app-release.aab; move it away or give another --out-dir."

if [[ -z "$brand" ]]; then
  # docs/ASSET_REPOSITORIES.md is the one place that names the private
  # repository taking new material, which holds the brand's master copy.
  # shellcheck disable=SC2016 # the backquotes are the table's
  assets_name="$(sed -nE 's#^\| `[^/`]+/([^`]+)` \| \*\*收新素材\*\*.*#\1#p' docs/ASSET_REPOSITORIES.md)"
  [[ -n "$assets_name" ]] || die "docs/ASSET_REPOSITORIES.md names no repository taking new material; give --brand."
  # As testflight-local.sh: beside the main checkout first, this one's own
  # parent last, so that a worktree under /tmp picks up no stray copy there.
  main_checkout="$(dirname "$(cd "$(git rev-parse --git-common-dir)" && pwd)")"
  for parent in "$(dirname "$main_checkout")" "$HOME/Developer" "$(dirname "$repo")"; do
    if [[ -f "$parent/$assets_name/branding/game-brand.json" ]]; then
      brand="$parent/$assets_name/branding/game-brand.json"
      break
    fi
  done
fi
[[ -f "$brand" ]] || die "no branding/game-brand.json found in the private assets checkout; give --brand."
# Google Play never lets the application ID change after the first upload, so
# a signed bundle is not made with the neutral one by oversight.
python3 -I - "$brand" <<'PY' || die "the brand has no androidApplicationId (tools/brand/README.md); add it before making a bundle for Google Play."
import json, sys
sys.exit(0 if json.load(open(sys.argv[1], encoding="utf-8")).get("androidApplicationId") else 1)
PY

if [[ -n "$run_id" ]]; then
  # Libraries of another GameCore would load and then misbehave.
  parts_commit="$(gh run view "$run_id" --json headSha -q .headSha)"
  git cat-file -e "$parts_commit^{commit}" 2>/dev/null || git fetch -q origin "$parts_commit"
  git diff --quiet "$parts_commit" HEAD -- Sources Package.swift Package.resolved tools/android-probe/build-jnilibs.sh \
    || die "run $run_id built commit ${parts_commit:0:9}, whose Sources/ are not this checkout's; check out that commit or start a new parts_only run."
fi
echo "Commit $(git rev-parse --short HEAD), versionName $version_name, versionCode $version_code."

scratch=""
put_back() {
  local status=$?
  trap '' INT TERM HUP
  set +e
  [[ ! -t 0 ]] || stty echo
  unset store_password key_password answer
  cd "$repo" || exit 1
  # The checks refused a dirty working copy, so every tracked change is the
  # brand; none of it may ever be committed.
  git checkout -q -- .
  rm -rf "$jni_libs" "$bundle_dir"
  python3 -I tools/android-probe/stage-pad-packs.py --clean --android-dir Android >/dev/null
  [[ -z "$scratch" ]] || rm -rf "$scratch"
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "error: the working copy is not clean; look at git status and commit nothing from it." >&2
    status=1
  else
    echo "Working copy put back."
  fi
  exit "$status"
}
trap put_back EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
scratch="$(mktemp -d)"

step "Neutral parts"
if [[ -n "$run_id" ]]; then
  parts_dir="$scratch/parts"
  for name in "$symbols_name" "$packs_name"; do
    gh run download "$run_id" -n "$name" -D "$parts_dir/$name" \
      || die "run $run_id has no $name to download (kept 3 days); start a new parts_only run."
  done
fi
symbols="$parts_dir/$symbols_name"
packs="$parts_dir/$packs_name"
# Decision 2605: release AAB ships arm64-v8a only (tolerates older parts dirs that also carry x86_64).
[[ -f "$symbols/arm64-v8a/libGameCoreC.so" ]] || die "$symbols_name has no arm64-v8a/libGameCoreC.so."
[[ -d "$packs" ]] || die "the parts have no $packs_name."
# Unstripped: AGP strips them and writes their symbol tables into the bundle.
mkdir -p "$jni_libs"
cp -R "$symbols/arm64-v8a" "$jni_libs/"

step "Brand"
python3 -I tools/brand/apply_brand.py "$brand"

step "Play Asset Delivery packs"
python3 -I tools/android-probe/stage-pad-packs.py --scene3d-dir "$packs" \
  --mappacks-dir RailwayGameApp/Resources/MapPacks --android-dir Android

step "Upload key"
if [[ -z "$store_password" ]]; then
  [[ -t 0 ]] || die "ANDROID_KEYSTORE_PASSWORD is not set and there is no terminal to ask on."
  ask_hidden "Keystore password: "
  store_password="$answer"
  [[ -n "$store_password" ]] || die "no keystore password given."
fi
if [[ -z "$key_password" && -t 0 ]]; then
  ask_hidden "Key password (Return if it is the same): "
  key_password="$answer"
fi
key_password="${key_password:-$store_password}"
# A wrong password or alias is known now, not after the build.
ANDROID_KEYSTORE_PASSWORD="$store_password" "$JAVA_HOME/bin/keytool" -list -keystore "$keystore" \
  -alias "$key_alias" -storepass:env ANDROID_KEYSTORE_PASSWORD >/dev/null 2>&1 \
  || die "the keystore does not open with this password, or has no alias $key_alias."
echo "The keystore opens and has the alias."

step "Build the release bundle"
rm -rf "$bundle_dir"
# 6 GB, not gradle.properties' 3: with a Mac's many cores the release build
# runs out of memory in 3 (the workflow's runner has 4 cores).
(
  cd Android
  ANDROID_KEYSTORE_PATH="$keystore" ANDROID_KEYSTORE_PASSWORD="$store_password" \
    ANDROID_KEY_ALIAS="$key_alias" ANDROID_KEY_PASSWORD="$key_password" \
    ./gradlew --no-daemon "-Dorg.gradle.jvmargs=-Xmx6g -Dfile.encoding=UTF-8" \
    :app:verifyReleaseMergedManifestPermissions :app:bundleRelease \
    "-PandroidVersionCode=$version_code" "-PandroidVersionName=$version_name" "-PandroidNdkVersion=$ndk_version"
)
unset store_password key_password answer

step "Check the bundle"
aab="$bundle_dir/app-release.aab"
python3 -I tools/android-probe/check-apk-16kb.py --require-debug-symbols "$aab"
python3 -I tools/android-probe/check-aab-size.py "$aab"
# jarsigner says "jar is unsigned" and still exits 0: read what it says.
"$JAVA_HOME/bin/jarsigner" -verify "$aab" >"$scratch/jarsigner.txt" 2>&1 || true
grep -q '^jar verified' "$scratch/jarsigner.txt" || die "jarsigner does not verify the bundle."
echo "jar verified."

step "Output"
# arm64-v8a/ at the zip's root, as Play Console takes it (decision 2605).
(cd "$symbols" && zip -qr "$scratch/native-debug-symbols-unstripped.zip" arm64-v8a)
cp "$scratch/native-debug-symbols-unstripped.zip" "$aab" "$out_dir/"
for file in app-release.aab native-debug-symbols-unstripped.zip; do
  printf '%s  %s\n' "$(du -h "$out_dir/$file" | cut -f1)" "$out_dir/$file"
done
echo "versionName $version_name, versionCode $version_code: permissions, 16 KB pages, debug symbols, size and signature checked."
echo "Never attach these files to this repository (artifact, release, issue or pull request)."
