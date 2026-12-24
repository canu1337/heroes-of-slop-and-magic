#!/usr/bin/env bash
# AI-vs-AI balance sim. Usage: ./sim.sh levy:30,crossbowman:10 vs bog_imp:30 [n=200]
cd "$(dirname "$0")"
godot --headless --path . --script res://tools/sim.gd -- "$@" 2>&1 | grep -v "^Godot Engine"
