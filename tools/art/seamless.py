#!/usr/bin/env python3
"""Makes a texture tileable, one axis at a time, then resizes. Usage: seamless.py in.png out.png SIZE

For each axis: blend the image with a copy rolled by half its size along that axis. The original's
weight is sin(pi * t) along the axis (1 in the middle, 0 at both edges), so the wrap seam at the edges
comes from the rolled copy (whose middle it is) and the rolled copy's own seam, in the middle, is
covered by the original at full weight. Doing x then y (rolling along y keeps x tileable) leaves no seam
at all; blending both axes at once with one 2D weight left a cross-shaped seam through the middle near
the edges (the water's visible line on the map, 2026-12-28)."""
import sys
import numpy as np
from PIL import Image


def tile_axis(a: np.ndarray, axis: int) -> np.ndarray:
    n = a.shape[axis]
    rolled = np.roll(a, n // 2, axis=axis)
    # Sample sin at pixel centres: the weight is never exactly 0 or 1 at a seam line.
    w = np.sin(np.pi * (np.arange(n) + 0.5) / n)
    shape = [1, 1, 1]
    shape[axis] = n
    w = w.reshape(shape)
    return a * w + rolled * (1 - w)


src, dst, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
a = np.asarray(Image.open(src).convert("RGB")).astype(np.float32)
a = tile_axis(tile_axis(a, 1), 0)
Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).resize((size, size), Image.LANCZOS).save(dst)
