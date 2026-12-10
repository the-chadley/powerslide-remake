"""Makes the wall materials the remake ships (assets/walls): the fine grain of
concrete, wood, metal, brick and plaster, which the original's small textures
couldn't hold. All worked out here from noise; no source images. Needs numpy
and Pillow.

  python tools/make_walls.py assets/walls

Per material, one 512 x 512 tile: RG = normal (OpenGL style), B = colour
against its average (0.5 = the same), A = how rough (1) or polished (0).
"""
import sys, os
import numpy as np
from PIL import Image

N = 512
rng = np.random.default_rng(11)
F = np.fft.fftfreq(N)


def noise(sx, sy=None):
    """Noise blurred by sx, sy pixels, that tiles; spread 1 about 0."""
    sy = sx if sy is None else sy
    g = np.exp(-2 * np.pi ** 2 * ((sy * F[:, None]) ** 2 + (sx * F[None, :]) ** 2))
    n = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * g))
    return n / n.std()


def step(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def save(out, name, h, slope, colour, rough):
    """h: height; slope: how steep; colour: about 0, +-0.3 or so."""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * slope
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * slope
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    c = 0.5 * (1 + colour - colour.mean())
    px = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, c, np.broadcast_to(rough, h.shape)])
    Image.fromarray((np.clip(px, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(
        os.path.join(out, name + ".webp"), quality=92, alpha_quality=92, exact=True)
    print(name, np.abs(n[..., :2]).mean(), colour.std())


out = sys.argv[1]
os.makedirs(out, exist_ok=True)

# Concrete: blotches, air holes, hairline cracks, streaks from the rain.
grain, fine = noise(1.2), noise(0.5)
holes = step(noise(1.8), 2.3, 3.0)
a = noise(26) + 0.35 * noise(7) + 0.12 * noise(2)
cracks = (1 - step(np.abs(a), 0.0, 0.028)) * step(noise(50), 0.2, 0.9)
h = 0.25 * grain + 0.12 * fine + 0.8 * noise(9) - 3.0 * holes - 2.0 * cracks
col = 0.05 * noise(30) + 0.045 * noise(8) + 0.04 * grain + 0.05 * noise(4, 60) - 0.3 * holes - 0.35 * cracks
save(out, "concrete", h, 0.45, col, 0.9 + 0.04 * noise(10))

# Wood: grain along y, with cracks and bleached and dark streaks.
g1, g2 = noise(0.9, 40), noise(2.5, 90)
warp = noise(30, 60) * 5
ix = (np.arange(N)[None, :] + warp.astype(int)) % N
iy = np.arange(N)[:, None]
g1, g2 = g1[iy, ix], g2[iy, ix]
split = step(noise(0.8, 30)[iy, ix], 2.0, 2.8)
h = 0.5 * g1 + 0.6 * g2 + 0.1 * noise(0.6) - 2.0 * split
col = 0.09 * g1 + 0.09 * g2 + 0.03 * noise(0.7) - 0.35 * split + 0.05 * noise(20)
save(out, "wood", h, 0.45, col, 0.85 - 0.05 * g2)

# Metal: brushed, dented, chipped and rust-pitted in patches.
patch = step(noise(22) + 0.5 * noise(6) + 0.2 * noise(2), 0.9, 1.6)
pits = patch * (0.6 * noise(1.3) + 0.4 * noise(3))
scratch = step(noise(0.6, 25), 2.6, 3.2) + step(noise(30, 0.6), 2.8, 3.4)
h = 0.9 * noise(40) * 6 + 1.0 * pits - 0.6 * scratch + 0.06 * noise(0.8)
col = 0.035 * noise(0.7, 20) + 0.05 * noise(5, 70) - 0.16 * patch + 0.1 * pits + 0.18 * scratch + 0.03 * noise(14)
save(out, "metal", h, 0.3, col, np.clip(0.3 + 0.6 * patch + 0.06 * noise(12), 0, 1))

# Brick and stone: coarse, sandy, chipped.
chips = step(noise(3.5) + 0.3 * noise(1), 1.7, 2.4)
h = 0.5 * noise(1.0) + 0.5 * noise(2.5) + 0.9 * noise(6) - 1.6 * chips
col = 0.07 * noise(1.0) + 0.06 * noise(3) + 0.07 * noise(16) - 0.12 * chips
save(out, "stone", h, 0.45, col, np.full((N, N), 0.95))

# Plaster and paint: smooth, flaking in places.
flake = step(noise(14) + 0.5 * noise(4) + 0.2 * noise(1.5), 1.25, 1.4)
h = 0.12 * noise(1.0) + 0.6 * noise(12) - 1.4 * flake + 0.4 * flake * noise(1.2)
col = 0.025 * noise(1.0) + 0.04 * noise(25) + 0.05 * noise(4, 60) - 0.16 * flake * (1 + 0.3 * noise(2))
save(out, "plaster", h, 0.4, col, 0.6 + 0.35 * flake)
