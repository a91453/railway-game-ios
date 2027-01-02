#!/usr/bin/env bash
# Tests swift-shards.sh without Swift. A fake `swift` on PATH plays the real one,
# correctly and then broken in each way that matters, to show that `run` passes
# when a shard runs exactly its tests and fails when it does not. A check that
# cannot fail proves nothing.
#
# Run by ci.yml's selftest job on every run that tests the package.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/swift-shards.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
unset GITHUB_STEP_SUMMARY SWIFT_EXTRA_ARGS SWIFT_TEST_LIST_FILE

# A package that names every class the campaign shards name, plus ordinary
# ones, including a GamePresentation class with "PropertyTests" in its name
# and GamePresentation's second test module (decision 1967).
make_list() {
  local class
  {
    for class in $("$script" classes); do
      printf 'GameCoreTests.%s/testOne\nGameCoreTests.%s/testTwo\n' "$class" "$class"
    done
    printf 'GameCoreTests.UnitTests/testA\nGameCoreTests.GoldenTests/testB\n'
    printf 'GamePresentationTests.SessionTests/testC\n'
    printf 'GamePresentationTests.TrainSessionPropertyTests/testD\n'
    printf 'GamePresentationTests.LayoutTests/testE\n'
    printf 'GamePresentationStandaloneTests.PostcardTests/testF\n'
    # A class for every rest part, so that none of them is empty (decision 2355).
    "$script" shards | sed -n 's/^rest-\([0-9]*\)$/GameCoreTests.RestPart\1Tests\/testG/p'
  } >"$1"
}
make_list "$work/list.txt"

# The fake swift. `swift test list` prints the list. `swift test --skip-build
# [--filter R | --skip R]...` prints XCTest's started/passed lines for the
# tests the arguments select (filters OR together, skips remove), then
# misbehaves as FAKE_MODE says. `swift build` exits with the next of
# FAKE_BUILD's exit codes (0 past the last), counting in FAKE_COUNT.
cat >"$work/bin/swift" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$1 $2" == "test list" ]]; then
  cat "$FAKE_LIST"
  exit 0
fi
# The how-manyth call of swift build or swift test this is, from 1.
call() {
  local n
  n="$(cat "$FAKE_COUNT" 2>/dev/null || echo 0)"
  echo $((n + 1)) >"$FAKE_COUNT"
  echo $((n + 1))
}
if [[ "$1" == build ]]; then
  read -r -a codes <<<"${FAKE_BUILD:-0}"
  n="$(call)"
  code="${codes[$((n - 1))]:-0}"
  echo "fake swift build: exit code $code"
  exit "$code"
fi
shift # test
filters=() skips=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --filter) filters+=("$2"); shift 2 ;;
    --skip) skips+=("$2"); shift 2 ;;
    --num-workers) echo "--num-workers $2" >>"${FAKE_ARGS:-/dev/null}"; shift 2 ;;
    *) echo "$1" >>"${FAKE_ARGS:-/dev/null}"; shift ;;
  esac
done
selected="$(mktemp)"
if [[ ${#filters[@]} -eq 0 ]]; then
  cat "$FAKE_LIST" >"$selected"
else
  : >"$selected"
  for f in "${filters[@]}"; do grep -E "$f" "$FAKE_LIST" >>"$selected" || true; done
fi
for k in ${skips[@]+"${skips[@]}"}; do
  grep -v -E "$k" "$selected" >"$selected.next" || true
  mv "$selected.next" "$selected"
done
# SwiftPM passes the selected IDs to the test runner as one argument, which
# Linux refuses past a length (FAKE_ARG_MAX plays it).
if [[ -n "${FAKE_ARG_MAX:-}" && "$(sort -u "$selected" | paste -s -d , | wc -c)" -gt "$FAKE_ARG_MAX" ]]; then
  echo "error: posix_spawn error: Argument list too long (7)"
  exit 1
fi
sed -E 's#^[^.]+\.([^/]+)/(.*)$#\1.\2#' "$selected" | sort -u >"$selected.names"
n="$(call)"
case "${FAKE_MODE:-ok}" in
  crash-first) ((n > 1)) || exit 139 ;;                       # swift test crashes before any test, once
  crash-always) exit 139 ;;                                    # ... every time
  crash-in-test)                                               # a test crashes the runner
    echo "Test Case '$(head -1 "$selected.names")' started at 2026-01-01 00:00:00.000"
    exit 139
    ;;
  hang)                                                        # a test's runner never ends
    echo "Test Case '$(head -1 "$selected.names")' started at 2026-01-01 00:00:00.000"
    cp "$(command -v sleep)" "$(dirname "$0")/FakeTests-test-runner"
    "$(dirname "$0")/FakeTests-test-runner" 60
    exit 0
    ;;
  drop) sed -i '1d' "$selected.names" ;;                      # one selected test never runs
  extra) echo "UnitTests.testA" >>"$selected.names" ;;        # a test the shard did not select runs
esac
last="$(tail -1 "$selected.names")"
while IFS= read -r name; do
  # held-last: the last test is still running for FAKE_SLEEP seconds (a
  # parallel run prints a test once it ends).
  [[ "${FAKE_MODE:-ok}" != held-last || "$name" != "$last" ]] || sleep "${FAKE_SLEEP:-0}"
  # glued: a test's own print has no line end when XCTest writes its line.
  [[ "${FAKE_MODE:-ok}" != glued || "$name" != "$last" ]] || printf 'THSR 1→2: real 420 s, '
  echo "Test Case '$name' started at 2026-01-01 00:00:00.000"
  if [[ "${FAKE_MODE:-ok}" == failline && "$name" == *testOne ]]; then
    echo "Test Case '$name' failed (0.001 seconds)"
  else
    echo "Test Case '$name' passed (${FAKE_SECONDS:-0.001} seconds)"
  fi
done <"$selected.names"
[[ -z "${FAKE_SLEEP:-}" || "${FAKE_MODE:-ok}" == held-last ]] || sleep "$FAKE_SLEEP"
[[ "${FAKE_MODE:-ok}" != exit1 ]] || exit 1
FAKE
chmod +x "$work/bin/swift"

failures=0
rm -f "$work/count"
export FAKE_COUNT="$work/count"
# calls <n>: swift build or swift test was called exactly n times since the
# count was last cleared.
calls() {
  local got
  got="$(cat "$work/count" 2>/dev/null || echo 0)"
  if [[ "$got" == "$1" ]]; then
    echo "ok   calls $1"
  else
    echo "FAIL expected $1 calls of swift, got $got"
    failures=$((failures + 1))
  fi
  rm -f "$work/count"
}
# expect <pass|fail> <description> <command...>
# A failing run must also say why: its output has to match $WHY, so a run
# that fails for some other reason does not pass as the failure under test.
expect() {
  local want="$1" what="$2"
  shift 2
  local rc=0
  PATH="$work/bin:$PATH" FAKE_LIST="${FAKE_LIST:-$work/list.txt}" "$@" >"$work/out.txt" 2>&1 || rc=$?
  if [[ "$want" == pass && "$rc" -eq 0 ]] ||
    [[ "$want" == fail && "$rc" -ne 0 ]] && grep -q -E "${WHY:-.}" "$work/out.txt"; then
    echo "ok   $want  $what"
  else
    echo "FAIL expected $want (because: ${WHY:-any}), exit code $rc: $what"
    sed 's/^/     | /' "$work/out.txt" | tail -15
    failures=$((failures + 1))
  fi
}

for shard in $("$script" shards) all; do
  expect pass "$shard runs exactly its tests" "$script" run "$shard"
done
FAKE_MODE=drop WHY='not the tests the shard selects' expect fail "a selected test that does not run fails the shard" "$script" run campaigns-2
FAKE_MODE=extra WHY='not the tests the shard selects' expect fail "a test outside the selection that runs fails the shard" "$script" run campaigns-2
FAKE_MODE=glued expect pass "a started line glued after a test's own print still counts" "$script" run campaigns-2
FAKE_MODE=exit1 WHY='swift test failed in shard rest' expect fail "swift test exiting non-zero fails the shard" "$script" run rest
FAKE_MODE=failline WHY='tests failed in shard campaigns-1' expect fail "a failed test fails the shard" "$script" run campaigns-1

SWIFT_SHARD_BATCH_CHARS=60 FAKE_ARG_MAX=80 expect pass "a shard too long for one argument runs in batches" "$script" run rest

# A tool crash (killed by a signal) is tried once more; a compile error, a
# failed test or a crash once a test has started is not (decision 329).
rm -f "$work/count"
expect pass "build: a clean build" "$script" build
calls 1
FAKE_BUILD="139 0" expect pass "build: swift-build killed by a signal builds once more" "$script" build
calls 2
FAKE_BUILD="1" WHY='swift build failed \(exit code 1\)' expect fail "build: a compile error is not built again" "$script" build
calls 1
FAKE_BUILD="139 139" WHY='swift build failed \(exit code 139\)' expect fail "build: a second crash fails" "$script" build
calls 2
FAKE_MODE=crash-first expect pass "run: swift test killed before any test started runs the batch once more" "$script" run campaigns-2
calls 2
FAKE_MODE=crash-always WHY='swift test failed in shard campaigns-2 \(exit code 139\)' expect fail "run: a second crash before any test fails the shard" "$script" run campaigns-2
calls 2
FAKE_MODE=crash-in-test WHY='swift test failed in shard campaigns-2 \(exit code 139\)' expect fail "run: a crash once a test has started is not run again" "$script" run campaigns-2
calls 1
FAKE_MODE=exit1 WHY='swift test failed in shard campaigns-2 \(exit code 1\)' expect fail "run: a failing batch is not run again" "$script" run campaigns-2
calls 1
SWIFT_SHARD_BATCH_CHARS=100000 FAKE_ARG_MAX=80 WHY='swift test failed in shard rest' expect fail "one batch too long for an argument fails the shard" "$script" run rest

grep -v 'NetworkServicePropertyTests' "$work/list.txt" >"$work/renamed.txt"
FAKE_LIST="$work/renamed.txt" WHY='NetworkServicePropertyTests .* has no tests' expect fail "a campaign class that no longer exists fails" "$script" run rest

{ cat "$work/list.txt"; echo 'GameCoreTests.SwiftTestingSuite/test()'; } >"$work/other-format.txt"
FAKE_LIST="$work/other-format.txt" WHY='cannot follow' expect fail "a test ID in another format fails" "$script" run rest

WHY="Unknown shard 'campaigns-99'" expect fail "an unknown shard fails" "$script" run campaigns-99

# The time warnings (decision 404): a shard near its job limit, a slow class
# with no weight or one far past its weight, and the watchdog shortly before
# the limit. They warn; the shard still passes.
# says <pattern> <description> <command...>: passes and prints the pattern;
# says '!<pattern>' ...: passes and does not.
says() {
  local pattern="$1" what="$2" rc=0 found=0
  shift 2
  PATH="$work/bin:$PATH" FAKE_LIST="$work/list.txt" "$@" >"$work/out.txt" 2>&1 || rc=$?
  grep -q -E "${pattern#!}" "$work/out.txt" && found=1
  if [[ "$rc" -eq 0 && ( ("$pattern" == !* && "$found" -eq 0) || ("$pattern" != !* && "$found" -eq 1) ) ]]; then
    echo "ok   says  $what"
  else
    echo "FAIL expected a pass that says $pattern, exit code $rc: $what"
    sed 's/^/     | /' "$work/out.txt" | tail -15
    failures=$((failures + 1))
  fi
}
JOB_STARTED=$(($(date +%s) - 1550)) says 'warning title=Shard campaigns-2 near its 45-minute limit::campaigns-2 took 25m[0-9]+s of its 45 minutes' \
  "a shard past SHARD_WARN_SECONDS of its job warns" "$script" run campaigns-2
JOB_STARTED="$(date +%s)" says '!near its .*-minute limit' "a short job does not warn" "$script" run campaigns-2
says '!near its .*-minute limit' "without JOB_STARTED (locally) no job warning" "$script" run campaigns-2
FAKE_SECONDS=70 says 'warning title=UnitTests has no weight::UnitTests took 70 s in rest' \
  "a slow class with no weight warns" "$script" run rest
FAKE_SECONDS=40 says 'warning title=SingleTrackCapacityPropertyTests weight out of date::.*took 80 s.*says 3 ' \
  "a class past twice its weight warns" "$script" run campaigns-2
FAKE_SECONDS=40 says '!ServicePropertyTests (has no weight|weight out of date)' \
  "a class within its weight does not warn" "$script" run campaigns-12
JOB_STARTED=$(($(date +%s) - 1648)) FAKE_SLEEP=4 says 'warning title=Shard rest about to reach its 45-minute limit::rest has run 27m30s; slowest classes so far: ' \
  "the watchdog warns before the limit, with the slowest classes so far" "$script" run rest
JOB_STARTED=$(($(date +%s) - 1000)) says '!about to reach' "the watchdog is stopped when the tests end first" "$script" run rest
# ROVANIEMI-HANG: a test that runs past SWIFT_TEST_LIMIT_SECONDS is stopped
# with its name, and the shard fails long before the job's limit.
started_at="$(date +%s)"
SWIFT_TEST_LIMIT_SECONDS=2 SWIFT_TEST_GUARD_POLL=1 FAKE_MODE=hang WHY="error title=[A-Za-z]+\\.test[A-Za-z]+ ran over 0 minutes::" \
  expect fail "a test past SWIFT_TEST_LIMIT_SECONDS is stopped and named" "$script" run rest
if (($(date +%s) - started_at < 30)); then
  echo "ok   the guard stopped it in $(($(date +%s) - started_at)) s"
else
  echo "FAIL the guard took $(($(date +%s) - started_at)) s to stop a test past its limit"
  failures=$((failures + 1))
fi
FAKE_SECONDS=3 SWIFT_TEST_LIMIT_SECONDS=2 SWIFT_TEST_GUARD_POLL=1 says '!ran over' "a test that ends is not stopped" "$script" run rest
JOB_STARTED=$(($(date +%s) - 1648)) SWIFT_TEST_WORKERS=2 FAKE_MODE=held-last FAKE_SLEEP=4 says 'about to reach its 45-minute limit::.*still running: [A-Za-z]+\.test' \
  "in a parallel run the watchdog names the tests still running" "$script" run campaigns-2
# The messages name the limit from SHARD_LIMIT_MINUTES (decision 544, CIWARN),
# and ci.yml's test job sets it to its own timeout-minutes: a limit changed in
# one place and not the other would make the warnings name the wrong number.
SHARD_LIMIT_MINUTES=55 JOB_STARTED=$(($(date +%s) - 1550)) says 'near its 55-minute limit::.*of its 55 minutes' \
  "the warning names SHARD_LIMIT_MINUTES, not a fixed number" "$script" run campaigns-2
ci_yml="$(cd "$(dirname "$script")/../workflows" && pwd)/ci.yml"
# The test step's own timeout-minutes (the job's is longer, for the
# container image's pull; decision 582, later).
ci_timeout="$(awk '/^  swift-current:/ { on = 1; next } on && /^  [a-z]/ { on = 0 } on && /^        timeout-minutes:/ { print $2; exit }' "$ci_yml")"
ci_limit="$(awk '/^  swift-current:/ { on = 1; next } on && /^  [a-z]/ { on = 0 } on && /^ *SHARD_LIMIT_MINUTES:/ { print $2; exit }' "$ci_yml")"
# shellcheck disable=SC2016 # the $ is the literal text sed matches
script_limit="$(sed -n 's/^SHARD_LIMIT_MINUTES="\${SHARD_LIMIT_MINUTES:-\([0-9]*\)}"$/\1/p' "$script")"
if [[ -n "$ci_timeout" && "$ci_timeout" == "$ci_limit" && "$ci_timeout" == "$script_limit" ]]; then
  echo "ok   says  the shard's test step's timeout-minutes, ci.yml's SHARD_LIMIT_MINUTES and the script's default are all $ci_timeout"
else
  echo "FAIL the shard's test step's timeout-minutes ('$ci_timeout'), ci.yml's SHARD_LIMIT_MINUTES ('$ci_limit') and the script's default ('$script_limit') must be the same number"
  failures=$((failures + 1))
fi

# HEALTH-161: every whole-day timetable checkup test (one that begins with
# `try full()`) is named in a group of ci.yml's timetable-checkup matrix.
# Eight of Kyushu's were written with their lines and listed in none, so
# no night played them (testKumamotoTram's world was over its budget on
# main and nothing said so).
tests_dir="$(cd "$(dirname "$script")/../../Tests/GamePresentationTests" && pwd)"
# The tests of `$@` (Swift files) whose first statement is `try full()`.
whole_day_tests() {
  awk '/^    func test[A-Za-z0-9_]*\(\) throws \{$/ { name = $2; sub(/\(.*/, "", name); next }
       name != "" { if ($0 ~ /^        try full\(\)$/) print name; name = "" }' "$@"
}
# The tests ci.yml's timetable-checkup groups name, one a line.
listed_tests() {
  awk '/^  timetable-checkup:/ { on = 1; next } on && /^  [a-z]/ { on = 0 } on && /^            test: / { print $2 }' "$1" | tr '|' '\n'
}
# Says FAIL for each test of `$1` (a ci.yml) missing among those of the
# Swift files after it; ok when none is.
checkup_groups() {
  local yml="$1" listed test missing=""
  shift
  listed=" $(listed_tests "$yml" | tr '\n' ' ')"
  for test in $(whole_day_tests "$@"); do
    [[ "$listed" == *" $test "* ]] || missing+=" $test"
  done
  if [[ -z "$missing" && "$listed" != " " ]]; then
    echo "ok   says  every whole-day timetable checkup test is in a group of ci.yml's timetable-checkup matrix"
  else
    echo "FAIL in no group of ci.yml's timetable-checkup matrix (add each to a group's test: line):${missing:- none listed at all}"
    return 1
  fi
}
checkup_groups "$ci_yml" "$tests_dir/TimetableCheckupTests.swift" "$tests_dir/TimetableCheckupAllBoughtTests.swift" || failures=$((failures + 1))
# And the check can fail: a test in no group is named.
cat >"$work/checkup.swift" <<'SWIFT'
    func testListed() throws {
        try full()
    }

    func testForgotten() throws {
        try full()
    }

    func testNotAWholeDay() throws {
        try other()
    }
SWIFT
printf '  timetable-checkup:\n          - group: one\n            test: testOther|testListed\n  next-job:\n            test: testForgotten\n' >"$work/checkup.yml"
if out="$(checkup_groups "$work/checkup.yml" "$work/checkup.swift")"; then
  echo "FAIL a whole-day checkup test in no group must fail the check: $out"
  failures=$((failures + 1))
elif [[ "$out" == *": testForgotten" ]]; then
  echo "ok   says  a whole-day checkup test in no group is named"
else
  echo "FAIL the check must name testForgotten and only it: $out"
  failures=$((failures + 1))
fi

# REVIEW-L46 P2-1: every country in Map3DPlacementAuditTests.Country is covered
# completely by ci.yml's placement-audit matrix, and any sharded country lists
# every part 1/N..N/N exactly once with no gaps or duplicates.
placement_audit_groups() {
  python3 -I - "$1" "$2" <<'PY'
import re, sys

yml_path, swift_path = sys.argv[1], sys.argv[2]

swift_text = open(swift_path, encoding="utf-8").read()
m = re.search(r"enum\s+Country\s*:[^{]*\{([^}]*)\}", swift_text, re.S)
if not m:
    print("FAIL could not find enum Country in " + swift_path)
    sys.exit(1)
countries = []
for line in m.group(1).splitlines():
    line = re.sub(r"//.*", "", line).strip()
    if line.startswith("case "):
        for item in line[5:].split(","):
            name = item.strip().split("=")[0].strip()
            if name:
                countries.append(name)

entries = []
in_job = False
current = None
for raw in open(yml_path, encoding="utf-8"):
    line = raw.rstrip("\n")
    if re.match(r"^  placement-audit:\s*$", line):
        in_job = True
        continue
    if in_job and re.match(r"^  [a-z]", line):
        in_job = False
        continue
    if not in_job:
        continue
    if re.match(r"^          - group:\s*", line):
        current = {"only": None, "part": ""}
        entries.append(current)
        continue
    if current is None:
        continue
    m_only = re.match(r"^            only:\s*(.+?)\s*$", line)
    if m_only:
        current["only"] = m_only.group(1).strip().strip("'\"")
    m_part = re.match(r"^            part:\s*(.*?)\s*$", line)
    if m_part:
        current["part"] = m_part.group(1).strip().strip("'\"")

errors = []
seen = {}
for e in entries:
    if not e["only"]:
        errors.append("entry missing only:")
        continue
    only_list = [c.strip() for c in e["only"].split(",") if c.strip()]
    part = e["part"]
    if part:
        if len(only_list) != 1:
            errors.append(f"sharded entry {e['only']} ({part}) must name a single country")
            continue
        pm = re.match(r"^(\d+)/(\d+)$", part)
        if not pm:
            errors.append(f"invalid part '{part}' for {only_list[0]}")
            continue
        idx, total = int(pm.group(1)), int(pm.group(2))
        if total < 2 or not (1 <= idx <= total):
            errors.append(f"out-of-range part '{part}' for {only_list[0]}")
            continue
        seen.setdefault(only_list[0], []).append((idx, total))
    else:
        for c in only_list:
            seen.setdefault(c, []).append(None)

for c in countries:
    parts = seen.get(c)
    if not parts:
        errors.append(f"missing country {c}")
    elif all(p is None for p in parts):
        if len(parts) != 1:
            errors.append(f"duplicate country {c}")
    elif any(p is None for p in parts):
        errors.append(f"mixed sharded and unsharded entries for {c}")
    else:
        totals = {t for _, t in parts}
        if len(totals) != 1:
            errors.append(f"inconsistent shard totals for {c}: {sorted(totals)}")
            continue
        total = next(iter(totals))
        indices = sorted(i for i, _ in parts)
        if indices != list(range(1, total + 1)):
            errors.append(f"incomplete or duplicate shards for {c}: got {indices} of {total}")

for c in sorted(seen):
    if c not in countries:
        errors.append(f"unknown country {c}")

if errors:
    print("FAIL placement-audit matrix: " + "; ".join(errors))
    sys.exit(1)
print("ok   says  every placement-audit country and shard is covered once in ci.yml")
PY
}
placement_audit_groups "$ci_yml" "$tests_dir/Map3DPlacementAuditTests.swift" || failures=$((failures + 1))
# And the check can fail: missing shard or missing country is caught.
cat >"$work/placement.swift" <<'SWIFT'
    enum Country: String, CaseIterable, Sendable {
        case taiwan, hongKong, japan, finland
    }
SWIFT
cat >"$work/placement-missing-shard.yml" <<'YAML'
  placement-audit:
          - group: taiwan-1
            only: taiwan
            part: "1/2"
          - group: japan
            only: japan
            part: ""
          - group: hong-kong-and-finland
            only: hongKong,finland
            part: ""
YAML
if out="$(placement_audit_groups "$work/placement-missing-shard.yml" "$work/placement.swift")"; then
  echo "FAIL a placement-audit matrix missing taiwan 2/2 must fail: $out"
  failures=$((failures + 1))
elif [[ "$out" == *"incomplete or duplicate shards for taiwan"* ]]; then
  echo "ok   says  a placement-audit matrix missing a shard fails"
else
  echo "FAIL unexpected error for missing shard: $out"
  failures=$((failures + 1))
fi
cat >"$work/placement-missing-country.yml" <<'YAML'
  placement-audit:
          - group: taiwan
            only: taiwan
            part: ""
          - group: japan
            only: japan
            part: ""
YAML
if out="$(placement_audit_groups "$work/placement-missing-country.yml" "$work/placement.swift")"; then
  echo "FAIL a placement-audit matrix missing countries must fail: $out"
  failures=$((failures + 1))
elif [[ "$out" == *"missing country hongKong"* && "$out" == *"missing country finland"* ]]; then
  echo "ok   says  a placement-audit matrix missing a country fails"
else
  echo "FAIL unexpected error for missing country: $out"
  failures=$((failures + 1))
fi

# Decision 1764: the buses' placement audit (Map3DPlacementAuditBusesTests)
# runs in a nightly job of ci.yml, for every map its places are on
# (PLACEMENT_AUDIT_BUSES all, or each map named), and never on a pull
# request. No run counted it, and two of its places went over their
# ceilings on main unseen.
bus_audit_job() {
  python3 -I - "$1" "$2" <<'PY'
import re, sys

yml_path, swift_path = sys.argv[1], sys.argv[2]
swift_text = open(swift_path, encoding="utf-8").read()
if not re.search(r"func testReport\(\) throws", swift_text):
    print("FAIL no testReport() in " + swift_path)
    sys.exit(1)
maps = sorted(set(re.findall(r'Place\(map: "([a-z]+)"', swift_text)))
if not maps:
    print("FAIL no places in " + swift_path)
    sys.exit(1)

# ci.yml's jobs, by name, with their lines.
jobs, name = {}, None
for raw in open(yml_path, encoding="utf-8"):
    line = raw.rstrip("\n")
    m = re.match(r"^  ([a-z][a-z0-9-]*):\s*$", line)
    if m:
        name = m.group(1)
        jobs[name] = []
        continue
    if re.match(r"^\S", line):
        name = None
    if name:
        jobs[name].append(line)

found = [n for n, lines in jobs.items()
         if any(re.search(r"Map3DPlacementAuditBusesTests/testReport", l) for l in lines)]
if not found:
    print("FAIL no job of ci.yml runs Map3DPlacementAuditBusesTests/testReport")
    sys.exit(1)
errors = []
for n in found:
    text = "\n".join(jobs[n])
    cond = re.search(r"^    if:\s*(.+)$", text, re.M)
    if not cond or "schedule" not in cond.group(1) or "pull_request" in cond.group(1):
        errors.append(f"job {n} must run on the schedule and never on a pull request")
    env = re.search(r"^\s+PLACEMENT_AUDIT_BUSES:\s*['\"]?([A-Za-z,]+)['\"]?\s*$", text, re.M)
    if not env:
        errors.append(f"job {n} sets no PLACEMENT_AUDIT_BUSES (the test skips without it)")
        continue
    wanted = env.group(1).split(",")
    if "all" not in wanted:
        missing = [m for m in maps if m not in wanted]
        if missing:
            errors.append(f"job {n} leaves out the maps {', '.join(missing)}")
if errors:
    print("FAIL bus placement audit: " + "; ".join(errors))
    sys.exit(1)
print("ok   says  the buses' placement audit runs nightly, on every map of its places")
PY
}
bus_audit_job "$ci_yml" "$tests_dir/PlacementAudit/Map3DPlacementAuditBusesTests.swift" || failures=$((failures + 1))
# And the check can fail: a job left out, one on a pull request, one missing a map.
cat >"$work/bus-audit.swift" <<'SWIFT'
        Place(map: "hongkong", name: "A", latitude: 0, longitude: 0),
        Place(map: "taiwan", name: "B", latitude: 0, longitude: 0),
    func testReport() throws {
SWIFT
printf '  placement-audit:\n    if: github.event_name == '"'"'schedule'"'"'\n' >"$work/bus-audit-none.yml"
printf '  bus-placement-audit:\n    if: github.event_name == '"'"'pull_request'"'"'\n    steps:\n        env:\n          PLACEMENT_AUDIT_BUSES: all\n        run: swift test --filter Map3DPlacementAuditBusesTests/testReport\n' >"$work/bus-audit-pr.yml"
printf '  bus-placement-audit:\n    if: github.event_name == '"'"'schedule'"'"'\n    steps:\n        env:\n          PLACEMENT_AUDIT_BUSES: taiwan\n        run: swift test --filter Map3DPlacementAuditBusesTests/testReport\n' >"$work/bus-audit-map.yml"
for case in "none:no job of ci.yml runs" "pr:never on a pull request" "map:leaves out the maps hongkong"; do
  file="${case%%:*}" want="${case#*:}"
  if out="$(bus_audit_job "$work/bus-audit-$file.yml" "$work/bus-audit.swift")"; then
    echo "FAIL a bus audit job that is wrong ($file) must fail the check: $out"
    failures=$((failures + 1))
  elif [[ "$out" == *"$want"* ]]; then
    echo "ok   says  a bus audit job that is wrong ($file) is named"
  else
    echo "FAIL the bus audit check ($file) must say '$want': $out"
    failures=$((failures + 1))
  fi
done

# Decision 2456: the number check is a step of ci.yml's changes job that
# continues on error, so the gate only sees it through the job's doc-numbers
# output, and the stack-frames job runs on a pull request only when the frames
# output says so. A slip in either would lose a check without a red run.
changes_wiring() {
  python3 -I - "$1" <<'PY'
import re, sys

jobs = {}
for part in re.split(r"\n(?=  [a-z][a-z0-9-]*:\n)", open(sys.argv[1], encoding="utf-8").read()):
    jobs[part.split(":", 1)[0].strip()] = part
changes, gate, frames = (jobs.get(name, "") for name in ("changes", "gate", "stack-frames"))
steps = {}
for step in re.split(r"\n(?=      - )", changes):
    found = re.search(r"^        id: (\S+)$", step, re.M)
    if found:
        steps[found.group(1)] = step
numbers = steps.get("doc-numbers", "")
wanted = [
    ("the changes job has no doc-numbers step", numbers),
    ("the doc-numbers step does not run --selftest", "doc_numbers.py --selftest\n" in numbers),
    ("the doc-numbers step does not run --check", "doc_numbers.py --check |" in numbers and "exit 1\n" in numbers),
    ("the doc-numbers step does not run when docs is true",
     "\n        if: (steps.draft.outputs.docs || steps.detect.outputs.docs) == 'true'\n" in numbers),
    ("the doc-numbers step would hold back the build and the shards", "\n        continue-on-error: true\n" in numbers),
    ("the doc-numbers output is not the step's outcome", "\n      doc-numbers: ${{ steps.doc-numbers.outcome }}\n" in changes),
    ("the gate does not read the doc-numbers output", "\n          DOCS: ${{ needs.changes.outputs.doc-numbers }}\n" in gate),
    ("the frames output is not the frames step's answer",
     "frames" in steps and "\n      frames: ${{ steps.frames.outputs.changed }}\n" in changes),
    ("the stack-frames job does not read the frames output", "needs.changes.outputs.frames == 'true'" in frames),
]
errors = [what for what, holds in wanted if not holds]
if errors:
    print("FAIL ci.yml's changes job: " + "; ".join(errors))
    sys.exit(1)
print("ok   says  the number check in ci.yml's changes job reaches the gate, and its frames output the stack-frames job")
PY
}
changes_wiring "$ci_yml" || failures=$((failures + 1))
# And the check can fail: ci.yml with one slip each.
while IFS= read -r line; do
  slip="${line%% => *}" want="${line#* => }"
  sed "$slip" "$ci_yml" >"$work/changes-wiring.yml"
  if out="$(changes_wiring "$work/changes-wiring.yml")"; then
    echo "FAIL ci.yml changed by '$slip' must fail the check: $out"
    failures=$((failures + 1))
  elif [[ "$out" == "FAIL ci.yml's changes job: $want" ]]; then
    echo "ok   says  $want"
  else
    echo "FAIL ci.yml changed by '$slip' must say only '$want': $out"
    failures=$((failures + 1))
  fi
done <<'SLIPS'
s/steps\.doc-numbers\.outcome/steps.doc-numbers.conclusion/ => the doc-numbers output is not the step's outcome
s/DOCS: .*outputs\.doc-numbers.*/DOCS: skipped/ => the gate does not read the doc-numbers output
s/doc_numbers\.py --check |/true |/ => the doc-numbers step does not run --check
s/doc_numbers\.py --selftest/doc_numbers.py/ => the doc-numbers step does not run --selftest
s/if: (steps\.draft\.outputs\.docs.*/if: false/ => the doc-numbers step does not run when docs is true
s/needs\.changes\.outputs\.frames == 'true'/false/ => the stack-frames job does not read the frames output
SLIPS

# swift test --parallel (decision 404): SWIFT_TEST_WORKERS > 1 asks for it,
# with --verbose so XCTest's lines still reach the log; 1 and unset do not.
rm -f "$work/args"
FAKE_ARGS="$work/args" SWIFT_TEST_WORKERS=3 expect pass "parallel: SWIFT_TEST_WORKERS=3 runs the shard" "$script" run campaigns-2
if grep -qx -- --parallel "$work/args" && grep -qx -- '--num-workers 3' "$work/args" && grep -qx -- --verbose "$work/args"; then
  echo "ok   pass  parallel: swift test gets --parallel --num-workers 3 --verbose"
else
  echo "FAIL parallel: swift test got: $(tr '\n' ' ' <"$work/args" 2>/dev/null)"
  failures=$((failures + 1))
fi
rm -f "$work/args"
FAKE_ARGS="$work/args" expect pass "serial: without SWIFT_TEST_WORKERS the shard runs" "$script" run campaigns-2
if grep -q -- --parallel "$work/args" 2>/dev/null; then
  echo "FAIL serial: swift test got --parallel without SWIFT_TEST_WORKERS"
  failures=$((failures + 1))
else
  echo "ok   pass  serial: swift test gets no --parallel without SWIFT_TEST_WORKERS"
fi
SWIFT_TEST_WORKERS=auto expect pass "parallel: SWIFT_TEST_WORKERS=auto runs the shard" "$script" run campaigns-2
SWIFT_TEST_WORKERS=many WHY='SWIFT_TEST_WORKERS must be a positive number or auto' expect fail "parallel: a SWIFT_TEST_WORKERS that is no number fails" "$script" run campaigns-2
SWIFT_TEST_WORKERS=2 FAKE_MODE=drop WHY='not the tests the shard selects' expect fail "parallel: a selected test that does not run fails the shard" "$script" run campaigns-2
SWIFT_TEST_WORKERS=2 FAKE_MODE=failline WHY='tests failed in shard campaigns-1' expect fail "parallel: a failed test fails the shard" "$script" run campaigns-1

# The shard selections must split a list exactly; a class named twice would not.
# (Checked offline: the five selections of the synthetic list add up to it.)
total="$(wc -l <"$work/list.txt" | tr -d ' ')"
sum=0
for shard in $("$script" shards); do
  n="$(SWIFT_TEST_LIST_FILE="$work/list.txt" "$script" select "$shard" | wc -l | tr -d ' ')"
  sum=$((sum + n))
done
if [[ "$sum" -eq "$total" ]]; then
  echo "ok   pass  the shard selections add up to all $total tests"
else
  echo "FAIL the shard selections add up to $sum tests, not $total"
  failures=$((failures + 1))
fi

# The change filter.
relevant() { printf '%s\n' "$@" | "$script" relevant; }
for path in Package.swift Sources/GameCore/World/GameWorld.swift Sources/GameCoreC/GameCoreC.swift Tests/GameCoreTests/X.swift \
  GoldenScenarios/line-dispatch.json SaveFixtures/v1-demo-90-minutes.json ReplayFixtures/kernel.json .github/workflows/ci.yml .github/scripts/swift-shards.sh \
  .github/scripts/swift-shards-weights.sh .github/scripts/swift-shards-selftest.sh RailwayGameApp/Resources/RealWorld/taiwan_places.json \
  RailwayGameApp/Resources/RealRailways/tra_pingxi_runs.json RailwayGameApp/Views/MapView.swift \
  RailwayGameApp/Views/Map3D/Map3DShaders.metal RailwayGameApp/App/GameAudio.swift \
  RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj; do
  if [[ "$(relevant docs/ROADMAP.md "$path")" == true ]]; then
    echo "ok   pass  $path is relevant"
  else
    echo "FAIL $path should be relevant"
    failures=$((failures + 1))
  fi
done
for path in README.md docs/ROADMAP.md CLAUDE.md \
  Android/app/src/main/kotlin/Foo.kt Sources/GameCoreJNI/GameCoreJNI.c \
  .github/workflows/testflight.yml .github/scripts/testflight-archive.sh .github/workflows/ios-build.yml; do
  if [[ "$(relevant "$path")" == false ]]; then
    echo "ok   pass  $path is not relevant"
  else
    echo "FAIL $path should not be relevant"
    failures=$((failures + 1))
  fi
done

# The base a push to main is compared with. A small repository (A, B, then
# HEAD; and X, which is no ancestor of HEAD) and a fake `gh` that lists the
# successful push runs FAKE_RUNS names, or fails when FAKE_GH_FAIL is set.
repo="$work/repo"
git init -q "$repo"
commit() { git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"; git -C "$repo" rev-parse HEAD; }
sha_a="$(commit A)"
sha_b="$(commit B)"
git -C "$repo" checkout -q --orphan other
sha_x="$(commit X)"
git -C "$repo" checkout -q -B main "$sha_b"
sha_head="$(commit HEAD)"
cat >"$work/bin/gh" <<'FAKE'
#!/usr/bin/env bash
[[ -z "${FAKE_GH_FAIL:-}" ]] || { echo "gh: HTTP 502" >&2; exit 1; }
# Only the query push_base must make is answered.
[[ "$1 $2" == "api repos/owner/repo/actions/workflows/ci.yml/runs?branch=main&event=push&status=success&per_page=20" ]] ||
  { echo "gh: unexpected query: $*" >&2; exit 1; }
for sha in ${FAKE_RUNS:-}; do echo "$sha"; done
FAKE
chmod +x "$work/bin/gh"
# expect_base <expected base, or "" for none> <description> [VAR=value...]
# With no base, the warning must match $WHY, as in expect.
expect_base() {
  local want="$1" what="$2" got
  shift 2
  got="$(cd "$repo" && env PATH="$work/bin:$PATH" GITHUB_REPOSITORY=owner/repo "$@" "$script" push-base 2>"$work/err.txt")" || got="exit $?"
  if [[ "$got" == "$want" ]] && { [[ -n "$want" ]] || grep -q -E "${WHY:-.}" "$work/err.txt"; }; then
    echo "ok   pass  push-base: $what"
  else
    echo "FAIL push-base: $what: got '$got', expected '$want'"
    sed 's/^/     | /' "$work/err.txt" | tail -5
    failures=$((failures + 1))
  fi
}
expect_base "$sha_b" "the newest successful run's commit, an ancestor" FAKE_RUNS="$sha_b $sha_a"
expect_base "$sha_b" "a successful run of HEAD itself is passed over" FAKE_RUNS="$sha_head $sha_b"
WHY='No successful push run' expect_base "" "no successful run: test everything" FAKE_RUNS=""
WHY='is not an ancestor' expect_base "" "a commit that is not an ancestor: test everything" FAKE_RUNS="$sha_x $sha_a"
WHY='Cannot fetch' expect_base "" "a commit that cannot be fetched: test everything" FAKE_RUNS="0123456789abcdef0123456789abcdef01234567"
WHY='Could not list' expect_base "" "the API failing: test everything" FAKE_RUNS="$sha_b" FAKE_GH_FAIL=1
WHY='GITHUB_REPOSITORY is not set' expect_base "" "no repository name: test everything" FAKE_RUNS="$sha_b" GITHUB_REPOSITORY=

# Whether HEAD already passed every shard (head-full-run, which skips the
# nightly run, decision 413). A fake `gh` lists FAKE_RUNS as the successful
# runs of HEAD ("<id> <url>") and, for each id, the successful jobs
# FAKE_JOBS_<id> names (separated by commas); FAKE_GH_FAIL makes it fail.
mkdir -p "$work/bin-full"
cat >"$work/bin-full/gh" <<'FAKE'
#!/usr/bin/env bash
[[ -z "${FAKE_GH_FAIL:-}" ]] || { echo "gh: HTTP 502" >&2; exit 1; }
case "$2" in
  "repos/owner/repo/actions/workflows/ci.yml/runs?head_sha=$FAKE_HEAD&status=success&per_page=20")
    printf '%s\n' ${FAKE_RUNS:-} | paste -d ' ' - - | grep . || true ;;
  repos/owner/repo/actions/runs/*/jobs?per_page=100)
    id="${2#repos/owner/repo/actions/runs/}"; id="${id%%/*}"
    var="FAKE_JOBS_$id"; tr ',' '\n' <<<"${!var:-}" ;;
  *) echo "gh: unexpected query: $*" >&2; exit 1 ;;
esac
FAKE
chmod +x "$work/bin-full/gh"
# expect_full_run <expected URL, or "" for none> <description> [VAR=value...]
expect_full_run() {
  local want="$1" what="$2" got
  shift 2
  got="$(cd "$repo" && env PATH="$work/bin-full:$PATH" GITHUB_REPOSITORY=owner/repo FAKE_HEAD="$sha_head" "$@" "$script" head-full-run 2>"$work/err.txt")" || got="exit $?"
  if [[ "$got" == "$want" ]] && { [[ -n "$want" ]] || grep -q -E "${WHY:-.}" "$work/err.txt"; }; then
    echo "ok   pass  head-full-run: $what"
  else
    echo "FAIL head-full-run: $what: got '$got', expected '$want'"
    sed 's/^/     | /' "$work/err.txt" | tail -5
    failures=$((failures + 1))
  fi
}
expect_full_run "https://x/1" "a successful run whose rest shard passed" \
  FAKE_RUNS="1 https://x/1" FAKE_JOBS_1="Changes (does the Swift package need testing?),Swift 6.4 (Linux) / campaigns-1,Swift 6.4 (Linux) / rest,Swift CI (gate),Timetable checkup / hong-kong-simple"
expect_full_run "https://x/1" "a successful run whose rest-1 shard passed (decision 620)" \
  FAKE_RUNS="1 https://x/1" FAKE_JOBS_1="Swift 6.4 (Linux) / campaigns-1,Swift 6.4 (Linux) / rest-1,Swift 6.4 (Linux) / rest-2,Swift CI (gate),Timetable checkup / hong-kong-simple"
expect_full_run "https://x/2" "the first full run among several" \
  FAKE_RUNS="1 https://x/1 2 https://x/2" FAKE_JOBS_1="Swift 6.4 (Linux) / selected-1,Swift CI (gate)" FAKE_JOBS_2="Swift 6.4 (Linux) / rest,Timetable checkup / hong-kong-simple"
WHY='No successful full' expect_full_run "" "a push run's full tier has no timetable checkup (DEBUG-154)" \
  FAKE_RUNS="1 https://x/1" FAKE_JOBS_1="Swift 6.4 (Linux) / campaigns-1,Swift 6.4 (Linux) / rest-1,Swift 6.4 (Linux) / rest-2,Swift CI (gate)"
WHY='No successful full' expect_full_run "" "a smaller tier's run is not full" \
  FAKE_RUNS="1 https://x/1" FAKE_JOBS_1="Swift 6.4 (Linux) / selected-1,Swift 6.4 (Linux) / selected-2,Swift CI (gate)"
WHY='No successful full' expect_full_run "" "a run that skipped the Swift jobs is not full" \
  FAKE_RUNS="1 https://x/1" FAKE_JOBS_1="Changes (does the Swift package need testing?),Swift CI (gate)"
WHY='No successful full' expect_full_run "" "no successful run of HEAD" FAKE_RUNS=""
WHY='Could not list' expect_full_run "" "the API failing: test everything" FAKE_RUNS="1 https://x/1" FAKE_GH_FAIL=1
WHY='GITHUB_REPOSITORY is not set' expect_full_run "" "no repository name: test everything" GITHUB_REPOSITORY=

# A pull request's tier (pr_plan). A small tree of test files, shaped like
# the real ones: a campaign whose static generator another campaign calls, a
# helper every campaign uses, a golden loader and the classes that read
# through it, a class another reads a save fixture through, a class that is
# not directly an XCTestCase, and one named only in another file's comments.
tree="$work/tree"
mkdir -p "$tree/Tests/GameCoreTests" "$tree/Tests/GamePresentationTests" "$tree/Tests/GamePresentationStandaloneTests"
cat >"$tree/Tests/GameCoreTests/PropertySupport.swift" <<'SWIFT'
import XCTest

func runCampaign(_ name: String, cases: Int, _ body: (Int) throws -> Void) rethrows -> Int { 0 }
SWIFT
cat >"$tree/Tests/GameCoreTests/LineDispatchPropertyTests.swift" <<'SWIFT'
@testable import GameCore
import XCTest

final class LineDispatchPropertyTests: XCTestCase {
    static func generate(_ count: Int) -> [Int] { [] }
    func testCampaign() throws { _ = try runCampaign("line.dispatch", cases: 4) { _ in } }
}
SWIFT
cat >"$tree/Tests/GameCoreTests/FlexDispatchPropertyTests.swift" <<'SWIFT'
@testable import GameCore
import XCTest

/// Uses the dispatch campaign's commands (LineDispatchPropertyTests).
final class FlexDispatchPropertyTests: XCTestCase {
    func testCampaign() throws {
        _ = try runCampaign("flex.dispatch", cases: 8) { _ in _ = LineDispatchPropertyTests.generate(70) }
    }

    func testSavable() throws {}
}

private struct Helper {}

private extension FlexDispatchPropertyTests {
    func local() {}
}
SWIFT
cat >"$tree/Tests/GameCoreTests/FreightTests.swift" <<'SWIFT'
@testable import GameCore
import XCTest

final class FreightTests: XCTestCase {
    func testCargo() {} // FlexDispatchPropertyTests does not use this
}

extension FreightTests {
    func testMore() {}
}
SWIFT
cat >"$tree/Tests/GameCoreTests/GoldenScenario.swift" <<'SWIFT'
import Foundation

struct GoldenScenario: Decodable {
    let name: String
    static func load() throws -> [GoldenScenario] { _ = GoldenScenarioFixtures.directory; return [] }
}

extension GoldenScenario: Equatable {}

extension GameTime {
    var minutes: Int64 { 0 }
}

enum GoldenScenarioFixtures {
    static let directory = URL(fileURLWithPath: #filePath)
        .appendingPathComponent("GoldenScenarios", isDirectory: true)
}
SWIFT
cat >"$tree/Tests/GameCoreTests/GoldenScenarioTests.swift" <<'SWIFT'
import XCTest

final class GoldenScenarioTests: XCTestCase {
    func testEveryFixture() throws { _ = try GoldenScenario.load() }
}
SWIFT
cat >"$tree/Tests/GameCoreTests/ReferenceWorldGoldenTests.swift" <<'SWIFT'
import XCTest

final class ReferenceWorldGoldenTests: XCTestCase {
    func testTheReferenceAgrees() throws { _ = try GoldenScenario.load().map(\.name) }
}
SWIFT
cat >"$tree/Tests/GameCoreTests/SavedGameTests.swift" <<'SWIFT'
import XCTest

final class SavedGameTests: XCTestCase {
    static let fixtures = URL(fileURLWithPath: #filePath).appendingPathComponent("SaveFixtures")
    func testEveryVersionLoads() {}
}
SWIFT
cat >"$tree/Tests/GameCoreTests/PassengerRoutesTests.swift" <<'SWIFT'
import XCTest

final class PassengerRoutesTests: XCTestCase {
    func testAnOldSave() throws { _ = SavedGameTests.fixtures.appendingPathComponent("v41.json") }
}
SWIFT
cat >"$tree/Tests/GameCoreTests/ShapeTests.swift" <<'SWIFT'
import XCTest

class ShapeTests: ShapeCase {
    func testShapes() {}
}
SWIFT
cat >"$tree/Tests/GameCoreTests/ReplayFixtureTests.swift" <<'SWIFT'
import XCTest

final class ReplayFixtureTests: XCTestCase {
    func testEveryReplay() { _ = "ReplayFixtures" }
}
SWIFT
cat >"$tree/Tests/GameCoreTests/ScheduledTrafficPropertyTests.swift" <<'SWIFT'
import XCTest

final class ScheduledTrafficPropertyTests: XCTestCase {
    func testCampaign() {}
}

final class ScheduledTrafficSecondHalfPropertyTests: XCTestCase {
    func testCampaign() {}
}
SWIFT
cat >"$tree/Tests/GameCoreTests/ServiceRepeatingPropertyTests.swift" <<'SWIFT'
import XCTest

final class ServiceRepeatingPropertyTests: XCTestCase {
    func testCampaign() {}
}
SWIFT
cat >"$tree/Tests/GameCoreTests/DeadlockPropertyTests.swift" <<'SWIFT'
import XCTest

final class DeadlockPropertyTests: XCTestCase {
    func testCampaign() {}
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/TourismSessionTests.swift" <<'SWIFT'
import XCTest

final class TourismSessionTests: XCTestCase {
    func testTheCatalogIsTheToolsFile() { _ = "tools/tourism-spots/taiwan_attractions.json" }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/FinanceHistoryTests.swift" <<'SWIFT'
import XCTest

@MainActor
final class FinanceHistoryTests: XCTestCase {
    func testBuckets() {}
}
SWIFT

# expect_plan <tier> <tests> <description> <path>...
expect_plan() {
  local want_tier="$1" want_tests="$2" what="$3" got
  shift 3
  got="$(cd "$tree" && printf '%s\n' "$@" | "$script" plan 2>"$work/err.txt")" || got="exit $?"
  if [[ "$(sed -n 's/^tier=//p' <<<"$got")" == "$want_tier" && "$(sed -n 's/^tests=//p' <<<"$got")" == "$want_tests" ]]; then
    echo "ok   pass  plan: $what -> $want_tier"
  else
    echo "FAIL plan: $what: expected tier $want_tier, tests '$want_tests'; got: $(tr '\n' ' ' <<<"$got")"
    sed 's/^/     | /' "$work/err.txt" | tail -8
    failures=$((failures + 1))
  fi
}
# Both of GamePresentation's test modules (decision 1967).
present='GamePresentationStandaloneTests.* GamePresentationTests.*'
# The pull requests of 2026-10-12, as they changed the files.
pr398=(Sources/GameCore/Freight/Freight.swift Tests/GameCoreTests/FreightTests.swift docs/ARCHITECTURE.md)
pr401=(Tests/GameCoreTests/FlexDispatchPropertyTests.swift)
pr403=(RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj RailwayGameApp/Views/AchievementsView.swift
  RailwayGameApp/Views/ContentView.swift Sources/GamePresentation/Achievements.swift
  Sources/GamePresentation/CompanyRank.swift Sources/GamePresentation/GameSession.swift
  Tests/GamePresentationTests/AchievementsTests.swift Tests/GamePresentationTests/BalanceReportTests.swift
  docs/ARCHITECTURE.md)
pr406=(RailwayGameApp/App/GameAudio.swift RailwayGameApp/Resources/Audio/refused.wav
  RailwayGameApp/Views/HUDView.swift Sources/GamePresentation/ListSearch.swift
  Tests/GamePresentationTests/ListSearchTests.swift docs/research/REFERENCE_PORT_INVENTORY.md
  tools/audio/README.md tools/audio/make_game_audio.py)
pr414=(Sources/GamePresentation/FinanceHistory.swift Sources/GamePresentation/StationMasterAdvice.swift
  Tests/GamePresentationTests/FinanceHistoryTests.swift Tests/GamePresentationTests/OnboardingTests.swift
  docs/ARCHITECTURE.md)
slim=(GoldenScenarios/city-requests.json GoldenScenarios/README.md)
expect_plan full "" "#398 (two lines of GameCore and a test)" "${pr398[@]}"
expect_plan tests-only FlexDispatchPropertyTests "#401 and #419 (a GameCore campaign file only)" "${pr401[@]}"
expect_plan presentation "$present" "#403 (GamePresentation and the app)" "${pr403[@]}"
expect_plan presentation "$present" "#406 (GamePresentation, the app, its sounds)" "${pr406[@]}"
expect_plan presentation "$present" "#414 (GamePresentation and its tests)" "${pr414[@]}"
expect_plan fixtures "GoldenScenarioTests ReferenceWorldGoldenTests" "#413's golden made smaller" "${slim[@]}"
expect_plan full "" "mixed: presentation and a campaign file run every shard" "${pr414[@]}" "${pr401[@]}"
expect_plan fixtures "FlexDispatchPropertyTests GoldenScenarioTests ReferenceWorldGoldenTests" "mixed: a fixture and a test file" "${slim[@]}" "${pr401[@]}"
expect_plan full "" "mixed: anything with GameCore is full" "${pr403[@]}" Sources/GameCore/World/GameWorld.swift
expect_plan none "" "docs, tools, the app's code and other workflows" docs/ROADMAP.md tools/golden-checks/city_requests.py \
  RailwayGameApp/Views/MapView.swift .github/workflows/ios-build.yml README.md
expect_plan none "" "Android app and Android-only JNI glue" Android/app/src/main/kotlin/Foo.kt Sources/GameCoreJNI/GameCoreJNI.c
expect_plan full "" "GameCoreC bridge remains full" Sources/GameCoreC/GameCoreC.swift
expect_plan tests-only FreightTests "a test file named only in another file's comments, with its own extension" Tests/GameCoreTests/FreightTests.swift
expect_plan full "" "a campaign whose static generator another campaign calls" Tests/GameCoreTests/LineDispatchPropertyTests.swift
expect_plan full "" "a helper other test files use" Tests/GameCoreTests/PropertySupport.swift
expect_plan full "" "a golden loader" Tests/GameCoreTests/GoldenScenario.swift
expect_plan full "" "a class that is not directly an XCTestCase" Tests/GameCoreTests/ShapeTests.swift
expect_plan full "" "a deleted or renamed test file" Tests/GameCoreTests/GoneTests.swift
expect_plan fixtures "PassengerRoutesTests SavedGameTests" "a save fixture, read through SavedGameTests.fixtures" SaveFixtures/v50-city-requests.json
expect_plan fixtures "ReplayFixtureTests" "a replay fixture" ReplayFixtures/kernel.json
expect_plan presentation "$present" "the app's bundled data" RailwayGameApp/Resources/RealWorld/taiwan_places.json
expect_plan full "" "the package, the CI scripts and ci.yml" Package.resolved .github/scripts/swift-shards.sh
expect_plan presentation "$present" "a Map3DMeshData file" Sources/Map3DMeshData/Map3DFukuokaDomeMesh.swift
expect_plan full "" "another test module" Tests/OtherTests/X.swift
expect_plan presentation "$present" "a tool's file a GamePresentation test reads" tools/tourism-spots/taiwan_attractions.json
# GamePresentation's second test module (decision 1967): its files, and a
# tool's file only it reads, run both modules, as the first one's do.
cat >"$tree/Tests/GamePresentationStandaloneTests/PostcardTests.swift" <<'SWIFT'
import XCTest

final class PostcardTests: XCTestCase {
    func testTheCards() { _ = "tools/postcards/cards.json" }
}
SWIFT
expect_plan presentation "$present" "a file of GamePresentation's second test module" Tests/GamePresentationStandaloneTests/PostcardTests.swift
expect_plan presentation "$present" "a deleted file of the second test module" Tests/GamePresentationStandaloneTests/GoneTests.swift
expect_plan presentation "$present" "a tool's file only the second test module reads" tools/postcards/cards.json
expect_plan full "" "a campaign file beside the second test module" Tests/GameCoreTests/ServiceRepeatingPropertyTests.swift \
  Tests/GamePresentationStandaloneTests/PostcardTests.swift
expect_plan tests-only ServiceRepeatingPropertyTests "one campaign file" Tests/GameCoreTests/ServiceRepeatingPropertyTests.swift
expect_plan full "" "a file of two campaigns, which one job cannot hold" Tests/GameCoreTests/ScheduledTrafficPropertyTests.swift
expect_plan tests-only DeadlockPropertyTests "another campaign file" Tests/GameCoreTests/DeadlockPropertyTests.swift
expect_plan full "" "two campaign files" Tests/GameCoreTests/ServiceRepeatingPropertyTests.swift Tests/GameCoreTests/DeadlockPropertyTests.swift
expect_plan full "" "a campaign file beside GamePresentation" Tests/GameCoreTests/ServiceRepeatingPropertyTests.swift "${pr414[@]}"
# Decision 1269: a file of the app outside its bundled data (its Swift code,
# the Metal shaders, the Xcode project) runs the GamePresentation tests that
# read it as text, by its path, a folder above it, the start of an
# interpolated path, or the end of its path from the file name on; none when
# no test reads it; full when a GameCore test does. #3276 changed only
# RailwayGameApp/Views, ran no Linux test, and main turned red on two source
# scans.
cat >"$tree/Tests/GamePresentationTests/ViewsScanTests.swift" <<'SWIFT'
import XCTest

final class ViewsScanTests: XCTestCase {
    func testEveryView() { _ = URL(fileURLWithPath: #filePath).appendingPathComponent("RailwayGameApp/Views") }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/ShaderScanTests.swift" <<'SWIFT'
import XCTest

final class ShaderScanTests: XCTestCase {
    func testTheShaders() { _ = Map3DSources.file("Map3DShaders.metal") }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/SpeakerScanTests.swift" <<'SWIFT'
import XCTest

final class SpeakerScanTests: XCTestCase {
    func testTheSpeaker() { _ = AppSources.root.appendingPathComponent("App/Speaker.swift") }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/ProjectScanTests.swift" <<'SWIFT'
import XCTest

final class ProjectScanTests: XCTestCase {
    func testBundled() { _ = "RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj" }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/PackScanTests.swift" <<'SWIFT'
import XCTest

final class PackScanTests: XCTestCase {
    func testEveryPack(part: String) { _ = "RailwayGameApp/AssetPacks/\(part).json" }
}
SWIFT
cat >"$tree/Tests/GameCoreTests/PlistScanTests.swift" <<'SWIFT'
import XCTest

final class PlistScanTests: XCTestCase {
    func testTheVersion() { _ = "RailwayGameApp/Info.plist" }
}
SWIFT
expect_plan presentation ViewsScanTests "an app view only (#3276)" RailwayGameApp/Views/MapView.swift
expect_plan presentation "ShaderScanTests ViewsScanTests" "the Metal shaders only" RailwayGameApp/Views/Map3D/Map3DShaders.metal
expect_plan presentation SpeakerScanTests "an app file a test names from its folder" RailwayGameApp/App/Speaker.swift
expect_plan presentation ProjectScanTests "the Xcode project only" RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj
expect_plan presentation PackScanTests "an app file a test reads through an interpolated path" RailwayGameApp/AssetPacks/kansai.json
# A reader in the second test module keeps the tier presentation, not full.
cat >"$tree/Tests/GamePresentationStandaloneTests/IconScanTests.swift" <<'SWIFT'
import XCTest

final class IconScanTests: XCTestCase {
    func testTheIcon() { _ = "RailwayGameApp/App/AppIcon.icon" }
}
SWIFT
expect_plan presentation IconScanTests "an app file the second test module reads (decision 1967)" RailwayGameApp/App/AppIcon.icon
expect_plan none "" "an app file no test reads" RailwayGameApp/App/GameAudio.swift
expect_plan none "" "unrelated docs" docs/foo.md
expect_plan presentation "ShaderScanTests SpeakerScanTests ViewsScanTests" "app files and docs together" \
  RailwayGameApp/Views/MapView.swift RailwayGameApp/Views/Map3D/Map3DShaders.metal RailwayGameApp/App/Speaker.swift docs/foo.md
expect_plan presentation "$present ViewsScanTests" "an app view beside GamePresentation" RailwayGameApp/Views/MapView.swift "${pr414[@]}"
expect_plan full "" "an app file a GameCore test reads" RailwayGameApp/Info.plist
# Gone again: the bundled data's rule (any GameCore test naming the app is
# full) would otherwise move every later Resources case.
rm "$tree/Tests/GameCoreTests/PlistScanTests.swift"
# Every path `relevant` counts runs some tests, and none it does not count does.
for path in Package.swift Sources/GameCore/World/GameWorld.swift Tests/GameCoreTests/FreightTests.swift \
  GoldenScenarios/line-dispatch.json SaveFixtures/v1-demo-90-minutes.json ReplayFixtures/kernel.json .github/workflows/ci.yml \
  .github/scripts/swift-shards-selftest.sh RailwayGameApp/Resources/RealWorld/taiwan_places.json \
  Sources/GamePresentation/GameSession.swift Sources/Map3DMeshData/Map3DFukuokaDomeMesh.swift \
  Tests/GamePresentationTests/FinanceHistoryTests.swift Tests/GamePresentationStandaloneTests/PostcardTests.swift \
  tools/tourism-spots/taiwan_attractions.json RailwayGameApp/Views/MapView.swift \
  RailwayGameApp/Views/Map3D/Map3DShaders.metal RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj; do
  tier="$(cd "$tree" && echo "$path" | "$script" plan 2>/dev/null | sed -n 's/^tier=//p')"
  if [[ "$(relevant "$path")" == true && -n "$tier" && "$tier" != none ]]; then
    echo "ok   pass  plan: $path is tested ($tier)"
  else
    echo "FAIL plan: $path: relevant $(relevant "$path"), tier '$tier'"
    failures=$((failures + 1))
  fi
done
# A part of a selection: each class in one part, heaviest first to the
# lightest part (unweighted classes count the same, in name order).
printf 'M.A/t1\nM.A/t2\nM.B/t\nM.C/t\nN.D/t\n' >"$work/parts.txt"
parts="$(for k in 1 2; do SELECTED_TESTS='M.* D' SELECTED_PART="$k/2" SWIFT_TEST_LIST_FILE="$work/parts.txt" "$script" select selected | tr '\n' ' '; echo; done)"
if [[ "$parts" == $'M.A/t1 M.A/t2 M.C/t \nM.B/t N.D/t ' ]]; then
  echo "ok   pass  selected parts split the classes"
else
  echo "FAIL selected parts: $parts"
  failures=$((failures + 1))
fi
# A weighted class (CLASS_WEIGHTS) fills a part of its own before the light
# ones share the others, and the parts still split the selection exactly.
printf 'M.A/t\nM.B/t\nM.C/t\nM.HighSpeedDemoTests/t1\nM.HighSpeedDemoTests/t2\nM.LineLossFixesTests/t\n' >"$work/weighted.txt"
parts="$(for k in 1 2 3; do SELECTED_TESTS='M.*' SELECTED_PART="$k/3" SWIFT_TEST_LIST_FILE="$work/weighted.txt" "$script" select selected | tr '\n' ' '; echo; done)"
if [[ "$parts" == $'M.HighSpeedDemoTests/t1 M.HighSpeedDemoTests/t2 \nM.LineLossFixesTests/t \nM.A/t M.B/t M.C/t ' ]]; then
  echo "ok   pass  selected parts follow the classes' weights"
else
  echo "FAIL selected weighted parts: $parts"
  failures=$((failures + 1))
fi

# GameCore classes a fixture directory adds to the GamePresentation tests are
# weighted too: the golden scenarios fill a part of their own, not the part
# of the light classes.
printf '%s\n' GameCoreTests.GoldenScenarioTests/t1 GameCoreTests.GoldenScenarioTests/t2 \
  GameCoreTests.ReservationShortcutTests/t GamePresentationTests.HighSpeedDemoTests/t \
  GamePresentationTests.A/t GamePresentationTests.B/t GamePresentationTests.C/t >"$work/fixture-parts.txt"
parts="$(for k in 1 2 3; do SELECTED_TESTS='GamePresentationTests.* GoldenScenarioTests ReservationShortcutTests' SELECTED_PART="$k/3" \
  SWIFT_TEST_LIST_FILE="$work/fixture-parts.txt" "$script" select selected | tr '\n' ' '; echo; done)"
if [[ "$parts" == $'GameCoreTests.GoldenScenarioTests/t1 GameCoreTests.GoldenScenarioTests/t2 \nGamePresentationTests.HighSpeedDemoTests/t \nGameCoreTests.ReservationShortcutTests/t GamePresentationTests.A/t GamePresentationTests.B/t GamePresentationTests.C/t ' ]]; then
  echo "ok   pass  selected parts weigh the GameCore classes a fixture adds"
else
  echo "FAIL selected parts with GameCore classes: $parts"
  failures=$((failures + 1))
fi
# Decision 620 / 1452 (CIOPT-35) / 1803 (CIOPT-41) / 2165 (CIOPT-46) / 2355
# (CIOPT-50): rest's twelve parts split rest exactly, each class in one part, a weighted class in a
# part of its own.
printf 'M.A/t\nM.B/t\nM.C/t\nM.D/t\nM.E/t\nM.F/t\nM.G/t\nM.H/t\nM.I/t\nM.J/t\nM.K/t\nM.L/t\nM.AirportLineWholeIslandTests/t1\nM.AirportLineWholeIslandTests/t2\nM.%s/t\n' "$("$script" classes | head -1)" >"$work/rest.txt"
rest_part_count="$("$script" shards | grep -c '^rest-')"
rest_all="$(SWIFT_TEST_LIST_FILE="$work/rest.txt" "$script" select rest | sort | tr '\n' ' ')"
rest_parts="$(for k in $(seq 1 "$rest_part_count"); do SWIFT_TEST_LIST_FILE="$work/rest.txt" "$script" select "rest-$k" | tr '\n' ' '; echo; done)"
rest_union="$(tr ' ' '\n' <<<"$rest_parts" | sed '/^$/d' | sort | tr '\n' ' ')"
if [[ "$rest_part_count" -eq 12 && "$rest_parts" == $'M.AirportLineWholeIslandTests/t1 M.AirportLineWholeIslandTests/t2 \nM.A/t M.L/t \nM.B/t \nM.C/t \nM.D/t \nM.E/t \nM.F/t \nM.G/t \nM.H/t \nM.I/t \nM.J/t \nM.K/t ' && "$rest_union" == "$rest_all" ]]; then
  echo "ok   pass  rest's parts split rest by the classes' weights"
else
  echo "FAIL rest parts (count=$rest_part_count): $rest_parts (rest: $rest_all)"
  failures=$((failures + 1))
fi
# Decision 1803 (CIOPT-41): CLASS_WEIGHT_PREFIXES gives an unweighted
# RealDepot* class a default weight of 200 (ahead of HighSpeedDemoTests 91),
# while an explicit CLASS_WEIGHTS entry (RealDepotPhase2hAlignmentTests 44)
# keeps its own weight rather than taking the prefix default.
printf 'M.Z/t\nM.AirportLineWholeIslandTests/t\nM.HighSpeedDemoTests/t\nM.RealDepotPhase2hAlignmentTests/t\nM.RealDepotFooAlignmentTests/t\n' >"$work/prefix-weights.txt"
prefix_parts="$(for k in 1 2 3; do SELECTED_TESTS='M.*' SELECTED_PART="$k/3" SWIFT_TEST_LIST_FILE="$work/prefix-weights.txt" "$script" select selected | tr '\n' ' '; echo; done)"
if [[ "$prefix_parts" == $'M.RealDepotFooAlignmentTests/t \nM.HighSpeedDemoTests/t \nM.AirportLineWholeIslandTests/t M.RealDepotPhase2hAlignmentTests/t M.Z/t ' ]]; then
  echo "ok   pass  prefix default weight separates unweighted RealDepot classes without overriding explicit weights"
else
  echo "FAIL prefix default weight parts: $prefix_parts"
  failures=$((failures + 1))
fi
# Decision 2355 (CIOPT-50) & 2465 (CIOPT-53): so does a Map3DDecision*
# landmark class (130), under an explicit weight
# (Map3DDecision2324LandmarksTests, 131) and over a mid-weight class
# (Map3DBeitunMainStationTests, 105) and the default.
printf 'M.Map3DDecision2324LandmarksTests/t\nM.Map3DDecisionFooTests/t\nM.Map3DBeitunMainStationTests/t\nM.Z/t\n' >"$work/landmark-weights.txt"
landmark_parts="$(for k in 1 2 3; do SELECTED_TESTS='M.*' SELECTED_PART="$k/3" SWIFT_TEST_LIST_FILE="$work/landmark-weights.txt" "$script" select selected | tr '\n' ' '; echo; done)"
if [[ "$landmark_parts" == $'M.Map3DDecision2324LandmarksTests/t \nM.Map3DDecisionFooTests/t \nM.Map3DBeitunMainStationTests/t M.Z/t ' ]]; then
  echo "ok   pass  prefix default weight covers a landmark class no weight names yet"
else
  echo "FAIL landmark prefix weight parts: $landmark_parts"
  failures=$((failures + 1))
fi
# Decision 1832 (CIOPT-40): the classes added since decision 1686 are
# weighted, so a slow one fills a part of its own, and a RealDepot* class that
# is quick or skips counts what it takes, not the prefix default of 200.
printf 'M.HighSpeedDemoTests/t\nM.LineLossFixesTests/t\nM.Map3DStudioStationPlacementTests/t\nM.RealDepotKitPlacementTests/t\nM.RealDepotPhase2gAlignmentTests/t\nM.RealDepotTrackDumpTests/t\n' >"$work/new-weights.txt"
new_parts="$(for k in 1 2 3; do SELECTED_TESTS='M.*' SELECTED_PART="$k/3" SWIFT_TEST_LIST_FILE="$work/new-weights.txt" "$script" select selected | tr '\n' ' '; echo; done)"
if [[ "$new_parts" == $'M.Map3DStudioStationPlacementTests/t \nM.HighSpeedDemoTests/t \nM.LineLossFixesTests/t M.RealDepotKitPlacementTests/t M.RealDepotPhase2gAlignmentTests/t M.RealDepotTrackDumpTests/t ' ]]; then
  echo "ok   pass  the classes added since decision 1686 are dealt by their weights"
else
  echo "FAIL new classes' parts: $new_parts"
  failures=$((failures + 1))
fi
# The weights are a data file of their own (decision 2449): every line of its
# table is Class:seconds, names its class once (of two entries deal_part takes
# the last, and time_warnings reads both) and stands in the order of the
# names, so two pull requests that add a class each seldom touch the same place.
# weights_problems <file>: what is wrong with its table, or nothing.
weights_problems() {
  local entries bad twice order
  entries="$(sed -n '/^CLASS_WEIGHTS="$/,/^"$/p' "$1" | sed -e '1d' -e '$d')"
  [[ "$(wc -l <<<"$entries")" -gt 500 ]] || echo "fewer than 500 weights"
  bad="$(grep -v -x -E '[A-Za-z0-9_]+:[1-9][0-9]*' <<<"$entries" || true)"
  [[ -z "$bad" ]] || echo "not Class:seconds: $(tr '\n' ' ' <<<"$bad")"
  twice="$(cut -d: -f1 <<<"$entries" | LC_ALL=C sort | uniq -d)"
  [[ -z "$twice" ]] || echo "named twice: $(tr '\n' ' ' <<<"$twice")"
  order="$(cut -d: -f1 <<<"$entries" | LC_ALL=C sort -c 2>&1 || true)"
  [[ -z "$order" ]] || echo "out of order (LC_ALL=C sort by name): $order"
}
weights_file="$(dirname "$script")/swift-shards-weights.sh"
problems="$(weights_problems "$weights_file")"
if [[ -z "$problems" ]]; then
  echo "ok   pass  CLASS_WEIGHTS names each class once, in order, with its seconds"
else
  echo "FAIL $weights_file: $problems"
  failures=$((failures + 1))
fi
# The check sees each mistake: a table with it is refused, for that reason.
broken_weights() {
  local what="$1" why="$2" got
  got="$(weights_problems "$work/broken-weights.sh")"
  if [[ "$got" == "$why"* && "$(wc -l <<<"$got")" -eq 1 ]]; then
    echo "ok   fail  $what"
  else
    echo "FAIL $what: expected '$why', got '$got'"
    failures=$((failures + 1))
  fi
}
sed 's/^HighSpeedDemoTests:.*/HighSpeedDemoTests: 169/' "$weights_file" >"$work/broken-weights.sh"
broken_weights "a weight in another form is refused" "not Class:seconds: HighSpeedDemoTests: 169"
awk '{ print } /^HighSpeedDemoTests:/ { print "HighSpeedDemoTests:1" }' "$weights_file" >"$work/broken-weights.sh"
broken_weights "a class weighed twice is refused" "named twice: HighSpeedDemoTests"
awk '/^"$/ { print "AaaTests:1" } { print }' "$weights_file" >"$work/broken-weights.sh"
broken_weights "a weight added at the end, out of order, is refused" "out of order"
# The file only sets the three names, and the shard script no longer does, so
# there is one place to edit; the script deals by what the file says.
# shellcheck disable=SC2016 # expanded by the inner bash
weights_set="$(env -i "$BASH" -c 'before="$(compgen -v)"; source "$1"; comm -13 <(sort <<<"$before") <(compgen -v | sort) | grep -v -x -E "before|_|BASH_.*|PIPESTATUS" | tr "\n" " "' _ "$weights_file")"
if [[ "$weights_set" == "CLASS_WEIGHTS CLASS_WEIGHT_DEFAULT CLASS_WEIGHT_PREFIXES " ]] &&
  ! grep -q -E '^CLASS_WEIGHT(S|_DEFAULT|_PREFIXES)="?[A-Za-z0-9]' "$script"; then
  echo "ok   pass  the weights are set in swift-shards-weights.sh alone"
else
  echo "FAIL swift-shards-weights.sh sets [$weights_set], or swift-shards.sh sets a weight itself"
  failures=$((failures + 1))
fi
weight_entries="$(sed -n '/^CLASS_WEIGHTS="$/,/^"$/p' "$weights_file" | sed -e '1d' -e '$d')"
# ios-build.yml and ui-gate.py leave out the shard scripts by name; the
# weights must stay among them, or a weight alone would start the macOS build.
# Its paths-ignore pattern is swift-shards*.sh.
ios_pattern="$(sed -n -E 's/^ *- "(\.github\/scripts\/swift-shards[^"]*)"$/\1/p' "$(dirname "$script")/../workflows/ios-build.yml")"
# shellcheck disable=SC2254 # the pattern is one on purpose
case ".github/scripts/${weights_file##*/}" in
  ${ios_pattern:-none}) echo "ok   pass  a change of the weights alone does not start the iOS build" ;;
  *)
    echo "FAIL ios-build.yml's paths-ignore ('$ios_pattern') does not cover ${weights_file##*/}"
    failures=$((failures + 1)) ;;
esac
# The campaigns are named by hand, so nothing evens them out: by their weights
# none may go past the campaigns' average by more than a quarter (campaigns-3
# was 1.38 times it before decision 1832, and 10 s from its time limit).
campaign_loads="$(sed -n -E 's/^ *(campaigns-[0-9]+)\) echo "([^"]*)".*/\1 \2/p' "$script" |
  awk -v weights="$(tr '\n' ' ' <<<"$weight_entries")" '
    BEGIN { n = split(weights, pairs, " "); for (i = 1; i <= n; i++) { split(pairs[i], pair, ":"); weight[pair[1]] = pair[2] } }
    { load = 0; for (i = 2; i <= NF; i++) load += ($i in weight) ? weight[$i] : 1
      total += load; if (load > most) { most = load; name = $1 } }
    END { printf "%d %s %d %d %s\n", NR, name, most, total / NR, (most * 4 <= total / NR * 5) ? "even" : "uneven" }')"
if [[ "$campaign_loads" == "$("$script" shards | grep -c '^campaigns-') "*" even" ]]; then
  echo "ok   pass  no campaign weighs a quarter more than the average ($campaign_loads)"
else
  echo "FAIL campaigns' weights (campaigns, heaviest, its weight, average): $campaign_loads. Move a class to a lighter campaign in classes_of."
  failures=$((failures + 1))
fi
# Decision 2449 (CIOPT-52): these two shared-station classes together made
# campaigns-2 the heaviest campaign. Each is named once, and not together.
campaigns_of() { sed -n -E 's/^ *(campaigns-[0-9]+)\) echo "([^"]*)".*/\1 \2 /p' "$script" | grep " $1 " | cut -d' ' -f1; }
sanyo_shard="$(campaigns_of SharedStationLayoutSanyoTests)"
kyushu_shard="$(campaigns_of SharedStationLayoutKyushuTests)"
if [[ "$sanyo_shard" =~ ^campaigns-[0-9]+$ && "$kyushu_shard" =~ ^campaigns-[0-9]+$ && "$sanyo_shard" != "$kyushu_shard" ]]; then
  echo "ok   pass  the Sanyo and Kyushu shared-station classes are in two campaigns ($sanyo_shard, $kyushu_shard)"
else
  echo "FAIL SharedStationLayoutSanyoTests is in [$sanyo_shard], SharedStationLayoutKyushuTests in [$kyushu_shard]"
  failures=$((failures + 1))
fi
SELECTED_TESTS='GoneTests' WHY='GoneTests has no tests' expect fail "a selected class that does not exist fails" "$script" run selected
SELECTED_TESTS='UnitTests GamePresentationTests.*' expect pass "a selection runs exactly its tests" "$script" run selected
SELECTED_TESTS='GamePresentationTests.*' SELECTED_PART=1/2 expect pass "a part of a selection runs exactly its tests" "$script" run selected
# Decision 1967: the presentation tier's selection is both modules. Each runs,
# neither name catches the other, the parts split the two exactly, and a
# test of the second that does not run fails the job.
SELECTED_TESTS="$present" expect pass "both GamePresentation test modules run exactly their tests" "$script" run selected
SELECTED_TESTS='GamePresentationStandaloneTests.*' expect pass "the second GamePresentation test module runs alone" "$script" run selected
FAKE_MODE=drop SELECTED_TESTS='GamePresentationStandaloneTests.*' WHY='not the tests the shard selects' \
  expect fail "a test of the second module that does not run fails the selection" "$script" run selected
grep -v '^GamePresentationStandaloneTests\.' "$work/list.txt" >"$work/one-module.txt"
SWIFT_TEST_LIST_FILE="$work/one-module.txt" SELECTED_TESTS="$present" WHY='Module GamePresentationStandaloneTests has no tests' \
  expect fail "the second module missing from the build fails the selection" "$script" run selected
presentation_ids="$(grep -E '^GamePresentation(Standalone)?Tests\.' "$work/list.txt" | sort)"
part_ids="$(for k in 1 2 3; do SELECTED_TESTS="$present" SELECTED_PART="$k/3" SWIFT_TEST_LIST_FILE="$work/list.txt" "$script" select selected; done | sort)"
first_ids="$(SELECTED_TESTS='GamePresentationTests.*' SWIFT_TEST_LIST_FILE="$work/list.txt" "$script" select selected | sort)"
rest_ids="$(SWIFT_TEST_LIST_FILE="$work/list.txt" "$script" select rest | grep -c '^GamePresentationStandaloneTests\.')"
if [[ "$part_ids" == "$presentation_ids" && "$first_ids" == "$(grep '^GamePresentationTests\.' <<<"$presentation_ids")" && "$rest_ids" == 1 ]]; then
  echo "ok   pass  parts split the two GamePresentation test modules exactly, and rest runs the second's classes"
else
  echo "FAIL parts of the two GamePresentation test modules: $(tr '\n' ' ' <<<"$part_ids"); the first alone: $(tr '\n' ' ' <<<"$first_ids"); of the second in rest: $rest_ids"
  failures=$((failures + 1))
fi
# The real package: every GamePresentation test target of Package.swift is one
# the two scripts know, so a third one cannot be left out of the tier.
root="$(cd "$(dirname "$script")/../.." && pwd)"
package_modules="$(sed -n -E 's/^ *\.testTarget\(name: "(GamePresentation[A-Za-z0-9]*)".*/\1/p' "$root/Package.swift" | sort | tr '\n' ' ')"
shard_modules="$(sed -n -E 's/^PRESENTATION_MODULES=\((.*)\)$/\1/p' "$script" | tr ' ' '\n' | sort | tr '\n' ' ')"
python_modules="$(sed -n -E 's/^PRESENTATION_MODULES = \((.*)\)$/\1/p' "$(dirname "$script")/affected-tests.py" | tr -d '", ' | sed 's/Tests/Tests\n/g' | sed '/^$/d' | sort | tr '\n' ' ')"
if [[ -n "$package_modules" && "$package_modules" == "$shard_modules" && "$package_modules" == "$python_modules" ]]; then
  echo "ok   says  the scripts name every GamePresentation test target ($package_modules)"
else
  echo "FAIL GamePresentation's test targets: Package.swift has '$package_modules', swift-shards.sh '$shard_modules', affected-tests.py '$python_modules'"
  failures=$((failures + 1))
fi
# A warning, not a failure: a test target near the size whose
# test_entry_point.swift no runner can type-check (decision 1967's table).
target_classes() { grep -rhE '^(@[A-Za-z]+ +)*((public|open|final) +)*class +[A-Za-z0-9_]+ *: *XCTestCase' "$1" | wc -l | tr -d ' '; }
for module in "$root"/Tests/*Tests; do
  count="$(target_classes "$module")"
  ((count < 1000)) || echo "::warning title=${module##*/} has $count test classes::Type-checking a test target's entry point on Linux takes about 2.7 GB at 800 classes, 6.4 at 1,200 and 14 to 16 at 1,568 (decision 1967). Put new test files in another target, or split this one."
done
FAKE_MODE=drop SELECTED_TESTS='UnitTests' WHY='not the tests the shard selects' expect fail "a selected test that does not run fails the selection" "$script" run selected

# ci.yml's decision (decide): a push to main and a manual run are full
# whenever the Swift jobs run, a pull request runs its tier unless labelled
# full-ci. In the same tree as the plans above.
full_matrix="$("$script" matrix)"
# expect_decision <swift> <tier> <matrix: full, none, or a jq-free fragment
# the matrix= and tests= lines must contain> <description> <VAR=value...> -- <path>...
expect_decision() {
  local want_swift="$1" want_tier="$2" want_matrix="$3" what="$4" got matrix ok=true
  shift 4
  local -a vars=()
  while [[ $# -gt 0 && "$1" != -- ]]; do vars+=("$1"); shift; done
  shift
  got="$(cd "$tree" && printf '%s\n' "$@" | env "${vars[@]}" "$script" decide 2>"$work/err.txt")" || got="exit $?"
  matrix="$(sed -n 's/^matrix=//p' <<<"$got")"
  [[ "$(sed -n 's/^swift=//p' <<<"$got")" == "$want_swift" && "$(sed -n 's/^tier=//p' <<<"$got")" == "$want_tier" ]] || ok=false
  case "$want_matrix" in
    full) [[ "$matrix" == "$full_matrix" && "$got" == *$'\ntests=\n'* ]] || ok=false ;;
    none) ;;
    *) [[ "$got" == *"$want_matrix"* && "$matrix" != *tests* && "$matrix" != "$full_matrix" ]] || ok=false ;;
  esac
  if [[ "$ok" == true ]]; then
    echo "ok   pass  decide: $what -> $want_tier"
  else
    echo "FAIL decide: $what: expected swift $want_swift, tier $want_tier, matrix $want_matrix; got: $(tr '\n' ' ' <<<"$got")"
    sed 's/^/     | /' "$work/err.txt" | tail -5
    failures=$((failures + 1))
  fi
}
expect_decision true full full "a push to main of GameCore" EVENT=push LISTED=true -- Sources/GameCore/World/GameWorld.swift
# A push to main runs the tier of its files, as a pull request does (decision 413).
expect_decision true presentation $'{"shard":"selected-24","part":"24/24"}]}\ntests=GamePresentationStandaloneTests.* GamePresentationTests.*\n' \
  "a push to main of GamePresentation runs it in 24 parts" EVENT=push LISTED=true -- "${pr414[@]}"
expect_decision true tests-only $'{"include":[{"shard":"selected","part":"1/1"}]}\ntests=FlexDispatchPropertyTests\n' \
  "a push to main of one test file runs its classes" EVENT=push LISTED=true -- "${pr401[@]}"
expect_decision true presentation 'GamePresentationTests' "a push to main does not read labels" EVENT=push LISTED=true \
  LABELS="full-ci" -- "${pr414[@]}"
expect_decision false none none "a push to main of docs skips" EVENT=push LISTED=true -- docs/ROADMAP.md
expect_decision true full full "a push to main whose files could not be listed" EVENT=push LISTED=false --
expect_decision true full full "a manual run" EVENT=workflow_dispatch LISTED=false --
expect_decision true full full "the nightly run" EVENT=schedule LISTED=false --
expect_decision true full full "the nightly run, even with files listed" EVENT=schedule LISTED=true -- "${pr414[@]}"
expect_decision true presentation $'{"shard":"selected-24","part":"24/24"}]}\ntests=GamePresentationStandaloneTests.* GamePresentationTests.*\n' \
  "a pull request of GamePresentation runs it in 24 parts" EVENT=pull_request LISTED=true -- "${pr414[@]}"
expect_decision true tests-only $'{"include":[{"shard":"selected","part":"1/1"}]}\ntests=FlexDispatchPropertyTests\n' \
  "a pull request of one campaign file" EVENT=pull_request LISTED=true -- "${pr401[@]}"
expect_decision true full full "a pull request labelled full-ci" EVENT=pull_request LISTED=true LABELS="full-ci" -- "${pr414[@]}"
expect_decision true full full "a pull request with full-ci among other labels" EVENT=pull_request LISTED=true \
  LABELS=$'bug\nfull-ci documentation' -- "${pr401[@]}"
expect_decision true full full "a pull request labelled full-ci with only docs" EVENT=pull_request LISTED=true LABELS="full-ci" -- docs/ROADMAP.md
expect_decision true presentation 'GamePresentationTests' "a label that only looks like full-ci" EVENT=pull_request LISTED=true \
  LABELS="no-full-ci full-cid" -- "${pr414[@]}"
expect_decision false none none "a pull request of docs skips" EVENT=pull_request LISTED=true -- docs/ROADMAP.md README.md
# Decision 1269: a pull request or push of the app's code alone runs the
# source scans that read it, in one job; an app file nothing reads skips.
expect_decision true presentation $'{"include":[{"shard":"selected","part":"1/1"}]}\ntests=ViewsScanTests\n' \
  "a pull request of an app view only runs the tests that read it (#3276)" EVENT=pull_request LISTED=true -- RailwayGameApp/Views/MapView.swift
expect_decision true presentation $'{"include":[{"shard":"selected","part":"1/1"}]}\ntests=ShaderScanTests ViewsScanTests\n' \
  "a push to main of the Metal shaders only" EVENT=push LISTED=true -- RailwayGameApp/Views/Map3D/Map3DShaders.metal
expect_decision false none none "a pull request of an app file nothing reads skips" EVENT=pull_request LISTED=true -- \
  RailwayGameApp/App/GameAudio.swift docs/foo.md
expect_decision true full full "a pull request whose files could not be listed" EVENT=pull_request LISTED=false --

# Decision 1017: a pull request that changes only the release notes (the
# entries of WhatsNew.swift, WhatsNewNext's lines, the What to Test text)
# is tier notes and runs only the tests that read them; one that also
# changes code beside the entries runs its usual tier, and so do full-ci
# and a push to main. release-notes-only.py's own cases first.
if python3 -I "$(dirname "$script")/release-notes-only.py" --selftest >"$work/notes-selftest.txt" 2>&1; then
  echo "ok   pass  release-notes-only.py --selftest"
else
  echo "FAIL release-notes-only.py --selftest"
  sed 's/^/     | /' "$work/notes-selftest.txt" | grep -v '| ok ' | tail -10
  failures=$((failures + 1))
fi
notes_tests="$(sed -n 's/^NOTES_TESTS="\(.*\)"$/\1/p' "$script")"
# Decision 2307: that tier also takes the Japanese of the release notes'
# lines, so every test class that reads the whole translation tables, by
# their files or row by row, is in it.
checkout="$(cd "$(dirname "$script")/../.." && pwd)"
table_readers="$(cd "$checkout" && grep -rlE 'GamePresentation/Translations|japaneseSource|japanese\.entries|table\.entries' \
  Tests/GamePresentationTests Tests/GamePresentationStandaloneTests | sed -e 's|.*/||' -e 's|\.swift$||' | sort)"
table_missing=""
for class in $table_readers WhatsNewTests MoneyTextSourceTests; do
  [[ " $notes_tests " == *" $class "* ]] || table_missing+=" $class"
done
if [[ "$(wc -w <<<"$table_readers")" -ge 3 && -z "$table_missing" ]]; then
  echo "ok   pass  the notes tier runs the tests of the whole translation tables"
else
  echo "FAIL NOTES_TESTS lacks:$table_missing (readers found: $(tr '\n' ' ' <<<"$table_readers"))"
  failures=$((failures + 1))
fi
notes="$work/notes-repo"
mkdir -p "$notes/Sources/GamePresentation/WhatsNewNext/new"
notes_file() {
  printf '%s\n' 'public enum WhatsNew {' '    public static let entries: [Entry] = [' "$@" '    ]' '' \
    '    public static var edition: String? { entries.first?.id }' '}'
}
notes_file '        Entry(' '            id: "one",' '            items: [],' '            fixes: []' '        ),' \
  >"$notes/Sources/GamePresentation/WhatsNew.swift"
printf 'en: A.\nzh: 甲。\n' >"$notes/Sources/GamePresentation/WhatsNewNext/new/2026-11-26-a.txt"
printf 'old\n' >"$notes/what-to-test.md"
git -C "$notes" init -q
git -C "$notes" add -A
git -C "$notes" -c user.name=t -c user.email=t@t commit -q -m base
notes_file '        Entry(' '            id: "two",' '            items: [' '                Line(' \
  '                    english: "A.",' '                    chinese: "甲。"' '                ),' '            ],' \
  '            fixes: []' '        ),' '        Entry(' '            id: "one",' '            items: [],' \
  '            fixes: []' '        ),' >"$notes/Sources/GamePresentation/WhatsNew.swift"
rm "$notes/Sources/GamePresentation/WhatsNewNext/new/2026-11-26-a.txt"
git -C "$notes" add -A
git -C "$notes" -c user.name=t -c user.email=t@t commit -q -m release
sed 's/entries.first?.id/entries.last?.id/' "$notes/Sources/GamePresentation/WhatsNew.swift" >"$work/notes-code.swift"
# expect_notes <want: notes or not-notes> <description> <VAR=value...>
expect_notes() {
  local want="$1" what="$2" got tier
  shift 2
  got="$(cd "$notes" && git diff --no-renames --name-only HEAD^1 HEAD | env "$@" "$script" decide 2>"$work/err.txt")" || got="exit $?"
  tier="$(sed -n 's/^tier=//p' <<<"$got")"
  if [[ "$want" == notes && "$tier" == notes && "$got" == *$'"part":"1/1"}]}\n'"tests=$notes_tests"$'\n'* && "$got" == *swift=true* ]] \
    || [[ "$want" == not-notes && -n "$tier" && "$tier" != notes ]]; then
    echo "ok   pass  decide: $what -> ${tier}"
  else
    echo "FAIL decide: $what: expected $want; got: $(tr '\n' ' ' <<<"$got")"
    sed 's/^/     | /' "$work/err.txt" | tail -5
    failures=$((failures + 1))
  fi
}
expect_notes notes "a pull request of the release notes alone" EVENT=pull_request LISTED=true NOTES_BASE=HEAD^1
expect_notes not-notes "the release notes without NOTES_BASE" EVENT=pull_request LISTED=true
expect_notes not-notes "the release notes labelled full-ci" EVENT=pull_request LISTED=true LABELS=full-ci NOTES_BASE=HEAD^1
expect_notes not-notes "a push to main of the release notes" EVENT=push LISTED=true NOTES_BASE=HEAD^1
# The same with the line's Japanese in its table (decision 2307); what else
# in a table is refused is release-notes-only.py's own cases.
mkdir -p "$notes/Sources/GamePresentation/Translations"
japanese_file() {
  printf '%s\n' 'extension TranslationTable {' '    static let japaneseSource_A_C = #"""' "$@" '"""#' '}' \
    >"$notes/Sources/GamePresentation/Translations/Japanese_A_C.swift"
}
git -C "$notes" checkout -q -b japanese HEAD^1
japanese_file $'Build\t建設'
git -C "$notes" add -A
git -C "$notes" -c user.name=t -c user.email=t@t commit -q --amend -m base
git -C "$notes" checkout -q - -- Sources/GamePresentation/WhatsNew.swift
japanese_file $'A.\t甲です。' $'Build\t建設'
git -C "$notes" add -A
git -C "$notes" -c user.name=t -c user.email=t@t commit -q -m release
expect_notes notes "the release notes with their Japanese" EVENT=pull_request LISTED=true NOTES_BASE=HEAD^1
git -C "$notes" checkout -q -
cp "$work/notes-code.swift" "$notes/Sources/GamePresentation/WhatsNew.swift"
git -C "$notes" -c user.name=t -c user.email=t@t commit -q -a --amend -m release
expect_notes not-notes "the release notes beside code outside the entries" EVENT=pull_request LISTED=true NOTES_BASE=HEAD^1

# A pull request's narrowed tier (decision 1012, affected-tests.py): the
# classes whose code names what a changed source file declares, the helpers
# that do and their users, and the smoke classes (here GoldenScenarioTests,
# ReplayFixtureTests and SavedGameTests of the tree above); the broad tier
# when that cannot be followed or is not under half of it. A push to main
# keeps the broad tier. Map3DFarViewTests (375 s) makes the broad tier
# heavy enough to undercut.
mkdir -p "$tree/Sources/GamePresentation"
cat >"$tree/Sources/GamePresentation/TrainPack.swift" <<'SWIFT'
/// The pack of extra trains.
public struct TrainPack {
    public var isUnlocked: Bool
    private var cache = 0
}

extension Map3DScene {
    func drawPackTrains() {}
}
SWIFT
cat >"$tree/Sources/GamePresentation/MatchOperator.swift" <<'SWIFT'
public func ~= (pattern: TrainKind, value: Int) -> Bool { false }
SWIFT
cat >"$tree/Sources/GamePresentation/Catalogue.swift" <<'SWIFT'
enum Catalogue {
    static let file = "Catalogue/stations.json"
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/TrainPackTests.swift" <<'SWIFT'
@testable import GamePresentation
import XCTest

final class TrainPackTests: XCTestCase {
    func testTheLock() { XCTAssertTrue(TrainPack(isUnlocked: true).isUnlocked) }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/PackSupport.swift" <<'SWIFT'
@testable import GamePresentation

func packedSession() -> Int { _ = TrainPack(isUnlocked: false); return 0 }

func unrelatedHelper() -> Int { 1 }
SWIFT
cat >"$tree/Tests/GamePresentationTests/PackUserTests.swift" <<'SWIFT'
import XCTest

final class PackUserTests: XCTestCase {
    func testThroughTheHelper() { XCTAssertEqual(packedSession(), 0) }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/CatalogueTests.swift" <<'SWIFT'
import XCTest

final class CatalogueTests: XCTestCase {
    private func load() -> String { Catalogue.file }
    func testItLoads() { XCTAssertFalse(load().isEmpty) }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/Map3DFarViewTests.swift" <<'SWIFT'
import XCTest

/// Calls unrelatedHelper only, and names a pack in a comment: TrainPack.
final class Map3DFarViewTests: XCTestCase {
    func testFar() { XCTAssertEqual(unrelatedHelper(), 1) }
}
SWIFT
mkdir -p "$tree/Sources/GameCore" "$tree/Sources/GamePresentation/Scan"
cat >"$tree/Sources/GameCore/Scan.swift" <<'SWIFT'
public struct ScanThing {}
SWIFT
cat >"$tree/Sources/GamePresentation/Scan/Scanned.swift" <<'SWIFT'
public struct ScannedThing {}
SWIFT
cat >"$tree/Tests/GamePresentationTests/SourceScanTests.swift" <<'SWIFT'
import XCTest

final class SourceScanTests: XCTestCase {
    func testNoPrint() { _ = "Sources/GamePresentation/Scan" }
}
SWIFT
cat >"$tree/Sources/GamePresentation/Ledger.swift" <<'SWIFT'
public struct LedgerBook {}
SWIFT
cat >"$tree/Tests/GamePresentationTests/LedgerTests.swift" <<'SWIFT'
import XCTest

/// Checks two halves share; swift test lists them under the halves only.
class LedgerChecks: XCTestCase {
    func checkTheBook() { _ = LedgerBook() }
}

final class LedgerFirstHalfTests: LedgerChecks {
    func testFirst() { checkTheBook() }
}

final class LedgerSecondHalfTests: LedgerChecks {
    func testSecond() { checkTheBook() }
}
SWIFT
mkdir -p "$tree/Sources/Map3DMeshData"
cat >"$tree/Sources/Map3DMeshData/Map3DTowerMesh.swift" <<'SWIFT'
public enum Map3DTowerMesh {
    public static let encoded: [String: String] = [:]
}
SWIFT
cat >"$tree/Sources/GamePresentation/Map3DTower.swift" <<'SWIFT'
import Map3DMeshData

enum Map3DTower {}

extension Map3DTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DTowerMesh.encoded }
}
SWIFT
cat >"$tree/Tests/GamePresentationTests/Map3DTowerTests.swift" <<'SWIFT'
@testable import GamePresentation
import XCTest

final class Map3DTowerTests: XCTestCase {
    func testTower() { XCTAssertNotNil(Map3DTower.encoded) }
}
SWIFT
smoke='GoldenScenarioTests ReplayFixtureTests SavedGameTests'
expect_decision true affected $'\n'"tests=GoldenScenarioTests Map3DTowerTests ReplayFixtureTests SavedGameTests"$'\n' \
  "a Map3DMeshData file narrows through its GamePresentation owner (decision 1220)" \
  EVENT=pull_request LISTED=true -- Sources/Map3DMeshData/Map3DTowerMesh.swift
expect_decision true affected $'{"include":[{"shard":"selected","part":"1/1"}]}\ntests=GoldenScenarioTests PackUserTests ReplayFixtureTests SavedGameTests TrainPackTests\n' \
  "a pull request of a source file runs the tests that name it, through a helper too" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/TrainPack.swift docs/ROADMAP.md
expect_decision true affected $'\n'"tests=CatalogueTests $smoke TrainPackTests"$'\n' \
  "a pull request of a changed test file and bundled data a source file names" \
  EVENT=pull_request LISTED=true -- Tests/GamePresentationTests/TrainPackTests.swift RailwayGameApp/Resources/Catalogue/stations.json
expect_decision true affected $'\n'"tests=GoldenScenarioTests ReplayFixtureTests SavedGameTests SourceScanTests"$'\n' \
  "a test that reads a source folder by its path runs when a file in it changes" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/Scan/Scanned.swift
# Decision 1967: names are followed between GamePresentation's two test
# modules' files and its sources alike, and the broad tier the selection is
# weighed against is both modules.
cat >"$tree/Tests/GamePresentationStandaloneTests/PackPostcardTests.swift" <<'SWIFT'
@testable import GamePresentation
import XCTest

final class PackPostcardTests: XCTestCase {
    func testTheCatalogue() { XCTAssertNotNil(Catalogue.self) }
}
SWIFT
expect_decision true affected $'\n'"tests=GoldenScenarioTests PackPostcardTests ReplayFixtureTests SavedGameTests"$'\n' \
  "a changed file of the second GamePresentation test module runs its classes" \
  EVENT=pull_request LISTED=true -- Tests/GamePresentationStandaloneTests/PackPostcardTests.swift
expect_decision true affected $'\n'"tests=CatalogueTests GoldenScenarioTests PackPostcardTests ReplayFixtureTests SavedGameTests"$'\n' \
  "a source file reaches the tests that name it in both GamePresentation test modules" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/Catalogue.swift
rm "$tree/Tests/GamePresentationStandaloneTests/PackPostcardTests.swift"
# Decision 1012's later note (CIOPT-17 item 2): a full tier is not narrowed,
# so a GameCore change runs every shard on its pull request, even when its
# names reach only a few tests (here none but the smoke ones).
expect_decision true full full "a pull request of a GameCore source file runs every shard" \
  EVENT=pull_request LISTED=true -- Sources/GameCore/Scan.swift
expect_decision true full full "a GameCore source file beside a GamePresentation one runs every shard" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/TrainPack.swift Sources/GameCore/Scan.swift
expect_decision true affected $'\n'"tests=GoldenScenarioTests LedgerFirstHalfTests LedgerSecondHalfTests ReplayFixtureTests SavedGameTests"$'\n' \
  "a base test class with no tests of its own runs as its subclasses" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/Ledger.swift
expect_decision true affected $'\n'"tests=GoldenScenarioTests LedgerFirstHalfTests LedgerSecondHalfTests ReplayFixtureTests SavedGameTests"$'\n' \
  "a changed test file holding a base class selects its subclasses, not the base" \
  EVENT=pull_request LISTED=true -- Tests/GamePresentationTests/LedgerTests.swift
expect_decision true presentation '"shard":"selected-8"' "a push to main of the same file keeps the broad tier" \
  EVENT=push LISTED=true -- Sources/GamePresentation/TrainPack.swift
expect_decision true presentation '"shard":"selected-8"' "a top-level operator cannot be followed by name" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/TrainPack.swift Sources/GamePresentation/MatchOperator.swift
expect_decision true presentation '"shard":"selected-8"' "bundled data no Swift file names" \
  EVENT=pull_request LISTED=true -- RailwayGameApp/Resources/Unknown/thing.bin
expect_decision true presentation '"shard":"selected-8"' "a deleted source file" \
  EVENT=pull_request LISTED=true -- Sources/GamePresentation/Gone.swift
expect_decision true full full "the package beside a source file" EVENT=pull_request LISTED=true -- \
  Sources/GamePresentation/TrainPack.swift Package.swift
expect_decision true full full "full-ci beside a source file" EVENT=pull_request LISTED=true LABELS="full-ci" -- \
  Sources/GamePresentation/TrainPack.swift

# Decision 1803 (CIOPT-41): affected-tests.py applies CLASS_WEIGHT_PREFIXES
# to unweighted classes while keeping explicit CLASS_WEIGHTS entries intact.
prefix_tree="$work/prefix-tree"
mkdir -p "$prefix_tree/Tests/GamePresentationTests"
cat >"$prefix_tree/Tests/GamePresentationTests/RealDepotFooAlignmentTests.swift" <<'SWIFT'
import XCTest

final class RealDepotFooAlignmentTests: XCTestCase {
    func testFoo() {}
}
SWIFT
cat >"$prefix_tree/Tests/GamePresentationTests/RealDepotExplicitTests.swift" <<'SWIFT'
import XCTest

final class RealDepotExplicitTests: XCTestCase {
    func testBar() {}
}
SWIFT
cat >"$prefix_tree/Tests/GamePresentationTests/BigTests.swift" <<'SWIFT'
import XCTest

final class BigTests: XCTestCase {
    func testBig() {}
}
SWIFT
prefix_out_unweighted="$(cd "$prefix_tree" && printf '%s\n' Tests/GamePresentationTests/RealDepotFooAlignmentTests.swift | \
  BROAD_TIER=presentation BROAD_TESTS='GamePresentationTests.*' CLASS_WEIGHTS='BigTests:2000 RealDepotExplicitTests:44' CLASS_WEIGHT_PREFIXES='RealDepot:200' CLASS_WEIGHT_DEFAULT=1 \
  python3 -I "$(dirname "$script")/affected-tests.py" 2>/dev/null)" || prefix_out_unweighted=""
prefix_out_explicit="$(cd "$prefix_tree" && printf '%s\n' Tests/GamePresentationTests/RealDepotExplicitTests.swift | \
  BROAD_TIER=presentation BROAD_TESTS='GamePresentationTests.*' CLASS_WEIGHTS='BigTests:2000 RealDepotExplicitTests:44' CLASS_WEIGHT_PREFIXES='RealDepot:200' CLASS_WEIGHT_DEFAULT=1 \
  python3 -I "$(dirname "$script")/affected-tests.py" 2>/dev/null)" || prefix_out_explicit=""
if grep -qx 'weight=200' <<<"$prefix_out_unweighted" && grep -qx 'broad=2244' <<<"$prefix_out_unweighted" &&
  grep -qx 'weight=44' <<<"$prefix_out_explicit" && grep -qx 'broad=2244' <<<"$prefix_out_explicit"; then
  echo "ok   pass  affected-tests.py applies CLASS_WEIGHT_PREFIXES without overriding explicit weights"
else
  echo "FAIL affected-tests.py prefix weights: unweighted=[$(tr '\n' ' ' <<<"$prefix_out_unweighted")] explicit=[$(tr '\n' ' ' <<<"$prefix_out_explicit")]"
  failures=$((failures + 1))
fi

# Decision 1877 (CIOPT-42): multi-line Swift raw string bodies (such as
# Translations/Japanese_*.swift) must not be misclassified as opaque top-level
# declarations, and ios-build.yml's paths-ignore and change-key exclude lists
# must stay identical.
multiline_tree="$work/multiline-tree"
mkdir -p "$multiline_tree/Sources/GamePresentation/Translations" "$multiline_tree/Tests/GamePresentationTests"
cat >"$multiline_tree/Sources/GamePresentation/Translations/JapaneseTable.swift" <<'SWIFT'
enum JapaneseTable {
    static let entries = #"""
Platform	ホーム
Express	特急
"""#
}
SWIFT
cat >"$multiline_tree/Tests/GamePresentationTests/JapaneseTableTests.swift" <<'SWIFT'
import XCTest

final class JapaneseTableTests: XCTestCase {
    func testTable() { _ = JapaneseTable.entries }
}
SWIFT
cat >"$multiline_tree/Tests/GamePresentationTests/UnrelatedBigTests.swift" <<'SWIFT'
import XCTest

final class UnrelatedBigTests: XCTestCase {
    func testBig() {}
}
SWIFT
multiline_out="$(cd "$multiline_tree" && printf '%s\n' Sources/GamePresentation/Translations/JapaneseTable.swift | \
  BROAD_TIER=presentation BROAD_TESTS='GamePresentationTests.*' CLASS_WEIGHTS='UnrelatedBigTests:2000 JapaneseTableTests:10' CLASS_WEIGHT_DEFAULT=1 \
  python3 -I "$(dirname "$script")/affected-tests.py" 2>/dev/null)" || multiline_out=""
if grep -qx 'tests=JapaneseTableTests' <<<"$multiline_out" && grep -qx 'weight=10' <<<"$multiline_out"; then
  echo "ok   pass  affected-tests.py skips #\"\"\" multi-line string bodies when narrowing"
else
  echo "FAIL affected-tests.py multiline string: [$(tr '\n' ' ' <<<"$multiline_out")]"
  failures=$((failures + 1))
fi

ios_sync_err="$(python3 -I - "$(dirname "$script")/../workflows/ios-build.yml" <<'PY' 2>&1
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m_ign = re.search(r"pull_request:\n    paths-ignore:\n((?:      - [^\n]+\n)+)", text)
m_key = re.search(r"git diff --binary --no-renames HEAD\^1 HEAD -- \.(.*?)\|\s*git patch-id", text, re.S)
assert m_ign and m_key, "could not locate paths-ignore or change-key exclude list"
ign = re.findall(r'      - "([^"]+)"', m_ign.group(1))
key = re.findall(r"':\(exclude,glob\)([^']+)'", m_key.group(1))
if set(ign) != set(key):
    print("only in paths-ignore:", sorted(set(ign) - set(key)))
    print("only in change-key:", sorted(set(key) - set(ign)))
    sys.exit(1)
PY
)"
if [[ -z "$ios_sync_err" ]]; then
  echo "ok   pass  ios-build.yml paths-ignore and change-key exclude lists match"
else
  echo "FAIL ios-build.yml paths-ignore sync: $ios_sync_err"
  failures=$((failures + 1))
fi

# Decision 2307: android-probe.yml starts its emulator for the test files the
# emulator runs (and all of GameCoreTests), and for no other test file. Read
# from the workflow: each class its `run` job names, wherever its file is.
probe_err="$(cd "$(dirname "$script")/../.." && python3 -I - <<'PY' 2>&1
import re, subprocess
text = open(".github/workflows/android-probe.yml", encoding="utf-8").read()
tests = re.search(r"\n          tests='([^']+)'\n", text)
run = re.search(r"\n  run:\n(.*?)\n  [a-z][a-z-]*:\n", text, re.S)
assert tests and run, "the tests pattern or the run job is gone"
named = set(re.findall(r"\b(?:GameCoreTests|GamePresentation(?:Standalone)?Tests)\.(\w+)", run.group(1)))
assert len(named) >= 6, f"the run job names only {sorted(named)}"
files = subprocess.run(["git", "ls-files", "Tests"], check=True, capture_output=True, text=True).stdout.split("\n")[:-1]
started = {path for path in files if re.search(tests.group(1), path)}
wanted = {path for path in files if path.startswith("Tests/GameCoreTests/") or path.endswith(tuple(f"/{name}.swift" for name in named))}
lost = named - {path.rsplit("/", 1)[-1].removesuffix(".swift") for path in files}
assert not lost, f"no file of its own for {sorted(lost)}"
assert started == wanted, f"not started: {sorted(wanted - started)}; started for nothing: {sorted(started - wanted)}"
PY
)" || probe_err+=" (failed)"
if [[ -z "$probe_err" ]]; then
  echo "ok   pass  android-probe.yml starts the emulator for the tests it runs there"
else
  echo "FAIL android-probe.yml's tests pattern: $probe_err"
  failures=$((failures + 1))
fi

# decide's docs output (decision 830): the number check runs when a listed
# file is one doc_numbers.py reads, and always when the files are not listed.
# expect_docs <true|false> <description> <VAR=value...> -- <path>...
expect_docs() {
  local want="$1" what="$2" got
  shift 2
  local -a vars=()
  while [[ $# -gt 0 && "$1" != -- ]]; do vars+=("$1"); shift; done
  shift
  got="$(cd "$tree" && printf '%s\n' "$@" | env "${vars[@]}" "$script" decide 2>"$work/err.txt" | sed -n 's/^docs=//p')"
  if [[ "$got" == "$want" ]]; then
    echo "ok   pass  decide docs: $what -> $want"
  else
    echo "FAIL decide docs: $what: expected docs=$want; got '$got'"
    failures=$((failures + 1))
  fi
}
expect_docs true "a pull request of docs only (the Swift jobs skip)" EVENT=pull_request LISTED=true -- docs/ROADMAP.md README.md
expect_docs true "a pull request of a decision file" EVENT=pull_request LISTED=true -- docs/decisions/830.md
expect_docs true "a pull request of the number tool" EVENT=pull_request LISTED=true -- tools/golden-checks/doc_numbers.py
expect_docs true "a pull request that raises the save version" EVENT=pull_request LISTED=true -- Sources/GameCore/World/SavedGame.swift SaveFixtures/save-v108.json
expect_docs true "a pull request of the golden schema" EVENT=pull_request LISTED=true -- Tests/GameCoreTests/GoldenScenario.swift
expect_docs true "a pull request of a golden or replay fixture" EVENT=pull_request LISTED=true -- GoldenScenarios/x.json ReplayFixtures/y.json
expect_docs true "#414: GamePresentation and docs/ARCHITECTURE.md" EVENT=pull_request LISTED=true -- "${pr414[@]}"
expect_docs false "a pull request of GamePresentation only" EVENT=pull_request LISTED=true -- "${pr414[@]:0:4}"
expect_docs false "a pull request of other GameCore files" EVENT=pull_request LISTED=true -- Sources/GameCore/World/GameWorld.swift
expect_docs false "a pull request of other tools and README" EVENT=pull_request LISTED=true -- tools/golden-checks/tourism.py README.md
expect_docs true "a push to main of docs" EVENT=push LISTED=true -- docs/ROADMAP.md
expect_docs true "a push to main whose files could not be listed" EVENT=push LISTED=false --
expect_docs true "a manual run" EVENT=workflow_dispatch LISTED=false --
expect_docs true "the nightly run" EVENT=schedule LISTED=false --

# The gate: red when the detection or any Swift job of the tier did not
# succeed (a failed or cancelled job makes the combined result so), green
# when every job passed or none was needed and none ran.
# The number check (decision 830) is not needed and skipped unless a case
# says otherwise (env takes the later of two assignments).
gate() { env -u CHANGES -u SWIFT_NEEDED -u TIER -u SELFTEST -u BUILD -u CURRENT -u DOCS_NEEDED -u DOCS DOCS_NEEDED=false DOCS=skipped "$@" "$script" gate; }
expect pass "gate: every job of a full run passed" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=success BUILD=success CURRENT=success
expect pass "gate: every job of a partial tier passed" gate CHANGES=success SWIFT_NEEDED=true TIER=presentation SELFTEST=success BUILD=success CURRENT=success
expect pass "gate: nothing needed, nothing ran" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped
WHY='did not succeed \(Swift 6.4: failure\)' expect fail "gate: a selected job failed" gate CHANGES=success SWIFT_NEEDED=true TIER=tests-only SELFTEST=success BUILD=success CURRENT=failure
WHY='did not succeed \(Swift 6.4: cancelled\)' expect fail "gate: a selected job was cancelled" gate CHANGES=success SWIFT_NEEDED=true TIER=fixtures SELFTEST=success BUILD=success CURRENT=cancelled
WHY='did not succeed \(Swift 6.4: skipped\)' expect fail "gate: needed jobs that did not run" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=success BUILD=success CURRENT=skipped
WHY='not needed but did not skip' expect fail "gate: unneeded jobs that ran" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=success
WHY='change detection did not succeed' expect fail "gate: the detection failed" gate CHANGES=failure SWIFT_NEEDED= TIER= SELFTEST=skipped BUILD=skipped CURRENT=skipped
WHY='change detection did not succeed' expect fail "gate: the detection was cancelled" gate CHANGES=cancelled SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped
WHY='neither' expect fail "gate: no answer from the detection" gate CHANGES=success SWIFT_NEEDED= TIER= SELFTEST=skipped BUILD=skipped CURRENT=skipped
# Decision 411, shared build: the test jobs need the one build job.
WHY='self-test did not succeed \(failure\)' expect fail "gate: the shard script's self-test failed" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=failure BUILD=success CURRENT=success
WHY='self-test did not succeed \(no result\)' expect fail "gate: no self-test result" gate CHANGES=success SWIFT_NEEDED=true TIER=presentation SELFTEST= BUILD=success CURRENT=success
WHY='self-test did not skip \(success\)' expect fail "gate: an unneeded self-test that ran" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=success BUILD=skipped CURRENT=skipped
WHY='Swift build did not succeed \(failure\)' expect fail "gate: the build failed, so the tests were skipped" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=success BUILD=failure CURRENT=skipped
WHY='Swift build did not succeed \(cancelled\)' expect fail "gate: the build was cancelled" gate CHANGES=success SWIFT_NEEDED=true TIER=presentation SELFTEST=success BUILD=cancelled CURRENT=skipped
WHY='Swift build did not succeed \(no result\)' expect fail "gate: no build result" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=success BUILD= CURRENT=success
WHY='build did not skip \(success\)' expect fail "gate: an unneeded build that ran" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=success CURRENT=skipped
# The number check (decision 830): on a docs-only pull request the Swift
# jobs skip, and the gate is still red when the numbers are wrong.
expect pass "gate: docs only, the number check passed" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped DOCS_NEEDED=true DOCS=success
expect pass "gate: a full run with the number check passed" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=success BUILD=success CURRENT=success DOCS_NEEDED=true DOCS=success
WHY='number check \(doc_numbers.py --check\) did not succeed \(failure\)' expect fail "gate: docs only, the number check failed" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped DOCS_NEEDED=true DOCS=failure
WHY='number check \(doc_numbers.py --check\) did not succeed \(failure\)' expect fail "gate: every Swift job passed, the number check failed" gate CHANGES=success SWIFT_NEEDED=true TIER=full SELFTEST=success BUILD=success CURRENT=success DOCS_NEEDED=true DOCS=failure
WHY='did not succeed \(skipped\)' expect fail "gate: a needed number check that did not run" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped DOCS_NEEDED=true DOCS=skipped
WHY='did not succeed \(no result\)' expect fail "gate: no number check result" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped DOCS_NEEDED=true DOCS=
WHY='number check was not needed but did not skip \(success\)' expect fail "gate: an unneeded number check that ran" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped DOCS_NEEDED=false DOCS=success
WHY='neither that the number check' expect fail "gate: no docs answer from the detection" gate CHANGES=success SWIFT_NEEDED=false TIER=none SELFTEST=skipped BUILD=skipped CURRENT=skipped DOCS_NEEDED= DOCS=skipped

# A pull request's gate waits for its iOS App Build run (ios-gate). A fake
# `gh` answers each look in turn with the next of FAKE_IOS's words: a run as
# status:conclusion, NONE for no run, FAIL for the API failing; past the
# last word it keeps giving the last.
sha_ios=0123456789abcdef0123456789abcdef01234567
cat >"$work/bin/gh" <<'FAKE'
#!/usr/bin/env bash
[[ "$1 $2" == "api repos/owner/repo/actions/workflows/ios-build.yml/runs?head_sha=0123456789abcdef0123456789abcdef01234567&event=pull_request&per_page=20" ]] ||
  { echo "gh: unexpected query: $*" >&2; exit 1; }
read -r -a answers <<<"$FAKE_IOS"
n="$(cat "$FAKE_IOS_COUNT" 2>/dev/null || echo 0)"
echo $((n + 1)) >"$FAKE_IOS_COUNT"
(( n < ${#answers[@]} )) || n=$((${#answers[@]} - 1))
case "${answers[$n]}" in
  FAIL) echo "gh: HTTP 502" >&2; exit 1 ;;
  NONE) ;;
  *) echo "${answers[$n]%%:*} ${answers[$n]#*:} https://example.invalid/run" ;;
esac
FAKE
chmod +x "$work/bin/gh"
ios_gate() {
  rm -f "$work/ios-count"
  env GITHUB_REPOSITORY=owner/repo HEAD_SHA="$sha_ios" IOS_GATE_POLL_SECONDS=0 IOS_GATE_TRIES=3 \
    FAKE_IOS_COUNT="$work/ios-count" "$@" "$script" ios-gate
}
# looks <n>: the last ios_gate looked exactly n times.
looks() {
  if [[ "$(cat "$work/ios-count")" == "$1" ]]; then
    echo "ok   looks $1"
  else
    echo "FAIL expected $1 looks, got $(cat "$work/ios-count")"
    failures=$((failures + 1))
  fi
}
expect pass "ios-gate: the iOS run passed" ios_gate FAKE_IOS="completed:success"
expect pass "ios-gate: the iOS run's jobs were skipped (the change passed before)" ios_gate FAKE_IOS="completed:skipped"
expect pass "ios-gate: waits while the iOS run is queued and running" ios_gate FAKE_IOS="queued:- in_progress:- completed:success"
looks 3
expect pass "ios-gate: no iOS run, after a second look (a change the app cannot see)" ios_gate FAKE_IOS="NONE"
looks 2
expect pass "ios-gate: a run that shows up on the second look is waited for" ios_gate FAKE_IOS="NONE in_progress:- completed:success"
looks 3
expect pass "ios-gate: the API failing fewer times than the limit" ios_gate FAKE_IOS="FAIL FAIL completed:success"
WHY='did not pass \(failure\)' expect fail "ios-gate: the iOS run failed" ios_gate FAKE_IOS="in_progress:- completed:failure"
WHY='did not pass \(cancelled\)' expect fail "ios-gate: the iOS run was cancelled" ios_gate FAKE_IOS="completed:cancelled"
WHY='did not pass \(startup_failure\)' expect fail "ios-gate: the iOS run did not start" ios_gate FAKE_IOS="completed:startup_failure"
WHY='did not pass \(failure\)' expect fail "ios-gate: a run that shows up on the second look and fails" ios_gate FAKE_IOS="NONE completed:failure"
WHY='Could not list the iOS App Build runs' expect fail "ios-gate: the API failing every time" ios_gate FAKE_IOS="FAIL"
looks 3
WHY='HEAD_SHA is not a commit' expect fail "ios-gate: no commit" ios_gate FAKE_IOS="completed:success" HEAD_SHA=
WHY='GITHUB_REPOSITORY is not set' expect fail "ios-gate: no repository name" ios_gate FAKE_IOS="completed:success" GITHUB_REPOSITORY=

# A cancelled pull request run asks whether the pull request moved on
# (superseded). The fake `gh` answers pull request 7's head with FAKE_HEAD,
# or fails when FAKE_HEAD is FAIL; it gives the commit's iOS App Build run as
# cancelled.
cat >"$work/bin/gh" <<'FAKE'
#!/usr/bin/env bash
if [[ "$2" == repos/owner/repo/actions/workflows/ios-build.yml/runs* ]]; then
  echo "completed cancelled https://example.invalid/run"
  exit 0
fi
[[ "$*" == "api repos/owner/repo/pulls/7 --jq .head.sha" ]] || { echo "gh: unexpected query: $*" >&2; exit 1; }
[[ "$FAKE_HEAD" != FAIL ]] || { echo "gh: HTTP 502" >&2; exit 1; }
echo "$FAKE_HEAD"
FAKE
chmod +x "$work/bin/gh"
superseded() { env GITHUB_REPOSITORY=owner/repo HEAD_SHA="$sha_ios" PR=7 "$@" "$script" superseded 2>/dev/null; }
newer=fedcba9876543210fedcba9876543210fedcba98
WHY='^superseded=true$' expect pass "superseded: the pull request moved on" superseded FAKE_HEAD="$newer"
grep -q -x 'superseded=true' "$work/out.txt" || { echo "FAIL superseded: no superseded=true"; failures=$((failures + 1)); }
expect pass "superseded: the run is of the head (cancelled by hand)" superseded FAKE_HEAD="$sha_ios"
grep -q -x 'superseded=false' "$work/out.txt" || { echo "FAIL superseded: the head is not superseded=false"; failures=$((failures + 1)); }
expect pass "superseded: the head unreadable gives the gate its verdict" superseded FAKE_HEAD=FAIL
grep -q -x 'superseded=false' "$work/out.txt" || { echo "FAIL superseded: an API failure is not superseded=false"; failures=$((failures + 1)); }
WHY='PR is not a pull request number' expect fail "superseded: no pull request number" superseded FAKE_HEAD="$newer" PR=
WHY='cancelled because a newer push replaced this commit of pull request #7' expect fail "ios-gate: a cancelled iOS run of a replaced commit says so" ios_gate PR=7 FAKE_HEAD="$newer"
WHY='did not pass \(cancelled\)' expect fail "ios-gate: a cancelled iOS run of the head stays a plain failure" ios_gate PR=7 FAKE_HEAD="$sha_ios"

# Decision 411, shared build: pack and unpack keep .build's links, and a
# shard does not run over a .build that is already there or a missing file.
in_dir() { (cd "$1" && shift && "$@"); }
mkdir -p "$work/packed/.build/out/Products/Debug" "$work/unpacked"
echo built >"$work/packed/.build/out/Products/Debug/thing"
ln -s out/Products/Debug "$work/packed/.build/debug"
expect pass "pack: packs .build" in_dir "$work/packed" "$script" pack "$work/build.tar.gz"
cp "$work/build.tar.gz" "$work/build-copy.tar.gz"
expect pass "unpack: unpacks .build" in_dir "$work/unpacked" "$script" unpack "$work/build.tar.gz"
if [[ -L "$work/unpacked/.build/debug" && "$(cat "$work/unpacked/.build/debug/thing")" == built ]]; then
  echo "ok   pass  unpack: the link and the file it points to are back"
else
  echo "FAIL unpack: .build/debug is not the link it was packed as"
  failures=$((failures + 1))
fi
WHY='already exists' expect fail "unpack: not over an existing .build" in_dir "$work/unpacked" "$script" unpack "$work/build-copy.tar.gz"
WHY='No build to unpack' expect fail "unpack: a missing download" in_dir "$work/unpacked" "$script" unpack "$work/nothing.tar.gz"
WHY='No .build to pack' expect fail "pack: nothing built" in_dir "$work/unpacked/.build" "$script" pack "$work/none.tar.gz"

# Decision 545: the source stamps. In a git repository of its own, never
# the checkout the self-test runs in (stamp rewrites file times).
repo="$work/stamps"
mkdir -p "$repo"
git -C "$repo" init -q
printf 'a\n' >"$repo/a.swift"
printf 'b\n' >"$repo/b.swift"
printf 'c d\n' >"$repo/with space.swift"
ln -s a.swift "$repo/link.swift"
printf '.build/\n' >"$repo/.gitignore"
git -C "$repo" add -A
mtime() { stat -c %Y "$repo/$1"; }
# stamped <description> <file=time>...: every file has that time.
stamped() {
  local what="$1" pair bad=""
  shift
  for pair in "$@"; do
    [[ "$(mtime "${pair%=*}")" == "${pair#*=}" ]] || bad+=" ${pair%=*} is $(mtime "${pair%=*}"), not ${pair#*=};"
  done
  if [[ -z "$bad" ]]; then
    echo "ok   pass  $what"
  else
    echo "FAIL $what:$bad"
    failures=$((failures + 1))
  fi
}
epoch=946684800
expect pass "stamp: no stamps stamps every file with one time" in_dir "$repo" "$script" stamp
stamped "stamp: a build from nothing" a.swift=$epoch b.swift=$epoch "with space.swift=$epoch"
expect pass "stamp: the same sources again" in_dir "$repo" "$script" stamp
stamped "stamp: unchanged files keep their time" a.swift=$epoch b.swift=$epoch "with space.swift=$epoch"
printf 'b2\n' >"$repo/b.swift"
printf 'new\n' >"$repo/new.swift"
git -C "$repo" add -A
touch "$repo/a.swift" # a checkout's time; the contents decide
expect pass "stamp: a changed and a new file" in_dir "$repo" "$script" stamp
stamped "stamp: changed and new files get a later time, unchanged ones keep theirs" a.swift=$epoch b.swift=$((epoch + 1)) new.swift=$((epoch + 1)) "with space.swift=$epoch"
printf 'a2\n' >"$repo/a.swift"
git -C "$repo" add -A
touch "$repo/b.swift"
expect pass "stamp: another change" in_dir "$repo" "$script" stamp
stamped "stamp: the next change is later than every recorded time" a.swift=$((epoch + 2)) b.swift=$((epoch + 1)) new.swift=$((epoch + 1))
if [[ -L "$repo/link.swift" && "$(mtime a.swift)" == $((epoch + 2)) ]]; then
  echo "ok   pass  stamp: a link is left alone"
else
  echo "FAIL stamp: the link changed"
  failures=$((failures + 1))
fi

# on_cache <yes|no> <description>: whether the next build stands on the cache.
on_cache() {
  local is=no
  [[ -e "$repo/.build/ci-built-on-cache" ]] && is=yes
  if [[ "$is" == "$1" ]]; then
    echo "ok   pass  $2"
  else
    echo "FAIL $2: on the cache is $is, not $1"
    failures=$((failures + 1))
  fi
}
on_cache yes "stamp: a build on the cache is marked"

# A change to GameCore or Package.swift deletes the cache
# and stamps from nothing; a removed GameCore file does too.
mkdir -p "$repo/Sources/GameCore" "$repo/Sources/GamePresentation"
printf 'core\n' >"$repo/Sources/GameCore/World.swift"
printf 'view\n' >"$repo/Sources/GamePresentation/View.swift"
git -C "$repo" add -A
expect pass "stamp: new files under GameCore" in_dir "$repo" "$script" stamp
on_cache no "stamp: a new GameCore file builds from nothing"
stamped "stamp: from nothing, every file gets one time" a.swift=$epoch Sources/GameCore/World.swift=$epoch
printf 'view2\n' >"$repo/Sources/GamePresentation/View.swift"
git -C "$repo" add -A
expect pass "stamp: a GamePresentation change" in_dir "$repo" "$script" stamp
on_cache yes "stamp: a GamePresentation change builds on the cache"
stamped "stamp: only the GamePresentation file is later" Sources/GamePresentation/View.swift=$((epoch + 1)) Sources/GameCore/World.swift=$epoch
for change in "printf 'core2\\n' >Sources/GameCore/World.swift" "printf 'tests\\n' >Package.swift" "git rm -qf Sources/GameCore/World.swift"; do
  in_dir "$repo" "$script" stamp >/dev/null
  (cd "$repo" && eval "$change" && git add -A)
  expect pass "stamp: $change" in_dir "$repo" "$script" stamp
  on_cache no "stamp: after $change the build is from nothing"
  if [[ "$(mtime a.swift)" == "$epoch" && ! -e "$repo/.build/ci-built-on-cache" ]]; then
    echo "ok   pass  stamp: after $change every file is stamped from nothing"
  else
    echo "FAIL stamp: after $change a.swift is $(mtime a.swift)"
    failures=$((failures + 1))
  fi
done

# A failing build on the cache is built once more from nothing (fresh
# stamps); a real compile error still fails, and so does a build from
# nothing.
rm -f "$work/count"
printf 'a3\n' >"$repo/a.swift"
git -C "$repo" add -A
in_dir "$repo" "$script" stamp >/dev/null
on_cache yes "build: set up a build on the cache"
FAKE_BUILD="1 0" expect pass "build: a failing build on the cache builds again from nothing" in_dir "$repo" "$script" build
calls 2
stamped "build: built again from nothing with fresh stamps" a.swift=$epoch b.swift=$epoch
on_cache no "build: the second build is from nothing"
printf 'a4\n' >"$repo/a.swift"
git -C "$repo" add -A
in_dir "$repo" "$script" stamp >/dev/null
FAKE_BUILD="1 1" WHY='swift build failed \(exit code 1\)' expect fail "build: a compile error on the cache fails from nothing too" in_dir "$repo" "$script" build
calls 2
rm -rf "$repo/.build"
in_dir "$repo" "$script" stamp >/dev/null
FAKE_BUILD="1 0" WHY='swift build failed \(exit code 1\)' expect fail "build: from nothing a compile error is not built again" in_dir "$repo" "$script" build
calls 1

if [[ "$failures" -ne 0 ]]; then
  echo "::error::swift-shards.sh self-test: $failures failures."
  exit 1
fi
echo "swift-shards.sh self-test passed."
