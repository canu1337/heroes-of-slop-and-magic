#!/usr/bin/env python3
"""Cache busting for the web build: renames the engine files after their content.

  python3 -I tools/web/hash_names.py build/release/web

index.{js,wasm,pck,audio.worklet.js,audio.position.worklet.js} become index.<hash>.<same>, and
index.html's GODOT_CONFIG "executable" (from which the engine derives every file name) and its
<script src> follow. A new build therefore never shares a file name with an old one: the browser
can't mix a cached engine with new game data, and those files can be cached forever. Only
index.html keeps its name; the server must make browsers revalidate it (tools/web/Caddyfile.example).
"""
import hashlib, json, re, sys
from pathlib import Path

PARTS = [".js", ".wasm", ".pck", ".audio.worklet.js", ".audio.position.worklet.js"]


def main(web: Path) -> None:
    html = (web / "index.html").read_text()
    if '"executable":"index"' not in html:
        sys.exit("index.html already renamed (or unexpected format)")
    h = hashlib.sha256()
    for p in PARTS:
        h.update((web / f"index{p}").read_bytes())
    tag = h.hexdigest()[:10]
    base = f"index.{tag}"
    for p in PARTS:
        (web / f"index{p}").rename(web / f"{base}{p}")
    html = html.replace('"executable":"index"', f'"executable":"{base}"')
    html = html.replace('src="index.js"', f'src="{base}.js"')
    html = html.replace('"index.pck":', f'"{base}.pck":').replace('"index.wasm":', f'"{base}.wasm":')
    if re.search(r'["/]index\.(js|wasm|pck)\b', html):
        sys.exit("index.html still names an unrenamed engine file")
    (web / "index.html").write_text(html)
    print(f"   engine files: {base}.*")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
