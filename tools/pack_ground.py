"""Packs the ground materials the remake ships (assets/ground) from CC0 source
maps by Poly Haven (polyhaven.com). Needs numpy and Pillow.

  python tools/pack_ground.py <folder of <name>_{Diffuse,nor_gl,Rough,Displacement}.jpg> assets/ground

Per layer, two 1024 x 1024 images:
  <layer>_detail.webp  RGB = colour against its own local average (0.5 = the
                       same), so the original track texture keeps setting the
                       colour; A = height
  <layer>_normal.webp  RG = normal (OpenGL style), B = roughness
"""
import sys, os
import numpy as np
from PIL import Image

N = 1024
rng = np.random.default_rng(7)


def load(src, name, kind, mode):
    im = Image.open(os.path.join(src, f"{name}_{kind}.jpg")).convert(mode).resize((N, N), Image.LANCZOS)
    return np.asarray(im, dtype=np.float32) / 255.0


def blur(a, sigma):
    """Gaussian blur that wraps at the edges, so tiles stay tiles."""
    f = np.fft.fftfreq(N)
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    if a.ndim == 3:
        return np.stack([blur(a[..., c], sigma) for c in range(a.shape[2])], -1)
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g)).astype(np.float32)


def norm01(a, lo=0.5, hi=99.5):
    p, q = np.percentile(a, [lo, hi])
    return np.clip((a - p) / max(q - p, 1e-6), 0, 1)


def fbm(sigma):
    n = blur(rng.standard_normal((N, N)).astype(np.float32), sigma)
    return n / n.std()


def normals(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, dy, np.ones_like(h)], -1)   # image v runs down, GL y up
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def mix_normals(a, b):
    n = np.stack([a[..., 0] + b[..., 0], a[..., 1] + b[..., 1], a[..., 2] * b[..., 2]], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def ripples(waves, warp):
    """Wind ripples: warped waves, steep on the lee side."""
    y, x = np.mgrid[0:N, 0:N].astype(np.float32) / N
    ph = waves * y + 3 * x + warp * fbm(60) * 0.5 + warp * 0.35 * fbm(22)
    f = ph % 1.0
    wave = np.where(f < 0.7, f / 0.7, (1 - f) / 0.3)
    wave = blur(wave.astype(np.float32), 2.2)
    return norm01(wave * (0.75 + 0.25 * np.tanh(fbm(70))))


def layer(src, out, name, tex, hp, gain, extra=None, extra_mix=0.0, extra_n=0.0, keep_n=1.0, grey=0.0):
    d = load(src, tex, "Diffuse", "RGB")
    lin = np.where(d <= 0.04045, d / 12.92, ((d + 0.055) / 1.055) ** 2.4)
    ratio = lin / np.maximum(blur(lin, hp), 0.01)
    if grey:
        ratio = ratio * (1 - grey) + ratio.mean(-1, keepdims=True) * grey
    ratio = 1 + (ratio - 1) * gain
    ratio /= ratio.mean((0, 1), keepdims=True)
    h = load(src, tex, "Displacement", "L")
    h = norm01(h - blur(h, 120))
    n = load(src, tex, "nor_gl", "RGB") * 2 - 1
    n[..., :2] *= keep_n
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    if extra is not None:
        h = norm01(h * (1 - extra_mix) + extra * extra_mix)
        n = mix_normals(n, normals(extra, extra_n))
    r = load(src, tex, "Rough", "L")
    col = np.clip(ratio * 0.5, 0, 1)
    rgba = np.dstack([col, h])
    Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA").save(
        os.path.join(out, name + "_detail.webp"), quality=90, alpha_quality=95, exact=True)
    nr = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, r])
    Image.fromarray((np.clip(nr, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(
        os.path.join(out, name + "_normal.webp"), quality=93)
    print(name, h.mean(), ratio.std())


if __name__ == "__main__":
    src, out = sys.argv[1:3]
    os.makedirs(out, exist_ok=True)
    layer(src, out, "sand", "dense_sand", 60, 1.0, ripples(18, 0.75), 0.85, 12.0, 0.6)
    layer(src, out, "gravel", "gravelly_sand", 60, 1.0, norm01(fbm(18)), 0.4, 12.0)
    layer(src, out, "asphalt", "worn_asphalt", 60, 0.9, keep_n=1.0, grey=0.7)
    drift = norm01(fbm(55) + 0.45 * fbm(18) + 0.16 * fbm(6) + 0.03 * fbm(2))
    layer(src, out, "snow", "snow_02", 6, 0.5, drift, 0.97, 34.0, 0.25, grey=1.0)
    layer(src, out, "mud", "brown_mud_rocks_01", 60, 0.6, grey=0.3)
    layer(src, out, "rock", "rock_face", 90, 1.0, grey=0.4, keep_n=1.4)
