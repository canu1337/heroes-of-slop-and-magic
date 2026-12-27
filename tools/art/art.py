#!/usr/bin/env python3
"""Art pipeline: generate sprites with Meta's Muse Image 2, pick candidates, cut them out.

  tools/art/art.py gen ID [ID...] [--n 2] [--extra "more prompt"] [--ref path.png ...] [--no-anchor]
  tools/art/art.py sheet ID [ID...]          contact sheet of raw candidates -> art/raw/_sheet.png
  tools/art/art.py pick ID N|path            choose a raw candidate -> art/picked/ID.png
  tools/art/art.py process ID [ID...]|all    picked -> cut out, trimmed, resized -> assets/...
  tools/art/art.py spend                     images generated so far and their cost

Assets and prompts live in art/assets.json. Raw images: art/raw/<id>/ (git-ignored).
API key: $MODEL_API_KEY (or $META_API_KEY), else the file ~/.config/heroes-of-slop/model_api_key.
The key is never printed or written anywhere. Spending is capped by $ART_BUDGET_USD (default 5).
"""
import argparse, base64, datetime, hashlib, json, os, shutil, sys
from pathlib import Path

import numpy as np
import requests
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "art"
RAW = ART / "raw"
PICKED = ART / "picked"
API = "https://api.meta.ai/v1"
MODEL = "muse-image-2.0"
PRICE = 0.01  # USD per generated image (dev.meta.ai/docs/pricing-rate-limits, 2026-12)
OUT_DIRS = {"battlefield": "assets/battlefields", "unit": "assets/units", "sheet": "assets/misc", "tile": "assets/tiles", "ui": "assets/ui", "object": "assets/objects", "icon": "assets/icons"}
ICON_SIZE = 96  # processed icon size in px
UNIT_HEIGHT = 256  # processed unit sprite height in px (the game scales down)


def load_assets() -> dict:
    return json.loads((ART / "assets.json").read_text())


def api_key() -> str:
    k = os.environ.get("MODEL_API_KEY") or os.environ.get("META_API_KEY")
    if not k:
        f = Path.home() / ".config/heroes-of-slop/model_api_key"
        if f.exists():
            k = f.read_text().strip()
    if not k:
        sys.exit("No API key: set MODEL_API_KEY or write it to ~/.config/heroes-of-slop/model_api_key")
    return k


# --- spending ----------------------------------------------------------------------

def spend_file() -> Path:
    return RAW / "spend.json"


def spent() -> int:
    f = spend_file()
    return json.loads(f.read_text())["images"] if f.exists() else 0


def add_spent(n: int) -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    spend_file().write_text(json.dumps({"images": spent() + n}))


def check_budget(n: int) -> None:
    budget = float(os.environ.get("ART_BUDGET_USD", "5"))
    if (spent() + n) * PRICE > budget + 1e-9:
        sys.exit(f"Budget: {spent()} images (${spent() * PRICE:.2f}) + {n} would exceed ${budget:.2f} (ART_BUDGET_USD)")


# --- API ---------------------------------------------------------------------------

def upload(path: Path, headers: dict) -> str:
    """Uploads a reference image once; file ids are cached by content hash."""
    cache_f = RAW / "file_ids.json"
    cache = json.loads(cache_f.read_text()) if cache_f.exists() else {}
    h = hashlib.sha256(path.read_bytes()).hexdigest()
    if h in cache:
        return cache[h]
    with path.open("rb") as f:
        r = requests.post(f"{API}/files", headers=headers, data={"purpose": "user_data"}, files={"file": f}, timeout=120)
    r.raise_for_status()
    cache[h] = r.json()["id"]
    RAW.mkdir(parents=True, exist_ok=True)
    cache_f.write_text(json.dumps(cache, indent=1))
    return cache[h]


def build_prompt(data: dict, aid: str, extra: str, with_anchor: bool) -> str:
    a = data["assets"][aid]
    if a.get("no_style"):
        p = a["prompt"]
    elif a.get("kind") == "icon" and a.get("toy"):  # a toy prop, processed like an icon
        p = data["prop_style"] + " Subject: " + a["prompt"]
        if with_anchor:
            p += " Match the plastic material, paint style and lighting of @Image1, but show only this one small object, no characters."
        p += " It must read clearly as a tiny icon: simple chunky shape, strong silhouette, seen slightly from above. " + data["background"]
    elif a.get("kind") == "icon":
        p = data["icon_style"] + " Subject: " + a["prompt"]
        if a.get("style_ref"):
            p += " Draw it in exactly the same style as @Image1: same outline thickness, flat colours, highlight and proportions, but draw only this new symbol."
        p += " " + data["background"]
    elif a.get("prop"):
        p = data["prop_style"] + " Subject: " + a["prompt"]
        if with_anchor:
            p += " Match the plastic material, paint style and lighting of @Image1, but show only this one prop, no characters."
        p += " " + data["background"]
    else:
        color = data["colors"].get(a.get("color", ""), "")
        p = data["style"] + " " + color + " Subject: " + a["prompt"]
        if with_anchor:
            p += " Match the plastic material, paint style, lighting, camera angle and overall look of @Image1 exactly, but show only this one figure, with no base."
        p += " " + data["background"]
    if extra:
        p += " " + extra
    return p


def gen(ids: list, n: int, extra: str, refs: list, use_anchor: bool) -> None:
    data = load_assets()
    for aid in ids:
        if aid not in data["assets"]:
            sys.exit(f"unknown asset {aid}")
    check_budget(n * len(ids))
    headers = {"Authorization": f"Bearer {api_key()}"}
    anchor = PICKED / "style_anchor.png"
    for aid in ids:
        a = data["assets"][aid]
        ref_paths = [Path(r) if Path(r).is_absolute() else ROOT / r for r in refs]
        with_anchor = use_anchor and not a.get("no_style") and (a.get("kind") != "icon" or a.get("toy")) and anchor.exists()
        if a.get("style_ref"):
            ref_paths.insert(0, ROOT / a["style_ref"])
        if with_anchor:
            ref_paths.insert(0, anchor)
        prompt = build_prompt(data, aid, extra, with_anchor)
        body = {"model": MODEL, "prompt": prompt, "size": a.get("size", "1024x1024"), "n": n, "output_format": "png"}
        if ref_paths:
            body["images"] = [{"file_id": upload(p, headers)} for p in ref_paths]
        # Reference images are only accepted by the edits endpoint (generations rejects `images`).
        endpoint = "images/edits" if ref_paths else "images/generations"
        r = requests.post(f"{API}/{endpoint}", headers=headers, json=body, timeout=600)
        if r.status_code != 200:
            print(f"{aid}: HTTP {r.status_code}: {r.text[:500]}")
            if r.status_code == 401:
                src = "$MODEL_API_KEY" if os.environ.get("MODEL_API_KEY") else (
                    "$META_API_KEY" if os.environ.get("META_API_KEY") else "the key file")
                print(f"  (the key came from {src}; the environment wins over "
                      "~/.config/heroes-of-slop/model_api_key, so an old variable hides a new file)")
            continue
        out = r.json()["data"]
        add_spent(len(out))
        d = RAW / aid
        d.mkdir(parents=True, exist_ok=True)
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        for k, item in enumerate(out):
            f = d / f"{stamp}_{k}.png"
            f.write_bytes(base64.b64decode(item["b64_json"]))
            print(f"{aid}: {f.relative_to(ROOT)}")
        with (d / "log.jsonl").open("a") as lf:
            lf.write(json.dumps({"time": stamp, "prompt": prompt, "refs": [str(p.relative_to(ROOT)) for p in ref_paths], "n": len(out)}) + "\n")
    print(f"spent: {spent()} images, ${spent() * PRICE:.2f}")


# --- review ------------------------------------------------------------------------

def candidates(aid: str) -> list:
    d = RAW / aid
    return sorted(d.glob("*.png")) if d.exists() else []


def sheet(ids: list) -> None:
    thumbs = []
    for aid in ids:
        for i, f in enumerate(candidates(aid)):
            im = Image.open(f).convert("RGB")
            im.thumbnail((300, 300))
            thumbs.append((f"{aid} #{i}", im))
    if not thumbs:
        sys.exit("no candidates")
    cols = min(4, len(thumbs))
    rows = (len(thumbs) + cols - 1) // cols
    W, H = 310, 330
    s = Image.new("RGB", (cols * W, rows * H), (30, 30, 30))
    dr = ImageDraw.Draw(s)
    for k, (label, im) in enumerate(thumbs):
        x, y = (k % cols) * W + 5, (k // cols) * H + 5
        s.paste(im, (x, y + 20))
        dr.text((x, y + 3), label, fill=(255, 255, 255))
    out = RAW / "_sheet.png"
    s.save(out)
    print(out)


def pick(aid: str, which: str) -> None:
    src = Path(which) if not which.isdigit() else candidates(aid)[int(which)]
    PICKED.mkdir(parents=True, exist_ok=True)
    shutil.copy(src, PICKED / f"{aid}.png")
    print(f"picked {src.name} -> art/picked/{aid}.png")


# --- processing ----------------------------------------------------------------------

def cut_out(im: Image.Image) -> Image.Image:
    """Keys out the (roughly magenta) background. The background colour is measured on the image
    border (the model gives ~(235,4,165), not pure #FF00FF). "Magentaness" m = min(R,B) - G mixes
    linearly between the plastic's value and the background's, so alpha = how far a pixel sits
    from the background towards the plastic. Edge pixels are then un-mixed and despilled."""
    a = np.asarray(im.convert("RGB")).astype(np.float32)
    border = np.concatenate([a[:8].reshape(-1, 3), a[-8:].reshape(-1, 3), a[:, :8].reshape(-1, 3), a[:, -8:].reshape(-1, 3)])
    bg = np.median(border, axis=0)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    m = np.minimum(r, b) - g
    m_bg = float(min(bg[0], bg[2]) - bg[1])
    solid = m < m_bg * 0.15
    m_fg = min(float(np.median(m[solid])) if solid.any() else 0.0, 0.0)
    alpha = np.clip((m_bg - m) / (m_bg - m_fg), 0.0, 1.0)
    alpha[m > m_bg * 0.85] = 0.0  # background and its soft shadows
    safe = np.maximum(alpha, 0.05)[..., None]
    fg = np.clip((a - (1.0 - alpha[..., None]) * bg) / safe, 0, 255)
    fg = np.where(alpha[..., None] > 0.98, a, fg)
    # Despill: no remaining pixel may be more magenta than the plastic itself.
    lo = max(m_fg, 0.0) + 4.0  # greys must stay grey (the wolf picked up a pink cast at 20)
    spill = np.maximum(0.0, np.minimum(fg[..., 0], fg[..., 2]) - fg[..., 1] - lo)
    fg[..., 0] -= spill  # lower both magenta channels: lowering one left greys mauve
    fg[..., 2] -= spill
    rgba = np.dstack([fg, alpha * 255.0]).astype(np.uint8)
    out = Image.fromarray(rgba, "RGBA")
    bbox = Image.fromarray((alpha > 0.5).astype(np.uint8) * 255).getbbox()
    if bbox:
        pad = 4
        bbox = (max(0, bbox[0] - pad), max(0, bbox[1] - pad), min(out.width, bbox[2] + pad), min(out.height, bbox[3] + pad))
        out = out.crop(bbox)
    return out


def mat_cut(im: Image.Image, radius: int = 30) -> Image.Image:
    """Crops a felt battle mat out of the wooden floor it was photographed on (each side: the first
    line whose middle half differs from the outermost line) and rounds its corners with alpha, so it
    lies on the game's own floor."""
    import numpy as np
    from PIL import ImageDraw, ImageFilter
    a = np.asarray(im).astype(float)
    H, W, _ = a.shape

    def first(line, n):
        ref = line(0).mean(0)
        for k in range(n // 4):
            if np.median(np.sqrt(((line(k) - ref) ** 2).sum(1))) > 38:
                return k
        return 0
    l = first(lambda k: a[H // 4:3 * H // 4, k], W) + 3
    r = W - first(lambda k: a[H // 4:3 * H // 4, W - 1 - k], W) - 3
    t = first(lambda k: a[k, W // 4:3 * W // 4], H) + 3
    b = H - first(lambda k: a[H - 1 - k, W // 4:3 * W // 4], H) - 3
    out = im.crop((l, t, r, b)).convert("RGBA")
    mask = Image.new("L", out.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((1, 1, out.width - 2, out.height - 2), radius, fill=255)
    out.putalpha(mask.filter(ImageFilter.GaussianBlur(1.2)))
    return out


def process(ids: list) -> None:
    data = load_assets()
    if ids == ["all"]:
        ids = [p.stem for p in sorted(PICKED.glob("*.png"))]
    for aid in ids:
        src = PICKED / f"{aid}.png"
        if not src.exists():
            print(f"{aid}: not picked yet")
            continue
        a = data["assets"].get(aid, {"kind": "misc"})
        kind = a.get("kind", "misc")
        if kind in ("sheet", "misc"):
            continue  # style references stay in art/picked, not in the game
        im = Image.open(src)
        if kind in ("unit", "object"):
            im = cut_out(im)
            h = a.get("height", UNIT_HEIGHT)
            im = im.resize((max(1, round(im.width * h / im.height)), h), Image.LANCZOS)
        if kind == "icon":  # trimmed, centred in a square
            im = cut_out(im)
            im = im.crop(im.getbbox())
            side = max(im.size)
            sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
            sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
            im = sq.resize((ICON_SIZE, ICON_SIZE), Image.LANCZOS)
        if kind == "battlefield":
            im = mat_cut(im.convert("RGB")).resize((1152, 816), Image.LANCZOS)
            aid = aid.removeprefix("bff_").removeprefix("bf_")
        out = ROOT / a.get("out_dir", OUT_DIRS.get(kind, "assets/misc")) / f"{aid}.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        im.save(out)
        print(f"{aid}: {out.relative_to(ROOT)} {im.size}")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("gen"); g.add_argument("ids", nargs="+"); g.add_argument("--n", type=int, default=2)
    g.add_argument("--extra", default=""); g.add_argument("--ref", action="append", default=[])
    g.add_argument("--no-anchor", action="store_true")
    s = sub.add_parser("sheet"); s.add_argument("ids", nargs="+")
    k = sub.add_parser("pick"); k.add_argument("id"); k.add_argument("which")
    c = sub.add_parser("process"); c.add_argument("ids", nargs="+")
    sub.add_parser("spend")
    args = p.parse_args()
    if args.cmd == "gen":
        gen(args.ids, args.n, args.extra, args.ref, not args.no_anchor)
    elif args.cmd == "sheet":
        sheet(args.ids)
    elif args.cmd == "pick":
        pick(args.id, args.which)
    elif args.cmd == "process":
        process(args.ids)
    elif args.cmd == "spend":
        print(f"{spent()} images, ${spent() * PRICE:.2f}")


if __name__ == "__main__":
    main()
