"""Mouse cursor in the UI's toy style: a cream arrow with a dark ink outline, a lit edge and a soft drop shadow
(drawn 8x and shrunk, for clean edges). Writes assets/ui/cursor.png (hotspot = the tip at (4, 3)), set by
UiTheme.apply_cursor.  python3 tools/art/cursor.py [size=32]
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent.parent
OUT = ROOT / "assets" / "ui" / "cursor.png"
CREAM = (246, 231, 196, 255)     # the UI's cream (Palette / card pieces)
LIT = (255, 248, 230, 255)
INK = (58, 44, 30, 255)          # Palette.INK
GOLD = (226, 178, 74, 255)       # the selection gold


def main() -> None:
    size = int(sys.argv[1]) if len(sys.argv) > 1 else 32
    k = 8
    S = size * k
    # Arrow outline in a 32-unit grid, tip at (4, 3.5).
    u = S / 32.0
    arrow = [(4, 3.5), (4, 23), (9, 18.5), (12.8, 26.5), (16.2, 25), (12.6, 17.3), (19, 17.3)]
    pts = [(x * u, y * u) for x, y in arrow]
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    # Soft shadow, down-right (light from the upper left, as everywhere in the game).
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([(x + 1.6 * u, y + 2.0 * u) for x, y in pts], fill=(30, 15, 5, 110))
    sh = sh.filter(ImageFilter.GaussianBlur(1.2 * u))
    img.alpha_composite(sh)
    # Body mask; the ink outline is the mask grown by ~2 units (even all round), then the cream body on top.
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    grow = int(1.8 * u) | 1
    outline = mask.filter(ImageFilter.MaxFilter(grow * 2 + 1))
    img.paste(Image.new("RGBA", (S, S), INK), (0, 0), outline)
    img.paste(Image.new("RGBA", (S, S), CREAM), (0, 0), mask)
    # Shading: the lower-right half a touch darker (lit from the upper left, like the toys).
    shade = Image.new("L", (S, S), 0)
    ImageDraw.Draw(shade).polygon([pts[3], pts[4], pts[5], pts[6], (pts[0][0] + 9 * u, pts[0][1] + 9 * u)], fill=60)
    shade = Image.composite(shade, Image.new("L", (S, S), 0), mask).filter(ImageFilter.GaussianBlur(1.5 * u))
    img.paste(Image.new("RGBA", (S, S), (150, 110, 60, 255)), (0, 0), shade)
    out = img.resize((size, size), Image.LANCZOS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    out.save(OUT)
    print(f"{OUT} ({size} px, hotspot 4,3)")


if __name__ == "__main__":
    main()
