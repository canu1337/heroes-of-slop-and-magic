#!/usr/bin/env bash
# Runs the run bot in parallel over all CPU cores and sums the results.
# Usage: tools/bot.sh N [run_bot args...]     e.g. tools/bot.sh 100 faction=mire heat=2
# Same seeds as `run_bot.gd -- N` (1000 .. 1000+N-1), so results match a serial run.
# Env: JOBS (default: nproc), VERBOSE=1 to also print every run's lines.
set -eu
cd "$(dirname "$0")/.."
N="${1:-20}"; shift || true
JOBS="${JOBS:-$(nproc)}"
(( JOBS > N )) && JOBS=$N
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
start=0
for (( j = 0; j < JOBS; j++ )); do
	n=$(( N / JOBS + (j < N % JOBS ? 1 : 0) ))
	godot --headless --path . --script res://tools/run_bot.gd -- "$n" "start=$start" "$@" > "$tmp/$j.out" 2>&1 &
	start=$(( start + n ))
done
wait
[ "${VERBOSE:-0}" = 1 ] && cat "$tmp"/*.out | grep -v "^TOTAL\|^Godot\|^wins"
grep -h "SCRIPT ERROR" "$tmp"/*.out | sort | uniq -c | head -5 || true
cat "$tmp"/*.out | awk '/^TOTAL/ {w+=$2; n+=$3; r+=$4; m+=$5}
	END { if (n == 0) { print "no results"; exit 1 }
	      printf "wins %d / %d (%.0f%%), avg renown %d, est. %d min/run (all battles manual)\n", w, n, 100*w/n, r/n, m/n }'
