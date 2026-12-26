#!/usr/bin/env bash
# Exports a Linux debug build and copies it to the Steam Deck over SSH.
# Usage: tools/deploy_deck.sh [run [game args...]]
#   run: also launch it on the Deck's screen (Desktop Mode) with the given args, e.g.
#   tools/deploy_deck.sh run --seed=7 "--script=wait:2" --screenshot=/tmp/hos.png
# Env: DECK=deck@steamdeck.local  DEST=~/Games/heroes-of-slop
set -eu
cd "$(dirname "$0")/.."
DECK="${DECK:-deck@steamdeck.local}"
DEST="${DEST:-Games/heroes-of-slop}"
mkdir -p build/linux && touch build/.gdignore
godot --headless --path . --import >/dev/null 2>&1 || true
godot --headless --path . --export-debug "Linux" build/linux/heroes-of-slop.x86_64 >/dev/null 2>&1
test -f build/linux/heroes-of-slop.pck
ssh "$DECK" "mkdir -p $DEST"
rsync -az build/linux/ "$DECK:$DEST/"
echo "Deployed to $DECK:~/$DEST"
if [ "${1:-}" = "run" ]; then
	shift
	args=$(printf ' %q' "$@")
	ssh "$DECK" "cd $DEST && DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/1000 timeout 120 ./heroes-of-slop.x86_64 --$args"
fi
