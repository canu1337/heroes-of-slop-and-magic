"""Resource icons: the toy-plastic renders (assets/icons/icon_toy_<res>.png, from art.py) with a dark
ink outline so they stay readable at 16-24 px. Writes assets/icons/icon_res_<res>.png (what the game uses).

    python3 tools/art/outline_icons.py
"""
from pathlib import Path
from PIL import Image, ImageChops, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
ICONS = ROOT / "assets" / "icons"
RES = ["gold", "wood", "ore", "crystal", "ichor"]
INK = (58, 44, 30)
SIZE = 96
SS = 4            # supersampling
OUTLINE = 4.5     # px at 96 (about 1 px at 22 px)
MARGIN = 6        # px at 96, room for the outline


def outline(src: Image.Image) -> Image.Image:
    big = SIZE * SS
    inner = (SIZE - 2 * MARGIN) * SS
    im = src.convert("RGBA").resize((inner, inner), Image.LANCZOS)
    canvas = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    off = MARGIN * SS
    canvas.paste(im, (off, off), im)
    a = canvas.getchannel("A").point(lambda v: 255 if v > 90 else 0)
    grown = a
    for _ in range(int(OUTLINE * SS)):  # grow 1 px per pass, alternating square / cross for a rounder edge
        grown = grown.filter(ImageFilter.MaxFilter(3))
    grown = grown.filter(ImageFilter.GaussianBlur(SS * 0.6))
    ink = Image.new("RGBA", (big, big), INK + (255,))
    ink.putalpha(grown)
    out = Image.alpha_composite(ink, canvas)
    return out.resize((SIZE, SIZE), Image.LANCZOS)


if __name__ == "__main__":
    for r in RES:
        outline(Image.open(ICONS / f"icon_toy_{r}.png")).save(ICONS / f"icon_res_{r}.png")
        print("icon_res_" + r)
