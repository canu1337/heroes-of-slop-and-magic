#!/usr/bin/env bash
# Release builds: runs the tests, exports the Linux release build and the web build, smoke-tests
# the Linux one (clean, throwaway user data dir: never the real profile), zips both.
#   tools/release.sh            -> build/release/heroes-of-slop-<version>-linux.tar.gz and -web.zip
#   tools/release.sh --no-tests (skip the test suite)
# Needs the Godot export templates for this engine version (linux_release.x86_64, web_nothreads_release.zip)
# in ~/.local/share/godot/export_templates/<version>.stable/. The web build is skipped if missing.
set -euo pipefail
cd "$(dirname "$0")/.."
VER=$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)
ENGINE=$(godot --version | sed 's/^\([0-9.]*\)\.stable.*/\1/')
TPL="$HOME/.local/share/godot/export_templates/$ENGINE.stable"
OUT=build/release
echo "== Heroes of Slop and Magic $VER (Godot $ENGINE)"
if [[ "${1:-}" != "--no-tests" ]]; then
  ./run_tests.sh | grep -E "passed|FAIL|Script errors"
fi
godot --headless --path . --import >/dev/null 2>&1
rm -rf "$OUT/linux" "$OUT/web"
mkdir -p "$OUT/linux" "$OUT/web"
touch build/.gdignore  # Godot never imports builds

echo "== Linux"
godot --headless --path . --export-release "Linux release" "$OUT/linux/heroes-of-slop.x86_64" >/dev/null 2>&1
cp assets/app_icon.png "$OUT/linux/heroes-of-slop.png"
cat > "$OUT/linux/README.txt" <<TXT
Heroes of Slop and Magic $VER
Run ./heroes-of-slop.x86_64 (Linux x86_64, OpenGL 3.3). Saves: ~/.local/share/godot/app_userdata/Heroes of Slop and Magic/
Public domain (Unlicense, see LICENSE.txt), except the sounds, music and fonts.
Credits and licences of the sounds and music: see LICENSES.md.
TXT
cp assets/audio/LICENSES.md "$OUT/linux/LICENSES.md"
cp LICENSE "$OUT/linux/LICENSE.txt"
# Smoke test: start on a clean profile, open the War Council, start a run; the log must have no errors.
# X11 on Xvfb (the project prefers Wayland, which would log errors while falling back).
SMOKE=$(mktemp -d)
XDG_DATA_HOME="$SMOKE" env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1280x800x24" timeout 60 "$OUT/linux/heroes-of-slop.x86_64" \
  --display-driver x11 --resolution 1280x800 -- "--script=wait:1|pad:A|wait:1|pad:A|wait:2" --screenshot="$SMOKE/shot.png" --shot-after=0.5 >/dev/null 2>&1
LOG="$SMOKE/godot/app_userdata/Heroes of Slop and Magic/logs/godot.log"
if [[ ! -f "$SMOKE/shot.png" || ! -f "$SMOKE/godot/app_userdata/Heroes of Slop and Magic/run.save" ]] || grep -q "ERROR" "$LOG"; then
  echo "!! Linux smoke test failed (log: $LOG)"; exit 1
fi
rm -rf "$SMOKE"
echo "   smoke test OK"
# tar.gz keeps the executable bit (a zip from Python would drop it).
tar -czf "$OUT/heroes-of-slop-$VER-linux.tar.gz" -C "$OUT" --transform "s,^linux,heroes-of-slop-$VER," linux
ls -la "$OUT/heroes-of-slop-$VER-linux.tar.gz"

echo "== Web"
if [[ ! -f "$TPL/web_nothreads_release.zip" ]]; then
  echo "   skipped: no web export templates in $TPL (web_nothreads_release.zip)"
  exit 0
fi
godot --headless --path . --export-release "Web" "$OUT/web/index.html" >/dev/null 2>&1
python3 -I tools/web/hash_names.py "$OUT/web"  # cache busting: engine files named after their content
cp assets/audio/LICENSES.md "$OUT/web/LICENSES.md"
cp LICENSE "$OUT/web/LICENSE.txt"
rm -f "$OUT/heroes-of-slop-$VER-web.zip"
(cd "$OUT/web" && python3 -I -m zipfile -c "../heroes-of-slop-$VER-web.zip" ./*)
ls -la "$OUT/heroes-of-slop-$VER-web.zip"
# Exit 2 = the tab stopped answering (rare, cause still unknown): retry once, loudly. Engine errors fail at once.
st=0; tools/web_smoke.sh > build/web_smoke.log 2>&1 || st=$?
if [[ $st == 2 ]]; then
  echo "!! web smoke: the browser stopped answering; retrying once (the hang is a known open issue)"
  st=0; tools/web_smoke.sh > build/web_smoke.log 2>&1 || st=$?
fi
grep -E "frames/s|WEB SMOKE|^!!" build/web_smoke.log
[[ $st == 0 ]] || { echo "!! web smoke test failed (build/web_smoke.log)"; exit 1; }
echo "   try it: tools/serve_web.sh  (then open http://localhost:8060)"
