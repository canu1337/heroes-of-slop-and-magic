#!/usr/bin/env bash
# Serves the web build (build/release/web, from tools/release.sh) at http://localhost:8060.
# The build is single-threaded (no SharedArrayBuffer), so a plain static server is enough;
# itch.io or any static host works the same way (upload the -web.zip, index.html at its root).
# Own server: see tools/web/Caddyfile.example (index.html must be revalidated, the rest is immutable).
cd "$(dirname "$0")/../build/release/web" && exec python3 -m http.server 8060 --bind 127.0.0.1
