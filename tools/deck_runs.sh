#!/usr/bin/env bash
# Copies the Steam Deck's archived runs (and current run save + profile) to build/deck_runs/.
# Then: godot --headless --path . --script res://tools/replay.gd -- "$PWD/build/deck_runs/runs/<file>.save"
set -eu
cd "$(dirname "$0")/.."
DECK="${DECK:-deck@steamdeck.local}"
SRC='.local/share/godot/app_userdata/Heroes of Slop and Magic'
mkdir -p build/deck_runs
rsync -az "$DECK:$SRC/runs" "$DECK:$SRC/profile.json" build/deck_runs/ 2>/dev/null || true
rsync -az "$DECK:$SRC/run.save" build/deck_runs/ 2>/dev/null || true
ls -la build/deck_runs build/deck_runs/runs 2>/dev/null || true
