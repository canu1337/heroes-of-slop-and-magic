#!/usr/bin/env python3
"""Builds the UI's 9-slice pieces (assets/ui/*.png) from the cardboard texture: stitched cream cards,
ribbon headers, token buttons (states), bars. Drawn in code so stitches and edges stay regular.
Margins for each piece are listed in MARGINS (read by UiTheme)."""
import json
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/ui"
CARD = Image.open(OUT / "card_tex.png").convert("RGB")


def tex_fill(size, tint=(1, 1, 1)):
    w, h = size
    t = Image.new("RGB", size)
    for y in range(0, h, CARD.height):
        for x in range(0, w, CARD.width):
            t.paste(CARD, (x, y))
    a = np.asarray(t).astype(np.float32) * np.array(tint, np.float32)
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def rounded_mask(size, r, inset=0):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle((inset, inset, size[0] - 1 - inset, size[1] - 1 - inset), r, fill=255)
    return m


def stitches(d, box, r, col, dash=6, gap=4, width=2):
    """Running stitch along a rounded rectangle outline."""
    x0, y0, x1, y1 = box
    pts = []
    import math
    def arc(cx, cy, a0, a1):
        for i in range(12):
            a = math.radians(a0 + (a1 - a0) * i / 11)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    arc(x0 + r, y0 + r, 180, 270); arc(x1 - r, y0 + r, 270, 360); arc(x1 - r, y1 - r, 0, 90); arc(x0 + r, y1 - r, 90, 180)
    pts.append(pts[0])
    on, left = True, dash
    for i in range(1, len(pts)):
        ax, ay = pts[i - 1]; bx, by = pts[i]
        seg = math.hypot(bx - ax, by - ay); pos = 0.0
        while pos < seg - 1e-6:
            step = min(left, seg - pos)
            if on:
                t0, t1 = pos / seg, (pos + step) / seg
                d.line((ax + (bx - ax) * t0, ay + (by - ay) * t0, ax + (bx - ax) * t1, ay + (by - ay) * t1), fill=col, width=width)
            pos += step; left -= step
            if left <= 1e-6:
                on = not on; left = dash if on else gap


def card(name, size=(96, 96), r=14, tint=(1, 1, 1), edge=(150, 125, 85), stitch=(150, 120, 80), shadow=True, stitch_inset=7):
    pad = 6 if shadow else 0
    W, H = size[0] + pad * 2, size[1] + pad * 2
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    if shadow:  # soft drop shadow onto the floor, offset down-right (light from the upper left)
        sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle((pad + 2, pad + 4, W - pad + 1, H - pad + 3), r, fill=(30, 15, 5, 140))
        out = Image.alpha_composite(out, sh.filter(ImageFilter.GaussianBlur(3)))
    body = tex_fill(size, tint).convert("RGBA")
    body.putalpha(rounded_mask(size, r))
    d = ImageDraw.Draw(body)
    d.rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), r, outline=edge + (255,), width=2)
    # Top highlight / bottom shade: a thick card edge.
    d.line((r, 2, size[0] - r, 2), fill=(255, 255, 255, 90), width=1)
    d.line((r, size[1] - 3, size[0] - r, size[1] - 3), fill=(0, 0, 0, 50), width=1)
    if stitch:
        stitches(d, (stitch_inset, stitch_inset, size[0] - 1 - stitch_inset, size[1] - 1 - stitch_inset), max(4, r - stitch_inset), stitch + (200,))
    out.alpha_composite(body, (pad, pad))
    out.save(OUT / f"{name}.png")
    return pad


def flat(name, size, r, fill, edge, shadow=0, highlight=True, stitch=None, inset=5):
    pad = 4
    W, H = size[0] + pad * 2, size[1] + pad * 2
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    if shadow:
        sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle((pad, pad + shadow, W - pad - 1, H - pad - 1 + shadow), r, fill=(30, 15, 5, 150))
        out = Image.alpha_composite(out, sh.filter(ImageFilter.GaussianBlur(1.5)))
    b = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(b)
    if isinstance(fill, str) and fill == "card":
        t = tex_fill(size).convert("RGBA"); t.putalpha(rounded_mask(size, r)); b = t; d = ImageDraw.Draw(b)
    else:
        d.rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), r, fill=fill)
    d.rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), r, outline=edge, width=2)
    if highlight:
        d.line((r, 2, size[0] - r, 2), fill=(255, 255, 255, 110), width=1)
    if stitch:
        stitches(d, (inset, inset, size[0] - 1 - inset, size[1] - 1 - inset), max(3, r - inset), stitch, dash=5, gap=3, width=1)
    out.alpha_composite(b, (pad, pad))
    out.save(OUT / f"{name}.png")


NAVY, RED = (38, 60, 112), (150, 42, 40)
card("card")                                         # main panel
card("card_inset", size=(64, 64), r=10, tint=(0.95, 0.92, 0.86), shadow=False, stitch=None)  # boxes inside cards
card("card_selected", size=(64, 64), r=10, tint=(1.0, 0.97, 0.86), edge=(214, 160, 40), shadow=False, stitch=None)
# Ribbon headers (felt-like, stitched)
flat("ribbon_navy", (64, 32), 8, NAVY + (255,), (22, 36, 70, 255), stitch=(200, 210, 235, 170), inset=4)
flat("ribbon_red", (64, 32), 8, RED + (255,), (90, 22, 20, 255), stitch=(240, 200, 190, 170), inset=4)
# Token buttons: cardboard, raised; states
flat("btn", (64, 40), 10, "card", (140, 112, 72, 255), shadow=3)
flat("btn_hover", (64, 40), 10, "card", (214, 160, 40, 255), shadow=3)
flat("btn_pressed", (64, 40), 10, (222, 206, 172, 255), (140, 112, 72, 255), shadow=1, highlight=False)
flat("btn_disabled", (64, 40), 10, (205, 196, 178, 200), (160, 150, 130, 200), shadow=0, highlight=False)
flat("btn_navy", (64, 40), 10, NAVY + (255,), (20, 32, 64, 255), shadow=3, stitch=(200, 210, 235, 150))
flat("btn_navy_hover", (64, 40), 10, (52, 80, 145, 255), (214, 160, 40, 255), shadow=3, stitch=(220, 228, 245, 170))
flat("btn_red", (64, 40), 10, RED + (255,), (80, 20, 18, 255), shadow=3, stitch=(240, 200, 190, 150))
flat("btn_red_hover", (64, 40), 10, (178, 56, 52, 255), (214, 160, 40, 255), shadow=3, stitch=(250, 215, 205, 170))
# Focus ring (pad / keyboard), drawn over any button
fr = Image.new("RGBA", (72, 48), (0, 0, 0, 0)); ImageDraw.Draw(fr).rounded_rectangle((1, 1, 70, 46), 12, outline=(240, 190, 50, 255), width=3); fr.save(OUT / "focus.png")
# Bars
flat("bar_bg", (40, 14), 7, (90, 70, 50, 255), (60, 45, 30, 255), highlight=False)
for n, c in [("bar_mana", (70, 130, 220)), ("bar_move", (90, 170, 80)), ("bar_xp", (220, 170, 50)), ("bar_hp", (200, 60, 50))]:
    flat(n, (40, 14), 7, c + (255,), tuple(int(v * 0.6) for v in c) + (255,), highlight=True)
MARGINS = {"card": 26, "card_inset": 12, "card_selected": 12, "ribbon_navy": 12, "ribbon_red": 12,
           "btn": 14, "bar": 8}
(OUT / "margins.json").write_text(json.dumps(MARGINS))
print("ok")
