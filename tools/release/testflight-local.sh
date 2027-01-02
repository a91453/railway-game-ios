#!/usr/bin/env bash
# Releases the current commit to TestFlight from the owner's Mac, without
# GitHub Actions: internal testing only (testFlightInternalTestingOnly) unless
# --external. The steps and their order follow
# .github/workflows/testflight.yml; see docs/TESTFLIGHT_LOCAL.md for why each
# one differs and what the owner has to press.
#
#   tools/release/testflight-local.sh [--build N] [--carry-map-packs yes|no]
#                                     [--external] [--production-1-0]
#                                     [--brand FILE] [--whats-new FILE]
#                                     [--stale-card] [--archive PATH]
#                                     [--derived-data PATH]
#                                     [--clean-derived-data] [--no-upload]
#                                     [--skip-packs]
#
#   --build N        CFBundleVersion; default: <newest successful
#                    testflight.yml run number>.1, then .1.1, .1.2 for more
#                    Mac releases before the next CI one (CI makes N or N.2
#                    to N.99 and never N.1, so the two never meet)
#   --carry-map-packs yes|no
#                    no (default, as CI's): pack.json only, so the packs come
#                    from App Store Connect; yes: the app carries every map
#                    pack whole (testflight.yml's carry_map_packs)
#   --external       an external-capable build (no testFlightInternalTestingOnly):
#                    after processing it joins every External Testing group
#                    and is submitted to Beta App Review
#   --production-1-0 require iosBundleId in the brand JSON (also enabled
#                    automatically whenever MARKETING_VERSION >= 1.0.0;
#                    decision 2600)
#   --brand FILE     brand JSON to apply (default: GAME_BRAND_FILE if set,
#                    else branding/game-brand.json in the active private assets
#                    checkout listed in docs/ASSET_REPOSITORIES.md)
#   --whats-new FILE What to Test, as written, instead of the merged-PR list
#   --stale-card     release although the app's What's New card is not this
#                    build's (a re-upload of a build already released)
#   --archive PATH   reuse an archive this script already made for --build
#   --derived-data PATH
#                    DerivedData path for xcodebuild archive (default:
#                    $HOME/RailwayTestFlight/SharedDerivedData-<bundle_id> so
#                    consecutive Mac releases reuse compiled Swift modules per
#                    bundle ID without cross-contaminating neutral and
#                    production builds; decisions 2462, 2600)
#   --clean-derived-data
#                    wipe the DerivedData path before archiving (fresh cold build)
#   --no-upload      stop after the IPA check (nothing is sent to Apple)
#   --skip-packs     do not upload map packs (an earlier run already did)
#
# Needs: a clean worktree or checkout at origin/main (for example
# `git worktree add /tmp/wt-release-174 origin/main`; or a branch on it changing
# only docs/ and tools/release/; anything else is refused), Xcode 27 or later, gh
# signed in (for the team ID, the app ID and the last release), the private
# assets checkout beside the main repo for the brand, and an App Store Connect
# API key with the Admin role (App Manager cannot use the cloud-managed
# distribution certificate): ~/.appstoreconnect/private_keys/AuthKey_<id>.p8
# and ~/.appstoreconnect/local-release.env with ASC_KEY_ID, ASC_ISSUER_ID
# and RELEASE_KEYCHAIN_PASSWORD (written on the first run), never in a repo.
#
# Signing uses its own keychain, ~/.appstoreconnect/release.keychain-db,
# made on the first run; Xcode puts the development certificate it creates
# there. While the archive, export and upload run (minutes when the build
# is cached, about 35 when it is not), that keychain is the user's only and
# default keychain: with the login keychain in the list Xcode refuses the
# ad hoc archive CI makes and signs with the login keychain's certificate,
# which a remote session cannot unlock. The keychain list and default are
# put back on exit, also after a failure or Ctrl-C.
#
# Prints no secret and no certificate name. Leaves the working copy as it
# found it (the brand is put back on exit).
set -euo pipefail

orig_pwd="$PWD"
absolute() {
  case "$1" in
    /*) printf '%s' "$1" ;;
    *) printf '%s/%s' "$orig_pwd" "$1" ;;
  esac
}
repo="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo"

build=""
archive=""
derived_data=""
clean_derived_data=false
upload=true
packs=true
carry=no
external=false
production_1_0=false
brand="${GAME_BRAND_FILE:-}"
if [[ -n "$brand" ]]; then
  brand="$(absolute "$brand")"
fi
whats_new_file=""
stale_card=false
while (($#)); do
  case "$1" in
    --build) build="${2:?--build needs a number}"; shift 2 ;;
    --archive) archive="${2:?--archive needs a path}"; shift 2 ;;
    --derived-data) derived_data="${2:?--derived-data needs a path}"; shift 2 ;;
    --clean-derived-data) clean_derived_data=true; shift ;;
    --no-upload) upload=false; shift ;;
    --skip-packs) packs=false; shift ;;
    --carry-map-packs) carry="${2:?--carry-map-packs needs yes or no}"; shift 2 ;;
    --external) external=true; shift ;;
    --production-1-0) production_1_0=true; shift ;;
    --brand) brand="$(absolute "${2:?--brand needs a file}")"; shift 2 ;;
    --stale-card) stale_card=true; shift ;;
    --whats-new) whats_new_file="$(cd "$(dirname "${2:?--whats-new needs a file}")" && pwd)/$(basename "$2")"; shift 2 ;;
    *) echo "usage: $0 [--build N] [--carry-map-packs yes|no] [--external] [--production-1-0] [--brand FILE] [--whats-new FILE] [--stale-card] [--archive PATH] [--derived-data PATH] [--clean-derived-data] [--no-upload] [--skip-packs]" >&2; exit 64 ;;
  esac
done

step() { printf '\n== %s\n' "$1"; }
die() { echo "error: $1" >&2; exit 1; }

[[ "$carry" == yes || "$carry" == no ]] || die "--carry-map-packs takes yes or no, not $carry."
[[ -z "$whats_new_file" || -s "$whats_new_file" ]] || die "$whats_new_file is empty or missing."
# The Mac's last release ({"build", "commit"}): map packs and What to Test
# compare with it when it is newer than CI's (tools/release/local_release.py).
record="$HOME/RailwayTestFlight/last-release.json"
local_release() { python3 -I tools/release/local_release.py "$@" --record "$record"; }

step "Checks"
python3 -I tools/asset-packs/verify_manifests.py
git fetch -q origin main
[[ -z "$(git status --porcelain)" ]] || die "the working copy has changes; release from a clean checkout."
# A commit of main (origin/main or an older one), or a branch on one that
# changes only docs and this script: the app built is that main commit's.
base="$(git merge-base HEAD origin/main)"
extra="$(git diff --name-only "$base" HEAD | grep -vE '^(docs/|tools/release/)' || true)"
[[ -z "$extra" ]] || die "HEAD changes files beyond main's $(git rev-parse --short "$base"): $extra"
major="$(xcodebuild -version | awk 'NR == 1 { split($2, v, "."); print v[1] }')"
((major >= 27)) || die "App Store Connect needs Xcode 27 or later; this is Xcode $major."
team="$(gh variable get APPLE_TEAM_ID --env testflight)"
app_id="$(gh variable get ASC_APP_ID --env testflight)"
repo_slug="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
if [[ -z "$build" ]]; then
  last="$(gh run list --workflow testflight.yml --branch main --status success -L 1 --json number -q '.[0].number')"
  [[ -n "$last" ]] || die "no successful testflight.yml run found; pass --build."
  build="$(local_release next-build --ci-build "$last")"
fi
[[ "$build" =~ ^[1-9][0-9]{0,3}(\.[0-9]{1,2}){0,2}$ ]] || die "build number $build is not N, N.M or N.M.K."
# Decision 415: every release brings its own What's New card (owner,
# 2026-11-28: the card stopped at 148 while 150 to 153 went out). The card
# is in the app, so it is on main before the release: WhatsNewNext/ holds
# no line and the newest entry's id ends in this build's number.
next_lines="$(find Sources/GamePresentation/WhatsNewNext/new Sources/GamePresentation/WhatsNewNext/fixed -name '*.txt' | wc -l | tr -d ' ')"
card="$(grep -m1 -oE 'id: "[^"]+"' Sources/GamePresentation/WhatsNew.swift | sed -e 's/^id: "//' -e 's/"$//')"
if [[ "$stale_card" != true ]]; then
  ((next_lines == 0)) || die "$next_lines lines wait in Sources/GamePresentation/WhatsNewNext/: move them into WhatsNew.entries (tools/whats-new/next.py) in a pull request and merge it first, or pass --stale-card."
  [[ "$card" == *-"$build" || "$card" == *-"${build%%.*}" ]] || die "the newest What's New card is $card, not build $build's: write it (decision 415) and merge it first, or pass --stale-card."
fi
scope=internal
[[ "$external" != true ]] || scope=external
echo "App of main $(git rev-parse --short "$base"), build $build, $scope TestFlight, map packs carried: $carry, Xcode $(xcodebuild -version | head -1)."
carry_args=()
if [[ "$carry" == yes ]]; then carry_args=(CARRY_MAP_PACKS=YES); else carry_args=(CARRY_MAP_PACKS=NO); fi

work="$HOME/RailwayTestFlight/$build"
mkdir -p "$work"
archive="${archive:-$work/RailwayGame.xcarchive}"

env_file="$HOME/.appstoreconnect/local-release.env"
[[ -f "$env_file" ]] || die "$env_file is missing (ASC_KEY_ID, ASC_ISSUER_ID; docs/TESTFLIGHT_LOCAL.md)."
# shellcheck disable=SC1090
source "$env_file"
[[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]] || die "$env_file needs ASC_KEY_ID and ASC_ISSUER_ID."
key="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
[[ -f "$key" ]] || die "$key is missing."
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

keychain="$HOME/.appstoreconnect/release.keychain-db"
saved_default=""
saved_list=()
use_release_keychain() {
  saved_default="$(security default-keychain -d user | sed -e 's/^ *"//' -e 's/"$//')"
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] && saved_list+=("$line")
  done < <(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')
  if [[ ! -f "$keychain" ]]; then
    RELEASE_KEYCHAIN_PASSWORD="$(openssl rand -hex 32)"
    security create-keychain -p "$RELEASE_KEYCHAIN_PASSWORD" "$keychain"
    (umask 077; printf 'RELEASE_KEYCHAIN_PASSWORD=%s\n' "$RELEASE_KEYCHAIN_PASSWORD" >>"$env_file")
  fi
  security unlock-keychain -p "${RELEASE_KEYCHAIN_PASSWORD:?RELEASE_KEYCHAIN_PASSWORD is not in $env_file}" "$keychain"
  security set-keychain-settings -lut 21600 "$keychain"
  security list-keychains -d user -s "$keychain"
  security default-keychain -d user -s "$keychain"
  echo "The release keychain is the only keychain until this script ends."
}
put_back() {
  set +e
  # The checks refused a dirty working copy, so every tracked change is the
  # brand apply_brand.py wrote (whatever files it touches: ja.lproj came
  # later); none of it may ever be committed (GameBrandTests).
  git checkout -q -- .
  if [[ -n "$saved_default" ]]; then
    security list-keychains -d user -s ${saved_list[@]+"${saved_list[@]}"}
    security default-keychain -d user -s "$saved_default"
    security lock-keychain "$keychain"
    echo "Keychain list and default keychain put back."
  fi
}
# Ctrl-C ends the script (the exit puts everything back): it must not go on
# with the neutral name and bundle ID (decision 2555).
trap put_back EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

step "Brand"
if [[ -z "$brand" ]]; then
  # docs/ASSET_REPOSITORIES.md is the one place that names the private
  # repository taking new material, which holds the brand's master copy
  # (decision 842; mirrors tools/release/android-aab-local.sh).
  # shellcheck disable=SC2016 # the backquotes are the table's
  assets_name="$(sed -nE 's#^\| `[^/`]+/([^`]+)` \| \*\*收新素材\*\*.*#\1#p' docs/ASSET_REPOSITORIES.md | head -n 1)"
  [[ -n "$assets_name" ]] || die "docs/ASSET_REPOSITORIES.md names no repository taking new material; set GAME_BRAND_FILE or pass --brand."
  # The main checkout's parent first, then ~/Developer, and the worktree's own
  # parent last: a worktree under /tmp must not pick up a stray assets copy
  # beside it in /tmp before the one beside the main repo.
  brand_parents=()
  common_git_dir="$(git -C "$repo" rev-parse --git-common-dir 2>/dev/null || true)"
  if [[ -n "$common_git_dir" ]]; then
    common_git_abs="$(cd "$repo" && cd "$common_git_dir" && pwd)"
    brand_parents+=("$(dirname "$(dirname "$common_git_abs")")")
  fi
  brand_parents+=("$HOME/Developer" "$(dirname "$repo")")
  for parent in "${brand_parents[@]}"; do
    if [[ -f "$parent/$assets_name/branding/game-brand.json" ]]; then
      brand="$parent/$assets_name/branding/game-brand.json"
      break
    fi
  done
fi
[[ -f "$brand" ]] || die "no branding/game-brand.json found in the active private assets checkout listed in docs/ASSET_REPOSITORIES.md; set GAME_BRAND_FILE or pass --brand."

marketing_version="$(sed -nE 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"?([0-9]+(\.[0-9]+)*)"?[[:space:]]*$/\1/p' RailwayGameApp/project.yml | head -n 1)"
[[ -n "$marketing_version" ]] || die "cannot read MARKETING_VERSION from RailwayGameApp/project.yml."
require_ios_bundle_id="$production_1_0"
if python3 -I - "$marketing_version" <<'PY'
import sys
parts = [int(p) for p in sys.argv[1].split(".")]
while len(parts) < 3:
    parts.append(0)
sys.exit(0 if tuple(parts[:3]) >= (1, 0, 0) else 1)
PY
then
  require_ios_bundle_id=true
fi
if [[ "$require_ios_bundle_id" == true ]]; then
  python3 -I - "$brand" <<'PY' || die "production 1.0 release (MARKETING_VERSION $marketing_version / --production-1-0) requires iosBundleId in the brand JSON (tools/brand/README.md)."
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
value = data.get("iosBundleId")
sys.exit(0 if isinstance(value, str) and value.strip() else 1)
PY
fi

python3 -I tools/brand/apply_brand.py "$brand" >/dev/null
echo "Applied the brand from $(dirname "$(dirname "$brand")")."

target_bundle_id="$(sed -nE 's/^[[:space:]]*PRODUCT_BUNDLE_IDENTIFIER:[[:space:]]*([^[:space:]]+)[[:space:]]*$/\1/p' RailwayGameApp/project.yml | head -n 1)"
[[ "$target_bundle_id" =~ ^[A-Za-z0-9.-]+$ ]] || die "cannot read PRODUCT_BUNDLE_IDENTIFIER from RailwayGameApp/project.yml."
if [[ -z "$derived_data" ]]; then
  derived_data="$HOME/RailwayTestFlight/SharedDerivedData-$target_bundle_id"
fi

use_release_keychain

if [[ ! -d "$archive" ]]; then
  step "Release build settings guard (no DEBUG/QA_HARNESS/TEST_SWITCHES)"
  .github/scripts/testflight-check-release-flags.sh --project RailwayGameApp/RailwayGame.xcodeproj
  if [[ "$clean_derived_data" == true ]]; then
    rm -rf "$derived_data"
  fi
  mkdir -p "$derived_data"
  step "Archive (DerivedData: $derived_data)"
  archive_started="$(date +%s)"
  # testflight-archive.sh's "automatic" mode: development signing with the
  # API key, the certificate in the release keychain. -quiet keeps identity
  # names out of the log.
  xcodebuild archive \
    -project RailwayGameApp/RailwayGame.xcodeproj -scheme RailwayGame \
    -configuration Release -destination "generic/platform=iOS" \
    -archivePath "$archive" -derivedDataPath "$derived_data" \
    -disableAutomaticPackageResolution -quiet "${auth[@]}" \
    CODE_SIGN_STYLE=Automatic "DEVELOPMENT_TEAM=$team" ${carry_args[@]+"${carry_args[@]}"} \
    "CURRENT_PROJECT_VERSION=$build" >"$work/archive.log" 2>&1 || {
    grep -E 'error:|errSec' "$work/archive.log" | sort -u | head -20 >&2
    die "the archive failed (log: $work/archive.log)."
  }
  archive_elapsed="$(( $(date +%s) - archive_started ))"
  printf 'Archive finished in %dm %02ds.\n' "$((archive_elapsed / 60))" "$((archive_elapsed % 60))"
fi
archived="$archive/Info.plist"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleIdentifier' "$archived")"
version="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$archived")"
archived_build="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$archived")"
[[ "$archived_build" == "$build" ]] || die "the archive is build $archived_build, not $build."
# The brand may set the bundle ID (iosBundleId, decision 2555), so the IPA check
# below takes the archive's; an archive made under another ID stops here.
grep -qF "PRODUCT_BUNDLE_IDENTIFIER = $bundle_id;" RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj ||
  die "the archive's bundle ID is not the one this release builds; archive again without --archive, or with another --build."

step "Archive binary guard (no DEBUG/QA_HARNESS/TEST_SWITCHES)"
.github/scripts/testflight-check-release-flags.sh --project RailwayGameApp/RailwayGame.xcodeproj --archive "$archive"

write_options() {
  cat >"$2" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>$1</string>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
	<key>method</key>
	<string>app-store-connect</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>$team</string>
$internal_entry
	<key>uploadSymbols</key>
	<true/>
</dict>
</plist>
PLIST
}
internal_entry=""
[[ "$external" == true ]] || internal_entry="	<key>testFlightInternalTestingOnly</key>
	<true/>"
write_options export "$work/ExportOptions.plist"
write_options upload "$work/UploadOptions.plist"

step "Export the IPA (distribution signing, cloud-managed)"
rm -rf "$work/export"
.github/scripts/testflight-retry.sh "Export" xcodebuild -quiet -exportArchive \
  -archivePath "$archive" -exportPath "$work/export" \
  -exportOptionsPlist "$work/ExportOptions.plist" "${auth[@]}"

step "Check the IPA"
shopt -s nullglob
ipas=("$work/export"/*.ipa)
((${#ipas[@]} == 1)) || die "expected one IPA in $work/export, found ${#ipas[@]}."
EXPECTED_BUNDLE_ID="$bundle_id" EXPECTED_VERSION="$version" EXPECTED_BUILD="$build" \
  EXPECTED_TEAM_ID="$team" .github/scripts/testflight-verify-ipa.sh "${ipas[0]}"

if [[ "$upload" != true ]]; then
  echo "Stopped before uploading (--no-upload). Archive: $archive"
  exit 0
fi

step "Map packs that changed since the last release (CI's or this Mac's)"
changed=""
[[ "$packs" == true ]] || echo "Skipped (--skip-packs)."
[[ "$packs" != true ]] || changed="$(GITHUB_TOKEN="$(gh auth token)" GITHUB_REPOSITORY="$repo_slug" GITHUB_RUN_ID=0 \
  local_release packs)"
if [[ -n "$changed" ]]; then
  # shellcheck disable=SC2086 # one ID a word
  tools/asset-packs/package.sh "$work/asset-packs" $changed
  for id in $changed; do
    xcrun altool --upload-asset-pack "$work/asset-packs/$id.aar" \
      --apple-id "$app_id" --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID"
    echo "Uploaded a new version of $id."
  done
else
  echo "No map pack changed."
fi

step "Upload the build ($scope TestFlight)"
rm -rf "$work/upload"
.github/scripts/testflight-retry.sh "Upload" xcodebuild -quiet -exportArchive \
  -archivePath "$archive" -exportPath "$work/upload" \
  -exportOptionsPlist "$work/UploadOptions.plist" "${auth[@]}"

echo "Uploaded $version ($build) for $scope TestFlight testing, the app of main $(git rev-parse --short "$base")."
# What to Test compares with the release before this one, so it is written
# before this one is recorded.
GITHUB_TOKEN="$(gh auth token)" GITHUB_REPOSITORY="$repo_slug" GITHUB_RUN_ID=0 \
  local_release whats-new >"$work/whats-new.txt" || true
# Run from a docs/tools branch on origin/main: leave its own commits out.
while IFS= read -r subject; do
  grep -vxF -- "- $subject" "$work/whats-new.txt" >"$work/whats-new.tmp" || true
  mv "$work/whats-new.tmp" "$work/whats-new.txt"
done < <(git log --format=%s "$base"..HEAD)
if [[ -n "$whats_new_file" ]]; then
  cp "$whats_new_file" "$work/whats-new.txt"
fi
local_release record --build "$build" --commit "$(git rev-parse "$base")"
put_back
saved_default=""

# testflight.yml's processing job: wait for App Store Connect, then fill What
# to Test with the pull requests merged since the last CI release.
step "Wait for App Store Connect processing, fill What to Test"
ASC_KEY_ID="$ASC_KEY_ID" ASC_ISSUER_ID="$ASC_ISSUER_ID" ASC_PRIVATE_KEY="$(cat "$key")" \
  ASC_APP_ID="$app_id" BUILD_NUMBER="$build" APP_VERSION="$version" \
  GITHUB_STEP_SUMMARY="$work/processing-summary.md" \
  python3 -I .github/scripts/testflight-processing.py --whats-new "$work/whats-new.txt"

if [[ "$external" == true ]]; then
  step "External Testing groups and Beta App Review"
  external_status=0
  ASC_KEY_ID="$ASC_KEY_ID" ASC_ISSUER_ID="$ASC_ISSUER_ID" ASC_KEY_PATH="$key" ASC_APP_ID="$app_id" \
    local_release external --build "$build" --version "$version" || external_status=$?
  # A new map pack version needs its own review before external testers get
  # it, submitted after the build's (Apple's order).
  if [[ -n "$changed" ]]; then
    step "Map packs for external testing"
    ASC_KEY_ID="$ASC_KEY_ID" ASC_ISSUER_ID="$ASC_ISSUER_ID" ASC_KEY_PATH="$key" ASC_APP_ID="$app_id" \
      local_release pack-review --packs "$changed"
  fi
  ((external_status == 0)) || exit "$external_status"
fi

step "Cleanup"
rm -rf "$work/DerivedData" "$work/export" "$work/upload" "$work/asset-packs"
python3 -I - "$HOME/RailwayTestFlight" <<'PY'
import pathlib, shutil, sys

root = pathlib.Path(sys.argv[1])
if not root.is_dir():
    sys.exit(0)

def parse_build(name):
    parts = name.split(".")
    if parts and all(p.isdigit() for p in parts):
        return tuple(int(p) for p in parts)
    return None

all_builds = []
for entry in root.iterdir():
    if not entry.is_dir():
        continue
    key = parse_build(entry.name)
    if key is not None:
        all_builds.append((key, entry))

all_builds.sort(key=lambda item: item[0], reverse=True)
keep_builds = all_builds[:3]
evict_builds = all_builds[3:]
kept_names = {entry.name for _, entry in keep_builds}
evicted_names = {entry.name for _, entry in evict_builds}
oldest_kept_key = keep_builds[-1][0] if len(keep_builds) >= 3 else None

# Newest 2 builds keep full RailwayGame.xcarchive; the 3rd build keeps dSYMs/,
# archive-Info.plist and text logs and prunes RailwayGame.xcarchive.
for _, entry in keep_builds[2:]:
    arc = entry / "RailwayGame.xcarchive"
    if not arc.is_dir():
        continue
    dsyms_src = arc / "dSYMs"
    dsyms_dst = entry / "dSYMs"
    info_src = arc / "Info.plist"
    if info_src.is_file() and not (entry / "archive-Info.plist").exists():
        shutil.copy2(info_src, entry / "archive-Info.plist")
    if dsyms_src.is_dir() and not dsyms_dst.exists():
        shutil.move(str(dsyms_src), str(dsyms_dst))
    if dsyms_dst.is_dir() or not dsyms_src.exists():
        shutil.rmtree(arc)
        print(f"Pruned archive in build {entry.name} (kept dSYMs and logs).")

# 4th oldest build and beyond: delete the whole build directory.
for _, entry in evict_builds:
    shutil.rmtree(entry)
    print(f"Removed old build directory {entry.name} (retaining newest 3 builds).")

# Also remove top-level <build>-*.log, <build>-input, and whats-new-<build>.txt
# belonging to evicted or older-than-3rd builds (never touching last-release.json
# or any file for the newest 3 builds / newer pre-staged builds).
def stale_build_of(name):
    if name.endswith(".log") and "-" in name:
        prefix = name.split("-", 1)[0]
        return parse_build(prefix), prefix
    if name.endswith("-input"):
        prefix = name[: -len("-input")]
        return parse_build(prefix), prefix
    if name.startswith("whats-new-") and name.endswith(".txt"):
        prefix = name[len("whats-new-") : -len(".txt")]
        return parse_build(prefix), prefix
    return None, None

for entry in sorted(root.iterdir(), key=lambda p: p.name):
    if entry.name == "last-release.json":
        continue
    key, label = stale_build_of(entry.name)
    if key is not None and label not in kept_names and (
        label in evicted_names or (oldest_kept_key is not None and key < oldest_kept_key)
    ):
        if entry.is_dir() and not entry.is_symlink():
            shutil.rmtree(entry)
        else:
            entry.unlink()
        print(f"Removed old release artifact {entry.name}.")
PY

echo
echo "https://appstoreconnect.apple.com/apps/$app_id/testflight/ios"
echo "Release metadata & kept dSYMs/archives (newest 3 builds retained: 2 full .xcarchive + 3rd dSYMs/logs): $work"
