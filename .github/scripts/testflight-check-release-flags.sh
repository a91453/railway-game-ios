#!/usr/bin/env bash
# Decision 1799: verifies before TestFlight / App Store export or upload that
# neither Release build settings nor an archived RailwayGame.xcarchive carries
# DEBUG, QA_HARNESS, or TEST_SWITCHES compilation flags / binary markers.
#
# Usage:
#   testflight-check-release-flags.sh [--project PATH] [--archive PATH]
#                                     [--settings-file PATH]
#
# At least one of --project, --settings-file, or --archive must be given.
#   --project PATH        runs `xcodebuild -showBuildSettings` for Release/iphoneos
#   --settings-file PATH  reads pre-captured build settings (for offline selftests)
#   --archive PATH        inspects the archived app binary inside PATH (.xcarchive)
set -euo pipefail

project=""
settings_file=""
archive=""
while (($#)); do
  case "$1" in
    --project)
      project="${2:?--project needs a path}"
      shift 2
      ;;
    --settings-file)
      settings_file="${2:?--settings-file needs a path}"
      shift 2
      ;;
    --archive)
      archive="${2:?--archive needs a path}"
      shift 2
      ;;
    *)
      echo "usage: $0 [--project PATH] [--archive PATH] [--settings-file PATH]" >&2
      exit 64
      ;;
  esac
done

if [[ -z "$project" && -z "$settings_file" && -z "$archive" ]]; then
  echo "usage: $0 [--project PATH] [--archive PATH] [--settings-file PATH]" >&2
  exit 64
fi

failures=0
fail() {
  echo "::error title=Release flag guard::$1" >&2
  failures=$((failures + 1))
}

tmp_settings=""
cleanup() {
  if [[ -n "$tmp_settings" ]]; then
    rm -f "$tmp_settings"
  fi
}
trap cleanup EXIT

check_settings_file() {
  local file="$1"
  local swift_conds other_swift gcc_defs flag
  if [[ ! -f "$file" ]]; then
    fail "Build settings file not found: $file"
    return
  fi
  if grep -Eq '^[[:space:]]*CONFIGURATION[[:space:]]*=[[:space:]]*Debug[[:space:]]*$' "$file"; then
    fail "Build settings CONFIGURATION is Debug, not Release."
  fi
  swift_conds="$(sed -n 's/^[[:space:]]*SWIFT_ACTIVE_COMPILATION_CONDITIONS[[:space:]]*=[[:space:]]*//p' "$file")"
  other_swift="$(sed -n 's/^[[:space:]]*OTHER_SWIFT_FLAGS[[:space:]]*=[[:space:]]*//p' "$file")"
  gcc_defs="$(sed -n 's/^[[:space:]]*GCC_PREPROCESSOR_DEFINITIONS[[:space:]]*=[[:space:]]*//p' "$file")"

  for flag in DEBUG QA_HARNESS TEST_SWITCHES; do
    if [[ -n "$swift_conds" ]] &&
      grep -Eq "(^|[^A-Za-z0-9_])${flag}([^A-Za-z0-9_]|$)" <<<"$swift_conds"; then
      fail "Release SWIFT_ACTIVE_COMPILATION_CONDITIONS defines ${flag}."
    fi
    if [[ -n "$other_swift" ]] &&
      grep -Eq "(^|[[:space:]\"'])-D[[:space:]]*${flag}([^A-Za-z0-9_]|$)" <<<"$other_swift"; then
      fail "Release OTHER_SWIFT_FLAGS defines -D${flag}."
    fi
    if [[ -n "$gcc_defs" ]] &&
      grep -Eq "(^|[[:space:]\"'])${flag}(=1)?([[:space:]\"']|$)" <<<"$gcc_defs"; then
      fail "Release GCC_PREPROCESSOR_DEFINITIONS defines ${flag}."
    fi
  done
}

check_archive() {
  local arc="$1"
  local plistbuddy app_rel app app_info executable binary
  if [[ ! -d "$arc" ]]; then
    fail "Archive directory not found: $arc"
    return
  fi
  if [[ ! -f "$arc/Info.plist" ]]; then
    fail "Archive Info.plist not found: $arc/Info.plist"
    return
  fi
  plistbuddy="${PLISTBUDDY:-/usr/libexec/PlistBuddy}"
  app_rel=""
  if [[ -x "$plistbuddy" ]]; then
    app_rel="$("$plistbuddy" -c 'Print :ApplicationProperties:ApplicationPath' "$arc/Info.plist" 2>/dev/null || true)"
  fi
  if [[ -z "$app_rel" ]]; then
    app_rel="Applications/RailwayGame.app"
  fi
  app="$arc/Products/$app_rel"
  app_info="$app/Info.plist"
  executable=""
  if [[ -x "$plistbuddy" && -f "$app_info" ]]; then
    executable="$("$plistbuddy" -c 'Print :CFBundleExecutable' "$app_info" 2>/dev/null || true)"
  fi
  if [[ -z "$executable" ]]; then
    executable="RailwayGame"
  fi
  binary="$app/$executable"
  if [[ ! -f "$binary" ]]; then
    fail "Archived app binary not found at $binary."
    return
  fi

  if LC_ALL=C grep -aFq -- "RailwayGame Debug-only launch argument" "$binary"; then
    fail "Archived binary $binary contains the Debug-only launch argument marker (DEBUG)."
  fi
  if LC_ALL=C grep -aFq -- "RailwayGame QA-harness command runner" "$binary"; then
    fail "Archived binary $binary contains the QA-harness command runner marker (QA_HARNESS)."
  fi
  if LC_ALL=C grep -aFq -- "RailwayGame TEST_SWITCHES build enabled" "$binary"; then
    fail "Archived binary $binary contains the TEST_SWITCHES test-build marker (TEST_SWITCHES)."
  fi
}

if [[ -n "$project" ]]; then
  tmp_settings="$(mktemp "${TMPDIR:-/tmp}/release-flags-settings.XXXXXX")"
  if ! xcodebuild -showBuildSettings \
    -project "$project" \
    -target RailwayGame \
    -configuration Release \
    -sdk iphoneos >"$tmp_settings" 2>/dev/null; then
    fail "xcodebuild -showBuildSettings failed for $project (Release, iphoneos)."
  else
    check_settings_file "$tmp_settings"
  fi
fi

if [[ -n "$settings_file" ]]; then
  check_settings_file "$settings_file"
fi

if [[ -n "$archive" ]]; then
  check_archive "$archive"
fi

if ((failures > 0)); then
  echo "Release flag guard found $failures problem(s); refusing to continue." >&2
  exit 1
fi
echo "Release flag guard passed: no DEBUG, QA_HARNESS, or TEST_SWITCHES flags/markers found."
