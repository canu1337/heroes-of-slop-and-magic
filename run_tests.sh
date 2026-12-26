#!/usr/bin/env bash
# Runs all tests headless. Usage: ./run_tests.sh [name_filter]
set -u
cd "$(dirname "$0")"
godot --headless --path . --import >/dev/null 2>&1
out=$(godot --headless --audio-driver Dummy --path . --script res://tests/framework/run_tests.gd -- "$@" 2>&1)
code=$?
echo "$out"
if echo "$out" | grep -qE "SCRIPT ERROR|Parse Error|Failed to load"; then
  echo "!! Script errors detected"
  exit 1
fi
exit $code
