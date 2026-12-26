#!/usr/bin/env python3
"""App icon and splash.

  python3 tools/art/app_icon.py

- assets/app_icon.png (512): the toy winged helmet (art/picked/icon_toy_app.png, magenta keyed out,
  ink outline) on a navy stitched cardboard badge like the title ribbon. project.godot config/icon.
- assets/splash.png: the main-menu art (assets/ui/menu_art.jpg) as a PNG, so the boot splash
  (stretch Cover) turns seamlessly into the main menu.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from art import cut_out  # noqa: E402

S = 512
K = 4  # supersampling
NAVY = (38, 58, 120)
NAVY_EDGE = (22, 32, 70)
CREAM = (246, 236, 214)
INK = (58, 44, 30)


def badge() -> Image.Image:
    big = S * K
    im = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    r = 96 * K
    d.rounded_rectangle((8 * K, 8 * K, big - 8 * K, big - 8 * K), r, fill=NAVY_EDGE)
    d.rounded_rectangle((16 * K, 16 * K, big - 16 * K, big - 16 * K), r - 8 * K, fill=NAVY)
    # Soft top highlight.
    hl = Image.new("L", (big, big), 0)
    ImageDraw.Draw(hl).ellipse((-big // 4, -big // 2, big + big // 4, big // 2), fill=70)
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle((16 * K, 16 * K, big - 16 * K, big - 16 * K), r - 8 * K, fill=255)
    from PIL import ImageChops
    hl = ImageChops.multiply(hl.filter(ImageFilter.GaussianBlur(60 * K)), mask)
    im.alpha_composite(Image.merge("RGBA", (*[Image.new("L", (big, big), 255)] * 3, hl)))
    # Stitches: dashes along an inset rounded rectangle.
    inset, rr = 40 * K, r - 30 * K
    path = []
    import math
    x0, y0, x1, y1 = inset, inset, big - inset, big - inset
    def arc(cx, cy, a0):
        for i in range(17):
            a = math.radians(a0 + 90 * i / 16)
            path.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    arc(x1 - rr, y0 + rr, 270); arc(x1 - rr, y1 - rr, 0); arc(x0 + rr, y1 - rr, 90); arc(x0 + rr, y0 + rr, 180)
    path.append(path[0])
    dash, gap, w = 22 * K, 14 * K, 7 * K
    on, left = True, dash
    for (ax, ay), (bx, by) in zip(path, path[1:]):
        seg = math.hypot(bx - ax, by - ay); t = 0.0
        while seg - t > 1e-6:
            step = min(left, seg - t)
            if on:
                p0 = (ax + (bx - ax) * t / seg, ay + (by - ay) * t / seg)
                p1 = (ax + (bx - ax) * (t + step) / seg, ay + (by - ay) * (t + step) / seg)
                d.line((p0, p1), fill=CREAM, width=w)
            t += step; left -= step
            if left <= 1e-6:
                on = not on; left = dash if on else gap
    return im.resize((S, S), Image.LANCZOS)


def helmet(size: int) -> Image.Image:
    im = cut_out(Image.open(ROOT / "art/picked/icon_toy_app.png"))
    im = im.crop(im.getbbox())
    side = max(im.size)
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    big = sq.resize((size * K, size * K), Image.LANCZOS)
    a = big.getchannel("A").point(lambda v: 255 if v > 90 else 0)
    grown = a
    for _ in range(4 * K):  # 4 px at 512
        grown = grown.filter(ImageFilter.MaxFilter(3))
    out = Image.new("RGBA", big.size, (0, 0, 0, 0))
    out.paste(Image.new("RGBA", big.size, INK + (255,)), (0, 0), grown.filter(ImageFilter.GaussianBlur(K / 2)))
    out.alpha_composite(big)
    return out.resize((size, size), Image.LANCZOS)


def main() -> None:
    icon = badge()
    h = helmet(392)
    sh = Image.new("RGBA", icon.size, (0, 0, 0, 0))
    sh.paste(Image.new("RGBA", h.size, (10, 12, 30, 140)), ((S - 392) // 2 + 4, (S - 392) // 2 + 14), h.getchannel("A"))
    icon.alpha_composite(sh.filter(ImageFilter.GaussianBlur(8)))
    icon.alpha_composite(h, ((S - 392) // 2, (S - 392) // 2 + 6))
    icon.save(ROOT / "assets/app_icon.png")
    Image.open(ROOT / "assets/ui/menu_art.jpg").convert("RGB").save(ROOT / "assets/splash.png", optimize=True)
    print("assets/app_icon.png, assets/splash.png")


if __name__ == "__main__":
    main()
