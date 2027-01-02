#!/usr/bin/env bash
# Checks that an exported IPA is the App Store distribution build this
# release expects, before it is uploaded. Reports every problem at once and
# exits non-zero if there is any.
#
# Prints only yes/no answers and version facts, never a certificate name:
# certificate names carry the account holder's name, and this repository's
# Actions logs are public.
#
# Usage: testflight-verify-ipa.sh [--no-extension] [--require-extension] <path/to/App.ipa>
#   --no-extension      opt out of MapPackDownloader.appex checks (legacy tests)
#   --require-extension enforce extension and capability checks even on synthetic
#                       FAKETEAM01 neutral fixtures
# Inputs (environment): EXPECTED_BUNDLE_ID, EXPECTED_VERSION, EXPECTED_BUILD,
# EXPECTED_TEAM_ID; GITHUB_STEP_SUMMARY (optional). macOS tools: unzip,
# codesign, security, PlistBuddy (PLISTBUDDY overrides its path for tests),
# python3.
set -euo pipefail

no_extension=false
require_extension=false
ipa=""
while (($#)); do
  case "$1" in
    --no-extension) no_extension=true; shift ;;
    --require-extension) require_extension=true; shift ;;
    -h|--help)
      echo "usage: $0 [--no-extension] [--require-extension] <path/to/App.ipa>" >&2
      exit 0
      ;;
    -*)
      echo "usage: $0 [--no-extension] [--require-extension] <path/to/App.ipa>" >&2
      exit 64
      ;;
    *)
      if [[ -n "$ipa" ]]; then
        echo "usage: $0 [--no-extension] [--require-extension] <path/to/App.ipa>" >&2
        exit 64
      fi
      ipa="$1"
      shift
      ;;
  esac
done
[[ -n "$ipa" ]] || { echo "usage: $0 [--no-extension] [--require-extension] <path/to/App.ipa>" >&2; exit 64; }

bundle_id="${EXPECTED_BUNDLE_ID:?EXPECTED_BUNDLE_ID is not set}"
version="${EXPECTED_VERSION:?EXPECTED_VERSION is not set}"
build="${EXPECTED_BUILD:?EXPECTED_BUILD is not set}"
team="${EXPECTED_TEAM_ID:?EXPECTED_TEAM_ID is not set}"
plistbuddy="${PLISTBUDDY:-/usr/libexec/PlistBuddy}"

failures=0
fail() {
  echo "::error title=IPA check::$1"
  failures=$((failures + 1))
}
# value <key path> <plist>: prints the value, or "(missing)".
value() {
  "$plistbuddy" -c "Print :$1" "$2" 2>/dev/null || echo "(missing)"
}
yes_no() { if "$@"; then echo yes; else echo no; fi; }

unpacked="$(mktemp -d "${TMPDIR:-/tmp}/ipa-check.XXXXXX")"
trap 'rm -rf "$unpacked"' EXIT

if ! unzip -q "$ipa" -d "$unpacked" 2>/dev/null; then
  fail "The IPA is not a readable zip archive."
  exit 1
fi
shopt -s nullglob
apps=("$unpacked"/Payload/*.app)
if [[ ${#apps[@]} -ne 1 ]]; then
  fail "Expected exactly one app in Payload/, found ${#apps[@]}."
  exit 1
fi
app="${apps[0]}"
info="$app/Info.plist"

# --- Structure --------------------------------------------------------------
structure_ok=true
executable="$(value CFBundleExecutable "$info")"
for part in "$executable" Assets.car _CodeSignature/CodeResources embedded.mobileprovision; do
  if [[ ! -e "$app/$part" ]]; then
    fail "The app has no $part."
    structure_ok=false
  fi
done

# --- Release-only build flags (Decision 1799) -------------------------------
test_code=no
if [[ -f "$app/$executable" ]]; then
  if LC_ALL=C grep -aFq -- "RailwayGame Debug-only launch argument" "$app/$executable"; then
    fail "The exported IPA binary contains the Debug-only launch argument marker (DEBUG)."
    test_code=yes
  fi
  if LC_ALL=C grep -aFq -- "RailwayGame QA-harness command runner" "$app/$executable"; then
    fail "The exported IPA binary contains the QA-harness command runner marker (QA_HARNESS)."
    test_code=yes
  fi
  if LC_ALL=C grep -aFq -- "RailwayGame TEST_SWITCHES build enabled" "$app/$executable"; then
    fail "The exported IPA binary contains the TEST_SWITCHES test-build marker (TEST_SWITCHES)."
    test_code=yes
  fi
fi

# --- Identity and version ---------------------------------------------------
actual_bundle_id="$(value CFBundleIdentifier "$info")"
actual_version="$(value CFBundleShortVersionString "$info")"
actual_build="$(value CFBundleVersion "$info")"
[[ "$actual_bundle_id" == "$bundle_id" ]] ||
  fail "The bundle identifier is $actual_bundle_id, not $bundle_id."
[[ "$actual_version" == "$version" ]] ||
  fail "The version is $actual_version, not $version."
[[ "$actual_build" == "$build" ]] ||
  fail "The build number is $actual_build, not $build."

# --- Signature --------------------------------------------------------------
if ! codesign --verify --strict "$app" 2>/dev/null; then
  fail "The app's code signature does not verify."
fi
signature="$(codesign --display --verbose=2 "$app" 2>&1 || true)"
leaf="$(sed -n 's/^Authority=//p' <<<"$signature" | head -n 1)"
case "$leaf" in
  "Apple Distribution:"* | "iPhone Distribution:"*) distribution=yes ;;
  "Apple Development:"* | "iPhone Developer:"*)
    distribution=no
    fail "The app is signed with a development certificate, not a distribution one."
    ;;
  *)
    distribution=no
    if grep -q '^Signature=adhoc' <<<"$signature"; then
      fail "The app is signed ad hoc, not with a distribution certificate."
    else
      fail "The app is not signed with a distribution certificate."
    fi
    ;;
esac

app_identifier="$team.$bundle_id"
entitlements="$unpacked/entitlements.plist"
codesign --display --entitlements - --xml "$app" >"$entitlements" 2>/dev/null || true
[[ "$(value application-identifier "$entitlements")" == "$app_identifier" ]] ||
  fail "The signed application identifier is not <Team ID>.$bundle_id for the expected team."
[[ "$(value com.apple.developer.team-identifier "$entitlements")" == "$team" ]] ||
  fail "The signed team identifier is not the expected team."
[[ "$(value get-task-allow "$entitlements")" != "true" ]] ||
  fail "The app is signed with get-task-allow (debugging), which App Store builds must not have."

# --- Provisioning profile ---------------------------------------------------
profile="$unpacked/profile.plist"
profile_ok=no
if [[ -e "$app/embedded.mobileprovision" ]] &&
  security cms -D -i "$app/embedded.mobileprovision" >"$profile" 2>/dev/null; then
  profile_ok=yes
  if [[ "$(value TeamIdentifier:0 "$profile")" != "$team" ]]; then
    fail "The provisioning profile belongs to another team."
    profile_ok=no
  fi
  if [[ "$(value Entitlements:application-identifier "$profile")" != "$app_identifier" ]]; then
    fail "The provisioning profile is not for $bundle_id."
    profile_ok=no
  fi
  if [[ "$(value Entitlements:get-task-allow "$profile")" != "false" ]]; then
    fail "The provisioning profile allows debugging; it is a development profile."
    profile_ok=no
  fi
  if [[ "$(value ProvisionedDevices "$profile")" != "(missing)" ]]; then
    fail "The provisioning profile lists devices; it is a development or ad hoc profile."
    profile_ok=no
  fi
  if [[ "$(value ProvisionsAllDevices "$profile")" != "(missing)" ]]; then
    fail "The provisioning profile provisions all devices; it is an enterprise profile."
    profile_ok=no
  fi
elif [[ -e "$app/embedded.mobileprovision" ]]; then
  fail "The embedded provisioning profile cannot be read."
fi

# --- Extension, App Group, iCloud container and save UTI (Decision 2600) ----
appex="$app/Extensions/MapPackDownloader.appex"
expected_group="group.$bundle_id"
expected_icloud="iCloud.$bundle_id"
expected_uti="$bundle_id.save"
expected_ext_bundle_id="$bundle_id.MapPackDownloader"
expected_ext_app_id="$team.$expected_ext_bundle_id"

app_group_ent="$(value com.apple.security.application-groups:0 "$entitlements")"
info_ba_group="$(value BAAppGroupID "$info")"
app_icloud_container="$(value com.apple.developer.icloud-container-identifiers:0 "$entitlements")"
app_ubiquity_container="$(value com.apple.developer.ubiquity-container-identifiers:0 "$entitlements")"
info_save_uti="$(value UTExportedTypeDeclarations:0:UTTypeIdentifier "$info")"

# Legacy minimal synthetic fixtures in testflight-selftest-macos.sh use team
# FAKETEAM01 and the neutral bundle ID without Info.plist capabilities,
# entitlements or an embedded extension. Real releases never use FAKETEAM01,
# and branded 1.0 builds never use the neutral bundle ID, so they always run
# the full hard gate.
legacy_minimal_fixture=false
if [[ "$require_extension" != true && "$no_extension" != true \
  && "$team" == "FAKETEAM01" && "$bundle_id" == "io.github.a91453.RailwayGame" \
  && ! -d "$appex" \
  && "$info_ba_group" == "(missing)" \
  && "$(value BAHasManagedAssetPacks "$info")" == "(missing)" \
  && "$info_save_uti" == "(missing)" \
  && "$app_group_ent" == "(missing)" \
  && "$app_icloud_container" == "(missing)" \
  && "$app_ubiquity_container" == "(missing)" ]]; then
  legacy_minimal_fixture=true
fi

ext_summary="no"
app_group_aligned="no"
icloud_uti_aligned="no"

if [[ "$legacy_minimal_fixture" == true ]]; then
  ext_summary="no (legacy minimal fixture)"
  app_group_aligned="skipped (legacy minimal fixture)"
  icloud_uti_aligned="skipped (legacy minimal fixture)"
else
  icloud_uti_ok=true
  if [[ "$app_icloud_container" != "$expected_icloud" ]]; then
    fail "The signed iCloud container identifier is $app_icloud_container, not $expected_icloud."
    icloud_uti_ok=false
  fi
  if [[ "$app_ubiquity_container" != "$expected_icloud" ]]; then
    fail "The signed iCloud ubiquity container identifier is $app_ubiquity_container, not $expected_icloud."
    icloud_uti_ok=false
  fi
  if [[ "$info_save_uti" != "$expected_uti" ]]; then
    fail "The exported save UTI (UTExportedTypeDeclarations[0].UTTypeIdentifier) is $info_save_uti, not $expected_uti."
    icloud_uti_ok=false
  fi
  if [[ "$icloud_uti_ok" == true ]]; then
    icloud_uti_aligned="yes"
  fi

  app_group_ok=true
  if [[ "$app_group_ent" != "$expected_group" ]]; then
    fail "The app's signed App Group is $app_group_ent, not $expected_group."
    app_group_ok=false
  fi
  if [[ "$info_ba_group" != "$expected_group" ]]; then
    fail "The app Info.plist BAAppGroupID is $info_ba_group, not $expected_group."
    app_group_ok=false
  fi

  if [[ "$no_extension" == true ]]; then
    ext_summary="skipped (--no-extension)"
    if [[ "$app_group_ok" == true ]]; then
      app_group_aligned="yes (app + Info.plist; --no-extension)"
    fi
  elif [[ ! -d "$appex" ]]; then
    fail "The app has no Extensions/MapPackDownloader.appex (pass --no-extension to opt out)."
  else
    ext_ok=true
    appex_info="$appex/Info.plist"
    if [[ ! -f "$appex_info" ]]; then
      fail "MapPackDownloader.appex has no Info.plist."
      ext_ok=false
    else
      ext_bundle_id="$(value CFBundleIdentifier "$appex_info")"
      ext_version="$(value CFBundleShortVersionString "$appex_info")"
      ext_build="$(value CFBundleVersion "$appex_info")"
      if [[ "$ext_bundle_id" != "$expected_ext_bundle_id" ]]; then
        fail "MapPackDownloader.appex bundle identifier is $ext_bundle_id, not $expected_ext_bundle_id."
        ext_ok=false
      fi
      if [[ "$ext_version" != "$version" ]]; then
        fail "MapPackDownloader.appex version is $ext_version, not $version."
        ext_ok=false
      fi
      if [[ "$ext_build" != "$build" ]]; then
        fail "MapPackDownloader.appex build number is $ext_build, not $build."
        ext_ok=false
      fi
      if [[ "$bundle_id" != "io.github.a91453.RailwayGame" ]]; then
        ext_display_name="$(value CFBundleDisplayName "$appex_info")"
        if [[ "$ext_display_name" == "(missing)" || -z "${ext_display_name//[[:space:]]/}" ]]; then
          fail "MapPackDownloader.appex has no CFBundleDisplayName."
          ext_ok=false
        elif [[ "$ext_display_name" == "Railway Game map packs" ]]; then
          fail "MapPackDownloader.appex still carries the neutral CFBundleDisplayName (\"Railway Game map packs\")."
          ext_ok=false
        fi
      fi
    fi

    if ! codesign --verify --strict "$appex" 2>/dev/null; then
      fail "MapPackDownloader.appex's code signature does not verify."
      ext_ok=false
    fi
    ext_signature="$(codesign --display --verbose=2 "$appex" 2>&1 || true)"
    ext_leaf="$(sed -n 's/^Authority=//p' <<<"$ext_signature" | head -n 1)"
    case "$ext_leaf" in
      "Apple Distribution:"* | "iPhone Distribution:"*) ;;
      "Apple Development:"* | "iPhone Developer:"*)
        fail "MapPackDownloader.appex is signed with a development certificate, not a distribution one."
        ext_ok=false
        ;;
      *)
        if grep -q '^Signature=adhoc' <<<"$ext_signature"; then
          fail "MapPackDownloader.appex is signed ad hoc, not with a distribution certificate."
        else
          fail "MapPackDownloader.appex is not signed with a distribution certificate."
        fi
        ext_ok=false
        ;;
    esac

    ext_entitlements="$unpacked/appex-entitlements.plist"
    codesign --display --entitlements - --xml "$appex" >"$ext_entitlements" 2>/dev/null || true
    if [[ "$(value application-identifier "$ext_entitlements")" != "$expected_ext_app_id" ]]; then
      fail "MapPackDownloader.appex's signed application identifier is not <Team ID>.$expected_ext_bundle_id for the expected team."
      ext_ok=false
    fi
    if [[ "$(value com.apple.developer.team-identifier "$ext_entitlements")" != "$team" ]]; then
      fail "MapPackDownloader.appex's signed team identifier is not the expected team."
      ext_ok=false
    fi
    if [[ "$(value get-task-allow "$ext_entitlements")" == "true" ]]; then
      fail "MapPackDownloader.appex is signed with get-task-allow (debugging), which App Store builds must not have."
      ext_ok=false
    fi

    ext_group_ent="$(value com.apple.security.application-groups:0 "$ext_entitlements")"
    if [[ "$ext_group_ent" != "$expected_group" ]]; then
      fail "MapPackDownloader.appex's signed App Group is $ext_group_ent, not $expected_group."
      ext_ok=false
      app_group_ok=false
    fi
    if ! [[ "$app_group_ent" == "$ext_group_ent" && "$app_group_ent" == "$info_ba_group" ]]; then
      if [[ "$app_group_ok" == true ]]; then
        fail "Three-way App Group mismatch between app entitlements, extension entitlements, and Info.plist BAAppGroupID."
      fi
      app_group_ok=false
      ext_ok=false
    fi

    ext_profile="$unpacked/appex-profile.plist"
    if [[ ! -e "$appex/embedded.mobileprovision" ]]; then
      fail "MapPackDownloader.appex has no embedded.mobileprovision."
      ext_ok=false
    elif security cms -D -i "$appex/embedded.mobileprovision" >"$ext_profile" 2>/dev/null; then
      if [[ "$(value TeamIdentifier:0 "$ext_profile")" != "$team" ]]; then
        fail "MapPackDownloader.appex's provisioning profile belongs to another team."
        ext_ok=false
      fi
      if [[ "$(value Entitlements:application-identifier "$ext_profile")" != "$expected_ext_app_id" ]]; then
        fail "MapPackDownloader.appex's provisioning profile is not for $expected_ext_bundle_id."
        ext_ok=false
      fi
      if [[ "$(value Entitlements:get-task-allow "$ext_profile")" == "true" ]]; then
        fail "MapPackDownloader.appex's provisioning profile allows debugging; it is a development profile."
        ext_ok=false
      fi
      if [[ "$(value ProvisionedDevices "$ext_profile")" != "(missing)" ]]; then
        fail "MapPackDownloader.appex's provisioning profile lists devices; it is a development or ad hoc profile."
        ext_ok=false
      fi
      if [[ "$(value ProvisionsAllDevices "$ext_profile")" != "(missing)" ]]; then
        fail "MapPackDownloader.appex's provisioning profile provisions all devices; it is an enterprise profile."
        ext_ok=false
      fi
    else
      fail "MapPackDownloader.appex's embedded provisioning profile cannot be read."
      ext_ok=false
    fi

    if [[ "$ext_ok" == true ]]; then
      ext_summary="yes"
    fi
    if [[ "$app_group_ok" == true ]]; then
      app_group_aligned="yes"
    fi
  fi
fi

# --- Map packs ---------------------------------------------------------------
# Decision 858: the app carries each city's pack.json, and every file of
# each pack too only when built with CARRY_MAP_PACKS=YES (project.yml;
# DEBUG-150 carried them while the download was not seen to work). Each
# city's pack is either whole or pack.json alone.
map_pack_manifests=0
map_pack_files=0
if [[ -d "$app/MapPacks" ]]; then
  map_pack_manifests="$(find "$app/MapPacks" -type f -name pack.json | wc -l | tr -d ' ')"
  map_pack_files="$(find "$app/MapPacks" -type f ! -name pack.json | wc -l | tr -d ' ')"
fi

# --- Size --------------------------------------------------------------------
# Decision 1869: reported, never failed. size_of <file or folder>: the bytes
# of the file, or of every file in the folder, in MB (1,000,000 bytes) and
# exactly. Python counts the same everywhere; stat and du do not.
size_of() {
  python3 -I - "$1" 2>/dev/null <<'PY' || echo "(unknown)"
import os, sys

def unreadable(error):
    raise error

path = sys.argv[1]
if os.path.isdir(path):
    total = sum(
        os.lstat(os.path.join(folder, name)).st_size
        for folder, _, names in os.walk(path, onerror=unreadable)
        for name in names
    )
else:
    total = os.stat(path).st_size
print(f"{total / 1_000_000:.1f} MB ({total} bytes)")
PY
}

{
  echo "### IPA check"
  echo "| Check | Result |"
  echo "| --- | --- |"
  echo "| Bundle identifier | $actual_bundle_id |"
  echo "| Version (build) | $actual_version ($actual_build) |"
  echo "| Signed with a distribution certificate | $distribution |"
  echo "| App Store provisioning profile for this team and app | $profile_ok |"
  echo "| App structure complete | $(yes_no "$structure_ok") |"
  echo "| Debug, QA-harness or tester-switch code compiled in | $test_code |"
  echo "| Map pack downloader extension | $ext_summary |"
  echo "| App Group aligned (app, extension, Info.plist) | $app_group_aligned |"
  echo "| iCloud container and save UTI aligned | $icloud_uti_aligned |"
  echo "| Map packs listed in the app | $map_pack_manifests |"
  echo "| Map pack files carried in the app besides pack.json (DEBUG-150) | $map_pack_files |"
  echo "| IPA file size | $(size_of "$ipa") |"
  echo "| Uncompressed .app bundle size | $(size_of "$app") |"
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

if ((failures > 0)); then
  echo "The IPA check found $failures problem(s); nothing was uploaded."
  exit 1
fi
echo "The IPA is an App Store distribution build of $bundle_id $version ($build)."
