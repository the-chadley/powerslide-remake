"""Turns generated cockpit pictures (green-screen windows) into the game's
cockpit overlays: <car>.webp, see-through where it was green, and <car>.json
saying where the instruments are (scripts/hud/cockpit_hud.gd). The finished
ones are in assets/cockpits.

    python make_cockpit.py <pictures folder> <output folder>

Pictures are <car without spaces>_gemini.jpg. cockpits.json, beside this
script, gives each one's instruments in picture pixels (dial: centre x, y,
radius; the rest: left, top, right, bottom) and "bottom", how far down the
picture to keep (what's under the dashboard is cut, and the sides to match), and "mirror",
the colour of the rear-view mirror's frame.
Needs Pillow and numpy.
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

SIZE = (2560, 1440)
PITCH = 9.0     # degrees the game's view tips down


def key(img: Image.Image) -> Image.Image:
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


def make(src: Path, dst: Path, spec: dict) -> None:
    img = Image.open(src).convert("RGB")
    w, h = img.size
    b = spec["bottom"]
    x0, cw, ch = w * (1 - b) / 2, w * b, h * b
    img = img.resize(SIZE, Image.LANCZOS, box=(x0, 0, x0 + cw, ch))
    key(img).save(dst.with_suffix(".webp"), quality=90, method=6, alpha_quality=100)
    cx, cy, r = spec["dial"]
    out = {"dial": [(cx - x0) / cw, cy / ch, r / ch], "pitch": PITCH, "mirror": spec["mirror"]}
    for k in ("left", "right", "gear"):
        l, t, rt, bt = spec[k]
        out[k] = [(l - x0) / cw, t / ch, (rt - l) / cw, (bt - t) / ch]
    dst.with_suffix(".json").write_text(json.dumps(out, indent=1))


if __name__ == "__main__":
    pictures, out = Path(sys.argv[1]), Path(sys.argv[2])
    specs = json.loads(Path(__file__).with_name("cockpits.json").read_text())
    for car, spec in specs.items():
        src = pictures / (car.replace(" ", "") + "_gemini.jpg")
        if src.exists():
            make(src, out / car.replace(" ", "_"), spec)
            print(car)
