#!/usr/bin/env python3
"""Makes a texture tileable: blends it with a copy rolled by half its size, weighted so each copy's
seams fall where the other dominates, then resizes. Usage: seamless.py in.png out.png SIZE"""
import sys
import numpy as np
from PIL import Image

src, dst, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
a = np.asarray(Image.open(src).convert("RGB")).astype(np.float32)
h, w = a.shape[:2]
rolled = np.roll(a, (h // 2, w // 2), axis=(0, 1))
# Weight of the original: 1 in the middle, 0 at the edges (where its own wrap seam would show).
wy = np.sin(np.linspace(0, np.pi, h))[:, None]
wx = np.sin(np.linspace(0, np.pi, w))[None, :]
wgt = (wy * wx) ** 0.7
out = a * wgt[..., None] + rolled * (1 - wgt[..., None])
Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).resize((size, size), Image.LANCZOS).save(dst)
