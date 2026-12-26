#!/usr/bin/env python3
"""Builds the UI's 9-slice pieces (assets/ui/*.png): stitched cream cards, ribbon headers, token
buttons (states), bars. Drawn in code at 4x and downscaled, so edges and stitches are antialiased.

Tiling contract with UiTheme.box(): each piece has `pad` px of baked shadow around a rounded body of
radius `r`; its 9-slice margin is M = pad + r + 2. The middle band (between the margins) is a whole
number of stitch periods and the straight stitches are phased from M, so Godot can TILE the middle
(AXIS_STRETCH_MODE_TILE_FIT) without stretching the dashes."""
import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/ui"
S = 4  # supersampling
PAPER = Image.open(OUT / "card_tex.png").convert("RGB")
NAVY, RED = (38, 60, 112), (150, 42, 40)


def paper(size, tint=(1, 1, 1)):
    big = PAPER.resize((PAPER.width * S, PAPER.height * S), Image.BICUBIC)
    t = Image.new("RGB", size)
    for y in range(0, size[1], big.height):
        for x in range(0, size[0], big.width):
            t.paste(big, (x, y))
    return t.point(lambda v: v)  if tint == (1, 1, 1) else Image.merge("RGB", [
        c.point(lambda v, k=k: min(255, int(v * k))) for c, k in zip(t.split(), tint)])


def piece(name, r, pad=4, mid=40, fill=None, tint=(1, 1, 1), edge=(140, 112, 72), stitch=None, inset=5,
          dash=5, gap=3, shadow=3, highlight=True, stitch_w=1.6, edge_w=2):
    M = pad + r + 2
    P = dash + gap
    assert mid % P == 0, (name, mid, P)
    W = H = 2 * M + mid
    w, h = W * S, H * S
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    body_box = (pad * S, pad * S, w - pad * S - 1, h - pad * S - 1)
    if shadow:
        sh = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle((body_box[0] + S, body_box[1] + shadow * S, body_box[2] + S,
                                              body_box[3] + shadow * S), r * S, fill=(30, 15, 5, 130))
        out = Image.alpha_composite(out, sh.filter(ImageFilter.GaussianBlur(1.5 * S)))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle(body_box, r * S, fill=255)
    body = (paper((w, h), tint) if fill is None else Image.new("RGB", (w, h), fill[:3])).convert("RGBA")
    if fill is not None and len(fill) > 3:
        mask = mask.point(lambda v: v * fill[3] // 255)
    body.putalpha(mask)
    out = Image.alpha_composite(out, body)
    d = ImageDraw.Draw(out)
    d.rounded_rectangle(body_box, r * S, outline=edge + (255,) if len(edge) == 3 else edge, width=edge_w * S)
    if highlight:
        d.line((body_box[0] + r * S, body_box[1] + edge_w * S + S, body_box[2] - r * S, body_box[1] + edge_w * S + S),
               fill=(255, 255, 255, 90), width=S)
    if stitch:
        col = stitch + (210,) if len(stitch) == 3 else stitch
        x0, y0 = pad + inset, pad + inset
        x1, y1 = W - pad - inset, H - pad - inset
        rr = max(2.0, r - inset)
        sw = stitch_w * S

        def straight(a, b, fixed, horizontal):
            # Dashes where (t - M) mod P < dash: the same phase in every tile of the middle band.
            k = math.floor((a - M) / P) - 1
            while True:
                s = M + k * P
                if s > b:
                    break
                lo, hi = max(a, s), min(b, s + dash)
                if hi - lo > 0.8:
                    if horizontal:
                        d.line((lo * S, fixed * S, hi * S, fixed * S), fill=col, width=round(sw))
                    else:
                        d.line((fixed * S, lo * S, fixed * S, hi * S), fill=col, width=round(sw))
                k += 1
        straight(x0 + rr, x1 - rr, y0, True)
        straight(x0 + rr, x1 - rr, y1, True)
        straight(y0 + rr, y1 - rr, x0, False)
        straight(y0 + rr, y1 - rr, x1, False)
        # Corner arcs: one short stitch centred on each.
        for cx, cy, a0 in [(x0 + rr, y0 + rr, 180), (x1 - rr, y0 + rr, 270), (x1 - rr, y1 - rr, 0), (x0 + rr, y1 - rr, 90)]:
            arc_len = math.pi / 2 * rr
            span = min(90.0, dash / arc_len * 90.0)
            mid_a = a0 + 45
            d.arc(((cx - rr) * S, (cy - rr) * S, (cx + rr) * S, (cy + rr) * S), mid_a - span / 2, mid_a + span / 2,
                  fill=col, width=round(sw))
    out = out.resize((W, H), Image.LANCZOS)
    out.save(OUT / f"{name}.png")
    return M


# Cards (main panels: stitched; boxes inside cards: plain)
piece("card", 14, pad=6, mid=120, edge=(150, 125, 85), stitch=(150, 120, 80), inset=7, dash=6, gap=4, shadow=4)
piece("card_inset", 10, pad=0, mid=40, tint=(0.95, 0.92, 0.86), edge=(160, 136, 96), shadow=0, highlight=False)
piece("card_selected", 10, pad=0, mid=40, tint=(1.0, 0.97, 0.86), edge=(214, 160, 40), shadow=0, highlight=False)
# Small stitched card (turn order, army slots)
piece("card_small", 8, pad=0, mid=40, edge=(150, 125, 85), stitch=(150, 120, 80), inset=4, dash=4, gap=4, shadow=0,
      stitch_w=1.3)
piece("card_small_current", 8, pad=0, mid=40, tint=(1.0, 0.97, 0.86), edge=(214, 160, 40), stitch=(190, 140, 40),
      inset=4, dash=4, gap=4, shadow=0, stitch_w=1.3, edge_w=3)
# Ribbon headers (felt-like, stitched)
piece("ribbon_navy", 8, mid=40, fill=NAVY, edge=(22, 36, 70), stitch=(200, 210, 235, 180), inset=4)
piece("ribbon_red", 8, mid=40, fill=RED, edge=(90, 22, 20), stitch=(240, 200, 190, 180), inset=4)
# Small tags (unit counts on turn-order cards)
piece("tag_navy", 5, pad=0, mid=12, fill=NAVY, edge=(22, 36, 70), stitch=(200, 210, 235, 170), inset=2.5, dash=3,
      gap=3, shadow=0, stitch_w=1.0, edge_w=1, highlight=False)
piece("tag_red", 5, pad=0, mid=12, fill=RED, edge=(90, 22, 20), stitch=(240, 200, 190, 170), inset=2.5, dash=3,
      gap=3, shadow=0, stitch_w=1.0, edge_w=1, highlight=False)
# Threat tags (map context card), one per rating
for _name, _fill in [("trivial", (112, 128, 104)), ("easy", (62, 122, 46)), ("fair", (176, 132, 30)),
                     ("hard", (196, 96, 30)), ("deadly", RED)]:
    _edge = tuple(int(c * 0.55) for c in _fill)
    piece("tag_" + _name, 5, pad=0, mid=12, fill=_fill, edge=_edge, stitch=(245, 235, 215, 170), inset=2.5,
          dash=3, gap=3, shadow=0, stitch_w=1.0, edge_w=1, highlight=False)
# Token buttons: cardboard, raised; states
piece("btn", 10, mid=40, edge=(140, 112, 72))
piece("btn_hover", 10, mid=40, edge=(214, 160, 40))
piece("btn_pressed", 10, mid=40, tint=(0.93, 0.88, 0.78), edge=(140, 112, 72), shadow=1, highlight=False)
piece("btn_disabled", 10, mid=40, fill=(205, 196, 178, 200), edge=(160, 150, 130, 200), shadow=0, highlight=False)
piece("btn_navy", 10, mid=40, fill=NAVY, edge=(20, 32, 64), stitch=(200, 210, 235, 160))
piece("btn_navy_hover", 10, mid=40, fill=(52, 80, 145), edge=(214, 160, 40), stitch=(220, 228, 245, 180))
piece("btn_red", 10, mid=40, fill=RED, edge=(80, 20, 18), stitch=(240, 200, 190, 160))
piece("btn_red_hover", 10, mid=40, fill=(178, 56, 52), edge=(214, 160, 40), stitch=(250, 215, 205, 180))
# Focus ring (pad / keyboard), drawn over any button
fr = Image.new("RGBA", (72 * S, 48 * S), (0, 0, 0, 0))
ImageDraw.Draw(fr).rounded_rectangle((S, S, 71 * S - 1, 47 * S - 1), 12 * S, outline=(240, 190, 50, 255), width=3 * S)
fr.resize((72, 48), Image.LANCZOS).save(OUT / "focus.png")
# Bars
piece("bar_bg", 7, mid=16, dash=4, gap=4, fill=(90, 70, 50), edge=(60, 45, 30), highlight=False, shadow=0)
for n, c in [("bar_mana", (70, 130, 220)), ("bar_move", (90, 170, 80)), ("bar_xp", (220, 170, 50)), ("bar_hp", (200, 60, 50))]:
    piece(n, 7, mid=16, dash=4, gap=4, fill=c, edge=tuple(int(v * 0.6) for v in c), shadow=0)


# Slider knob: a round cardboard token (ink outline, cream face, soft shadow), plain + highlighted.
def knob(name, face, ring):
    K = 4
    size = 30 * K
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sh = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse((4 * K, 6 * K, 27 * K, 29 * K), fill=(40, 20, 5, 110))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(2 * K)))
    d = ImageDraw.Draw(im)
    d.ellipse((3 * K, 3 * K, 26 * K, 26 * K), fill=(58, 44, 30, 255))
    d.ellipse((5 * K, 5 * K, 24 * K, 24 * K), fill=ring)
    d.ellipse((8 * K, 8 * K, 21 * K, 21 * K), fill=face)
    d.arc((9 * K, 9 * K, 20 * K, 20 * K), 200, 290, fill=(255, 255, 255, 150), width=int(1.5 * K))
    im.resize((30, 30), Image.LANCZOS).save(OUT / f"{name}.png")


knob("knob", (251, 241, 220, 255), (214, 190, 150, 255))
knob("knob_hl", (251, 241, 220, 255), (214, 160, 40, 255))
print("ok")
