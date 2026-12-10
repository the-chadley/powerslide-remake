"""Sharpens a track's original textures, four times larger (eight for the
small ones), into hd_textures/ (never committed: they come from the original's
art, so they stay on this PC).

  python tools/upscale_textures.py <folder of <track>/<texture>.png> <realesrgan-ncnn-vulkan> <track>...

Real-ESRGAN does the enlarging. It invents detail, which suits stone and wood
but garbles small lettering, so signs (TEXT) take mostly a plain enlargement
and keep their own words.
"""
import sys, os, subprocess, tempfile
import numpy as np
from PIL import Image, ImageFilter

P = 16   # wrapped border, so tiling textures still tile
TEXT = ("wanted", "seaview", "preservation", "shp_logos", "sign1", "sign2", "startline",
        "snowplow_unique", "tyres", "waterfall", "lt_pole", "wl_bricks", "metal15",
        "billboard", "sign", "logo", "burro", "kitty", "welcome", "area_", "d.r.t", "clearance",
        "radioactive", "cheat", "_code", "_graf", "tarp", "cafe_overhang", "whatson", "construction",
        "ticketmachines", "timetable", "multilink", "memory_upgrade", "nicks", "impatient", "grafitti",
        "_mark", "bullseye", "aztek", "finish", "rb_team", "pandg", "raterpilla", "nep_plaza_level_3",
        "food&wine", "monorail_station", "graffed", "trnsptble")


def wrap(im):
    w, h = im.size
    o = Image.new("RGB", (w + 2 * P, h + 2 * P))
    for dx in (-w, 0, w):
        for dy in (-h, 0, h):
            o.paste(im, (P + dx, P + dy))
    return o


def keep_colour(img, like):
    """img's detail with like's colours."""
    soft = ImageFilter.GaussianBlur(10)
    d = np.asarray(img, np.float32) + np.asarray(like.filter(soft), np.float32) - np.asarray(img.filter(soft), np.float32)
    return Image.fromarray(np.clip(d + 0.5, 0, 255).astype(np.uint8))


src, exe = sys.argv[1:3]
dst = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hd_textures")
for t in sys.argv[3:]:
    os.makedirs(os.path.join(dst, t), exist_ok=True)
    open(os.path.join(dst, ".gdignore"), "a").close()
    with tempfile.TemporaryDirectory() as tmp:
        a, b = os.path.join(tmp, "in"), os.path.join(tmp, "out")
        os.makedirs(a), os.makedirs(b)
        names = [f for f in os.listdir(os.path.join(src, t)) if f.endswith(".png")]
        for f in names:
            wrap(Image.open(os.path.join(src, t, f)).convert("RGB")).save(os.path.join(a, f))
        subprocess.run([exe, "-i", a, "-o", b, "-n", "realesrgan-x4plus"], check=True, capture_output=True)
        # Small textures (all but signs) go round again.
        a2, c = os.path.join(tmp, "in2"), os.path.join(tmp, "out2")
        os.makedirs(a2), os.makedirs(c)
        again = [f for f in names if max(Image.open(os.path.join(src, t, f)).size) <= 128
                 and not any(k in f for k in TEXT)]
        for f in again:
            Image.open(os.path.join(b, f)).convert("RGB").save(os.path.join(a2, f))
        if again:
            subprocess.run([exe, "-i", a2, "-o", c, "-n", "realesrgan-x4plus"], check=True, capture_output=True)
        for f in names:
            small = Image.open(os.path.join(a, f)).convert("RGB")
            big = Image.open(os.path.join(b, f)).convert("RGB")
            if any(k in f for k in TEXT):
                plain = small.resize(big.size, Image.BICUBIC).filter(ImageFilter.UnsharpMask(4, 110, 2))
                big = Image.blend(plain, big, 0.35)
            k = 4
            if f in again:
                # The second pass drifts in colour: keep its detail only.
                more = Image.open(os.path.join(c, f)).convert("RGB").resize((big.width * 2, big.height * 2), Image.LANCZOS)
                big = keep_colour(more, big.resize(more.size, Image.BICUBIC))
                k = 8
            w, h = big.size
            big.crop((k * P, k * P, w - k * P, h - k * P)).save(os.path.join(dst, t, f[:-4] + ".jpg"), quality=93)
    print(t, len(names), "twice:", len(again))
