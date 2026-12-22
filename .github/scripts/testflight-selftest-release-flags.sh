#!/usr/bin/env bash
# Decision 1799: offline self-test for testflight-check-release-flags.sh.
# Runs on both Linux and macOS without Xcode or Apple credentials.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
guard="$here/testflight-check-release-flags.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/release-flags-selftest.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

failures=0
cases=0
fail() {
  echo "FAIL: $1" >&2
  failures=$((failures + 1))
}

run_case() {
  local name="$1" expected="$2" expected_text="$3"
  shift 3
  cases=$((cases + 1))
  local status=0
  "$guard" "$@" >"$tmp/$name.log" 2>&1 || status=$?
  if [[ "$status" -ne "$expected" ]]; then
    fail "$name: exited $status, expected $expected"
    sed 's/^/    /' "$tmp/$name.log" >&2
  elif [[ -n "$expected_text" ]] && ! grep -qF -- "$expected_text" "$tmp/$name.log"; then
    fail "$name: output lacked '$expected_text'"
    sed 's/^/    /' "$tmp/$name.log" >&2
  fi
}

make_archive() {
  local name="$1" payload="$2"
  local arc="$tmp/$name.xcarchive"
  local app="$arc/Products/Applications/RailwayGame.app"
  mkdir -p "$app"
  cat >"$arc/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>ApplicationProperties</key><dict>
<key>ApplicationPath</key><string>Applications/RailwayGame.app</string>
</dict>
</dict></plist>
PLIST
  cat >"$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>RailwayGame</string>
</dict></plist>
PLIST
  printf '\000\001%s\000\002' "$payload" >"$app/RailwayGame"
}

# --- Build settings cases ---------------------------------------------------
cat >"$tmp/clean.settings" <<'EOF'
    CONFIGURATION = Release
    PRODUCT_BUNDLE_IDENTIFIER = io.github.a91453.RailwayGame
    SWIFT_ACTIVE_COMPILATION_CONDITIONS = RELEASE_ONLY
    OTHER_SWIFT_FLAGS = -suppress-warnings -DPRODUCTION
    GCC_PREPROCESSOR_DEFINITIONS = DEBUG=0 NDEBUG=1
EOF
run_case settings-clean 0 "Release flag guard passed" --settings-file "$tmp/clean.settings"

cat >"$tmp/swift-cond-test-switches.settings" <<'EOF'
    CONFIGURATION = Release
    SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) TEST_SWITCHES
EOF
run_case settings-test-switches 1 "SWIFT_ACTIVE_COMPILATION_CONDITIONS defines TEST_SWITCHES" \
  --settings-file "$tmp/swift-cond-test-switches.settings"

cat >"$tmp/swift-cond-qa.settings" <<'EOF'
    CONFIGURATION = Release
    SWIFT_ACTIVE_COMPILATION_CONDITIONS = QA_HARNESS
EOF
run_case settings-qa-harness 1 "SWIFT_ACTIVE_COMPILATION_CONDITIONS defines QA_HARNESS" \
  --settings-file "$tmp/swift-cond-qa.settings"

cat >"$tmp/swift-cond-debug.settings" <<'EOF'
    CONFIGURATION = Release
    SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG
EOF
run_case settings-debug 1 "SWIFT_ACTIVE_COMPILATION_CONDITIONS defines DEBUG" \
  --settings-file "$tmp/swift-cond-debug.settings"

cat >"$tmp/other-swift-inline.settings" <<'EOF'
    CONFIGURATION = Release
    OTHER_SWIFT_FLAGS = -warnings-as-errors -DTEST_SWITCHES
EOF
run_case settings-other-swift-inline 1 "OTHER_SWIFT_FLAGS defines -DTEST_SWITCHES" \
  --settings-file "$tmp/other-swift-inline.settings"

cat >"$tmp/other-swift-spaced.settings" <<'EOF'
    CONFIGURATION = Release
    OTHER_SWIFT_FLAGS = -D QA_HARNESS
EOF
run_case settings-other-swift-spaced 1 "OTHER_SWIFT_FLAGS defines -DQA_HARNESS" \
  --settings-file "$tmp/other-swift-spaced.settings"

cat >"$tmp/gcc-debug.settings" <<'EOF'
    CONFIGURATION = Release
    GCC_PREPROCESSOR_DEFINITIONS = DEBUG=1 $(inherited)
EOF
run_case settings-gcc-debug 1 "GCC_PREPROCESSOR_DEFINITIONS defines DEBUG" \
  --settings-file "$tmp/gcc-debug.settings"

cat >"$tmp/debug-config.settings" <<'EOF'
    CONFIGURATION = Debug
EOF
run_case settings-debug-config 1 "CONFIGURATION is Debug" \
  --settings-file "$tmp/debug-config.settings"

# --- Archive binary cases ---------------------------------------------------
make_archive clean-arc "ordinary release executable bytes"
run_case archive-clean 0 "Release flag guard passed" --archive "$tmp/clean-arc.xcarchive"

make_archive debug-arc "prefix RailwayGame Debug-only launch argument suffix"
run_case archive-debug 1 "(DEBUG)" --archive "$tmp/debug-arc.xcarchive"

make_archive qa-arc "prefix RailwayGame QA-harness command runner suffix"
run_case archive-qa 1 "(QA_HARNESS)" --archive "$tmp/qa-arc.xcarchive"

make_archive switches-arc "prefix RailwayGame TEST_SWITCHES build enabled suffix"
run_case archive-switches 1 "(TEST_SWITCHES)" --archive "$tmp/switches-arc.xcarchive"

run_case archive-missing 1 "Archive directory not found" --archive "$tmp/does-not-exist.xcarchive"

if ((failures > 0)); then
  echo "$failures of $cases release-flag guard self-test(s) failed." >&2
  exit 1
fi
echo "All release-flag guard self-tests passed ($cases cases)."
