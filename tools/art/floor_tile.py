#!/usr/bin/env python3
"""Builds a seamless wooden floor (assets/ui/floor.png) from the generated floor photo
(art/picked/tex_floor.png): cuts it into planks along its grooves and joints, flattens the lighting,
and re-lays them in ROWS rows around a cylinder of width W with staggered joints, so the texture
tiles both ways with no visible seam. Usage: floor_tile.py [seed]"""
import random
import sys
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "art/picked/tex_floor.png"
OUT = ROOT / "assets/ui/floor.png"
ROWS, ROW_H, W = 8, 170, 1920  # source px; the result is scaled by SCALE
SCALE = 1.25

rng = random.Random(int(sys.argv[1]) if len(sys.argv) > 1 else 3)
a = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32)
lum = a.mean(2)
H0, W0 = lum.shape

# Grooves between rows: dark local minima of the row means.
rm = np.convolve(lum.mean(1), np.ones(5) / 5, "same")
gaps = [i for i in range(3, H0 - 3) if rm[i] == rm[i - 3:i + 4].min() and rm[i] < np.median(rm) - 8]
gaps = [g for k, g in enumerate(gaps) if k == 0 or g - gaps[k - 1] > 100]
bounds = [0] + gaps + [H0] if gaps[0] > 100 else gaps + [H0]


def smooth(v, n):
    return np.convolve(np.pad(v, n // 2, mode="edge"), np.ones(n) / n, "valid")


pieces = []
target = lum.mean()
mean_rgb = a.reshape(-1, 3).mean(0)
for i in range(len(bounds) - 1):
    y0, y1 = bounds[i], bounds[i + 1]
    if y1 - y0 < 120:
        continue
    strip = a[y0:y1]
    cm = strip.mean((0, 2))
    d = cm - smooth(cm, 81)
    joints = [x for x in range(3, W0 - 3) if d[x] == d[max(0, x - 10):x + 11].min() and d[x] < -12]
    cuts = [0] + joints + [W0]
    for k in range(len(cuts) - 1):
        x0, x1 = cuts[k] + 4, cuts[k + 1] - 4
        if x1 - x0 < 200:
            continue
        p = strip[:, x0:x1]
        # Flatten lighting along the plank and between planks (each plank keeps a slight own tone).
        col = smooth(p.mean((0, 2)), 151)
        p = p * (target / col)[None, :, None]
        p = p * (mean_rgb / p.reshape(-1, 3).mean(0))[None, None, :]  # same hue for every plank
        p = p * rng.uniform(0.96, 1.04)
        # Planks are long: stretch along the grain.
        pimg = Image.fromarray(np.clip(p, 0, 255).astype(np.uint8)).resize((p.shape[1] * 2, ROW_H), Image.LANCZOS)
        pieces.append(np.asarray(pimg).astype(np.float32))
print(f"{len(pieces)} plank pieces from {len(bounds) - 1} rows")

out = np.zeros((ROWS * ROW_H, W, 3), np.float32)
for r in range(ROWS):
    x = rng.randrange(W)
    end = x + W
    while x < end:
        p = pieces[rng.randrange(len(pieces))]
        if rng.random() < 0.5:
            p = p[:, ::-1]
        n = min(rng.randint(700, 1300), p.shape[1], end - x)
        if end - x - n < 400:  # don't leave a sliver: stretch this plank to the end
            n = min(end - x, p.shape[1])
            if n < end - x:
                p = np.asarray(Image.fromarray(p.astype(np.uint8)).resize((end - x, ROW_H), Image.LANCZOS)).astype(np.float32)
                n = end - x
        s = rng.randrange(0, p.shape[1] - n + 1)
        seg = p[:, s:s + n].copy()
        seg[:, :3] *= np.array([0.55, 0.7, 0.85])[None, :, None]  # the joint: a dark groove
        cols = (np.arange(n) + x) % W
        out[r * ROW_H:(r + 1) * ROW_H, cols] = seg
        x += n
    out[r * ROW_H:r * ROW_H + 3] *= np.array([0.55, 0.7, 0.85])[:, None, None]  # groove above the row

img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))
img = img.resize((round(W * SCALE), round(ROWS * ROW_H * SCALE)), Image.LANCZOS)
img.save(OUT)
print(OUT.relative_to(ROOT), img.size)
