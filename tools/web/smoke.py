"""Web build smoke test, driven by tools/web_smoke.sh: loads a page of the served build in Firefox
(Marionette), saves a screenshot and the frames per second. Args: out_dir url name wait_s."""
import sys, time
sys.path.insert(0, __import__("os").path.dirname(__file__))
from marionette import M

out, url, name, wait = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
m = M()
m.cmd("WebDriver:SetWindowRect", {"width": 1280, "height": 900})
m.cmd("WebDriver:Navigate", {"url": url})
time.sleep(wait)
m.shot(f"{out}/{name}.png")
fps = m.cmd("WebDriver:ExecuteAsyncScript", {"script": """const done = arguments[arguments.length - 1];
  let n = 0; const t0 = performance.now();
  function f() { n++; if (performance.now() - t0 < 2000) requestAnimationFrame(f); else done(n / 2); }
  requestAnimationFrame(f);""", "args": []}).get("value")
print(f"{name}: {fps:.0f} frames/s, screenshot {out}/{name}.png")
