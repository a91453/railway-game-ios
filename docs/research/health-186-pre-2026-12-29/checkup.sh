#!/bin/bash
# usage: checkup.sh <repo dir with the build> <outdir> <worlds.tsv> [jobs at once, 4]
# Every world of the timetable checkup (decision 844), one process a world, longest first.
# worlds.tsv: seconds, test, world (checkup_worlds.py).
R=$(cd "$1" && pwd); mkdir -p "$2"; export O=$(cd "$2" && pwd); W=$(realpath "$3"); cd "$R" || exit 1
P=.build/debug; [ -x $P/GamePresentationTests-test-runner ] || P=.build/out/Products/Debug-linux-x86_64
export T=$P/GamePresentationTests-test-runner
one(){ IFS=$'\t' read -r _ test world <<< "$1"
  log="$O/$(tr ' :+' '___' <<< "$world").log"
  tail -n 1 "$log" 2>/dev/null | grep -q '^exit=' && return
  s=$(date +%s); TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_ONLY="$world" $T "GamePresentationTests.$test" > "$log" 2>&1
  echo "exit=$? secs=$(( $(date +%s)-s )) world=$world" >> "$log"; }
export -f one
xargs -a "$W" -P "${4:-4}" -d '\n' -I{} bash -c 'one "$1"' _ {}
