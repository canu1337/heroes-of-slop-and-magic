#!/usr/bin/env bash
# Plays the web build (build/release/web, from tools/release.sh) in Firefox under Xvfb with a throwaway
# profile: the main menu, then a dev battle with the AI on both sides. Prints frames/s, saves screenshots
# to build/web_smoke/, fails on any engine ERROR in the browser console (Firefox prints it to stdout).
set -uo pipefail
shopt -s extglob
cd "$(dirname "$0")/.."
WEB=build/release/web
OUT=build/web_smoke
PORT=8061
[[ -f $WEB/index.html ]] || { echo "no web build: run tools/release.sh"; exit 1; }
stop_ff() {  # only our own test browser (matched by its profile path), and wait until it is gone.
  # Not xvfb-run, whose command line names the profile too: it must live on to stop its Xvfb.
  ff_pids() { for p in $(pgrep -f -- "--profile $OUT/profile"); do
      [[ $(cat /proc/$p/comm 2>/dev/null) == @(firefox*|timeout) ]] && echo $p; done; }
  kill $(ff_pids) 2>/dev/null
  for _ in $(seq 50); do [[ -z $(ff_pids) ]] && return 0; sleep 0.2; done
  kill -9 $(ff_pids) 2>/dev/null; true
}
stop_ff
rm -rf "$OUT"; mkdir -p "$OUT/profile"
cat > "$OUT/profile/user.js" <<JS
user_pref("marionette.port", 2829);
user_pref("devtools.console.stdout.content", true);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("webgl.force-enabled", true);
user_pref("media.autoplay.default", 0);
JS
# Dev pages next to the real one: a battle with the AI on both sides (dev args reach Game via "--").
sed 's#"args":\[\]#"args":["--","--seed=5","--script=wait:1|battle|wait:1|key:A"]#' $WEB/index.html > $WEB/_smoke_battle.html
python3 -m http.server $PORT --bind 127.0.0.1 --directory $WEB >/dev/null 2>&1 &
SRV=$!
# Firefox must use the Xvfb display: under Wayland it would open on the user's desktop (and hang
# whenever that window is covered or minimised).
env -u WAYLAND_DISPLAY MOZ_ENABLE_WAYLAND=0 xvfb-run -a -s "-screen 0 1280x1000x24" timeout 180 firefox --no-remote --width 1280 --height 900 --profile "$OUT/profile" --marionette > "$OUT/console.log" 2>&1 &
FF=$!
ok=1
hung=0  # the browser stopped answering Marionette (a rare tab hang, cause unknown: see docs/DESIGN.md)
python3 -I tools/web/smoke.py "$OUT" "http://127.0.0.1:$PORT/index.html" menu 14 || hung=1
[[ $hung == 0 ]] && { python3 -I tools/web/smoke.py "$OUT" "http://127.0.0.1:$PORT/_smoke_battle.html" battle 14 || hung=1; }
stop_ff  # Firefox itself (killing xvfb-run alone leaves it running)
wait $FF 2>/dev/null  # let xvfb-run stop its Xvfb (killing it leaves the X server running)
kill $SRV 2>/dev/null; wait $SRV 2>/dev/null
rm -f $WEB/_smoke_battle.html
if grep -qE '^console\.error: "(ERROR|SCRIPT ERROR)' "$OUT/console.log"; then
  grep -E '^console\.error: "(ERROR|SCRIPT ERROR)' -A2 "$OUT/console.log" | head -20; ok=0
fi
[[ $ok == 1 ]] || { echo "!! web smoke test failed: engine errors (see $OUT/console.log)"; exit 1; }
[[ $hung == 0 ]] || { echo "!! web smoke test: the browser stopped answering (see $OUT/console.log)"; exit 2; }
echo "WEB SMOKE OK"
