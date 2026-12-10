"""Turns a generated cockpit picture (green-screen windows) into the game's
cockpit overlay: hd_cars/<car>/cockpit.png, see-through where it was green.

    python make_cockpit.py <picture> <hd_cars folder> "<car>"

Where the instruments are goes in cockpit.json beside it (see
scripts/hud/cockpit_hud.gd); write that by hand from the picture.
Needs Pillow and numpy.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

SCALE = 2


def key(img: Image.Image) -> Image.Image:
    img = img.convert("RGB")
    img = img.resize((img.width * SCALE, img.height * SCALE), Image.LANCZOS)
    img = img.filter(ImageFilter.UnsharpMask(2, 60, 2))
    c = np.asarray(img).astype(np.float32)
    other = np.maximum(c[..., 0], c[..., 2])
    green = c[..., 1] - other
    # The screen's own green, from its purest pixels.
    pure = green > 170
    screen = np.median(c[pure], axis=0) if pure.any() else np.array([0, 255, 0], np.float32)
    full = screen[1] - max(screen[0], screen[2])
    a = 1.0 - np.clip((green - 25.0) / (full * 0.8 - 25.0), 0.0, 1.0)
    # Take the screen's share out of half-covered edge pixels, then any
    # green left over.
    out = (c - (1.0 - a)[..., None] * screen) / np.maximum(a, 0.05)[..., None]
    out[..., 1] = np.minimum(out[..., 1], np.maximum(out[..., 0], out[..., 2]) * 1.02)
    out[a < 0.02] = 0
    rgba = np.dstack([np.clip(out, 0, 255), a * 255.0]).round().astype(np.uint8)
    return Image.fromarray(rgba, "RGBA")


if __name__ == "__main__":
    src, hd_cars, car = sys.argv[1:4]
    dst = Path(hd_cars) / car / "cockpit.png"
    key(Image.open(src)).save(dst, optimize=True)
    print(dst)
