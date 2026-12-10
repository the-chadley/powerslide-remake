"""Packs sky panoramas for the game: the sky half only, the sun in the middle.

  python tools/pack_sky.py <folder of Poly Haven <name>_puresky.jpg> assets/sky <name>...

Each becomes assets/sky/<name>.webp: 8192 wide, from straight up to 6 degrees
below the horizon, rolled so the brightest direction is at the centre (the
game turns it to the track's own sun).
"""
import sys, os
import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
src, dst = sys.argv[1:3]
os.makedirs(dst, exist_ok=True)
W = 8192
for name in sys.argv[3:]:
    im = Image.open(os.path.join(src, name + "_puresky.jpg")).convert("RGB").resize((W, W // 2), Image.LANCZOS)
    small = np.asarray(im.resize((360, 180), Image.BOX)).astype(float).mean(axis=2)[10:92]
    blur = sum(np.roll(np.roll(small, dx, 1), dy, 0) for dx in range(-3, 4) for dy in range(-3, 4))
    col = int(np.unravel_index(blur.argmax(), blur.shape)[1]) * W // 360
    a = np.roll(np.asarray(im), W // 2 - col, axis=1)[: W * 96 // 360 // 4 * 4]
    Image.fromarray(a).save(os.path.join(dst, name + ".webp"), quality=88, method=6)
    f = os.path.getsize(os.path.join(dst, name + ".webp"))
    hz = a[int(W * 85 / 360):int(W * 90 / 360)].mean(axis=(0, 1)).astype(int)
    print(name, a.shape, f >> 10, "KB; horizon", hz, "mean", a.mean(axis=(0, 1)).astype(int))
