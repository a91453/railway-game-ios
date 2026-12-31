#!/bin/bash
# usage: run.sh <repo dir> <outdir> [jobs at once, 4 by default]
# HEALTH-185: the 26 groups of health-184-2026-12-27 (its run.sh's 23 and the
# three GameCoreTests classes its exits.txt lists), with the same settings.
# What differs is only how they are spread over the processors: every test
# method of the six whole-class groups is a process of its own, and all
# processes share one queue, longest first. Each test builds its own world, so
# its lines are the same; the parts are put back together as <group>.log.
R=$(cd "$1" && pwd); mkdir -p "$2"; O=$(cd "$2" && pwd); J=${3:-4}; cd "$R" || exit 1
P=.build/debug; [ -x $P/GamePresentationTests-test-runner ] || P=.build/out/Products/Debug-linux-x86_64
export T=$P/GamePresentationTests-test-runner G=$P/GameCoreTests-test-runner O
C=GamePresentationTests.DepotReturnReportTests
mkdir -p "$O/parts"; Q=$O/queue.txt; : > "$Q"
add(){ echo "$*" >> "$Q"; }   # <weight> <group> <runner> <test> [settings...]
S=DEPOT_RETURN_SIMPLE=1; K=DEPOT_RETURN_CONTROLLED=1; F=DEPOT_RETURN_FAST=1
only(){ echo "DEPOT_RETURN_ONLY=$1"; }

tests=$(sed -nE 's/^    func (test[A-Za-z0-9]+)\(\).*/\1/p' Tests/GamePresentationTests/DepotReturnReportTests.swift)
for t in $tests; do
  case $t in
    testTheHighSpeedRail) w=1200 ;;
    testTheTaoyuanAirportLine*) w=300 ;;
    testTheYilanLine|testTheWenhuLine|testHongKong) w=230 ;;
    *) w=20 ;;
  esac
  add $w plain T $C/$t
  add $w simple T $C/$t $S
  add $w ctl T $C/$t $S $K
  add $w plain-fast T $C/$t $F
  add $w simple-fast T $C/$t $S $F
  add $w ctl-fast T $C/$t $S $K $F
done
place(){ # <short name> <place> <test> <weight>
  add $4 $1-plain T $C/$3 $(only $2)
  add $4 $1-simple T $C/$3 $(only $2) $S
  add $4 $1-ctl T $C/$3 $(only $2) $S $K
}
place fuk fukuoka testFukuoka 350
place kum kumamoto testKumamotoTram 120
place kgs kagoshima testKagoshimaTram 120
place sanyo sanyo testSanyoShinkansen 450
add 450 peo-tymc T $C/testTheTaoyuanAirportLine DEPOT_RETURN_PEOPLED=1
add 750 peo-tymc-ctl T $C/testTheTaoyuanAirportLine DEPOT_RETURN_PEOPLED=1 $S $K
add 400 peo-wenhu T $C/testTheWenhuLine DEPOT_RETURN_PEOPLED=1
add 500 peo-wenhu-ctl T $C/testTheWenhuLine DEPOT_RETURN_PEOPLED=1 $S $K
add 2000 coach-tra T GamePresentationTests.CoachHealthReportTests COACH_HEALTH=1 COACH_HEALTH_ONLY=tra
# The behaviour contracts: run, never written.
add 9000 core-GoldenScenarioTests G GameCoreTests.GoldenScenarioTests
add 9000 core-ReplayFixtureTests G GameCoreTests.ReplayFixtureTests
add 9000 core-SavedGameTests G GameCoreTests.SavedGameTests

one(){
  shift; group=$1; runner=$2; test=$3; shift 3
  log=$O/parts/$group@${test##*[./]}.log
  tail -n 1 "$log" 2>/dev/null | grep -q '^exit=0 ' && return   # done before: a run can be taken up again
  [ "$runner" = T ] && bin=$T || bin=$G
  s=$(date +%s)
  env DEPOT_RETURN_REPORT=1 DEPOT_RETURN_EPISODES=1 DEPOT_RETURN_EMPTY_RUNS=1 "$@" $bin $test > "$log" 2>&1
  echo "exit=$? secs=$(( $(date +%s)-s ))" >> "$log"
}
export -f one
sort -s -k1,1nr "$Q" | xargs -P "$J" -d '\n' -I{} bash -c 'one $1' _ {}

# One log a group again, and exits.txt: the worst exit, the seconds and the
# number of tests of all its parts. A part that ran no test is a failure.
: > "$O/exits.txt"
for g in $(cut -d' ' -f2 "$Q" | sort -u); do
  cat "$O"/parts/$g@*.log | grep -v '^exit=' > "$O/$g.log"
  awk -v g=$g '/^exit=/ { split($1,e,"="); split($2,s,"="); if (e[2]>x) x=e[2]; t+=s[2]; p++ }
    /Executed [0-9]+ tests?/ { match($0,/Executed [0-9]+/); n[FILENAME]=substr($0,RSTART+9,RLENGTH-9) }
    /with [0-9]+ tests? skipped/ { match($0,/with [0-9]+/); k[FILENAME]=substr($0,RSTART+5,RLENGTH-5) }
    END { for (f in n) { a+=n[f]; if (n[f]==0) x=99 } for (f in k) b+=k[f]
      printf "%s.log:exit=%d secs=%d tests=%d skipped=%d processes=%d\n", g, x, t, a, b, p }' "$O"/parts/$g@*.log >> "$O/exits.txt"
done
cat "$O/exits.txt"
