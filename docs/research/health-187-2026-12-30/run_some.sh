#!/bin/bash
# usage: run_some.sh <repo dir> <outdir> <jobs at once> <regex of test names>
# run.sh over only the tests whose name matches, with the same settings and
# the same files, for a commit that can move only some of the worlds.
H=$(cd "$(dirname "$0")" && pwd); S=$(mktemp)
sed -E "s#^sort -s -k1,1nr \"\\\$Q\"#grep -E '/($4)( |\$)' \"\$Q\" > \"\$Q.sub\"; mv \"\$Q.sub\" \"\$Q\"; &#" "$H/run.sh" > "$S"
bash "$S" "$1" "$2" "$3"; rm -f "$S"
