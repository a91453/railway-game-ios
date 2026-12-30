#!/bin/bash
# usage: summarize.sh <outdir of run.sh> > summary.txt
# One line per fact, "[group] ..." as health-184-2026-12-27/summary.txt has
# them, with the path of the checkout and the lines of tests that skip left out.
# How many tests each group ran and skipped is in exits.txt.
cd "$1" || exit 1
for f in $(cut -d: -f1 exits.txt | sort); do
  g=${f%.log}
  grep -E '^DEPOT_RETURN|^\[?tra|^###|^Coach stops|^\||^The most|error:|failed' "$f" \
    | sed -E 's#(/[^ ]*)?/Tests/#Tests/#g' | sed "s/^/[$g] /"
done
