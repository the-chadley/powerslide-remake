"""Find rotation matrices (9 floats, orthonormal, upright-ish) followed by a position."""
import sys
import numpy as np
import win

p = win.Proc(win.find_pid())
for base, size in p.regions():
    if size > 64 * 1024 * 1024:
        continue
    data = p.read(base, size)
    if not data:
        continue
    n = len(data) // 4
    f = np.frombuffer(data[:n * 4], dtype="<f4").astype(np.float64)
    if n < 12:
        continue
    with np.errstate(invalid="ignore", over="ignore"):
        a = [f[i:n - 12 + i] for i in range(12)]
        r0 = a[0] ** 2 + a[1] ** 2 + a[2] ** 2
        r1 = a[3] ** 2 + a[4] ** 2 + a[5] ** 2
        r2 = a[6] ** 2 + a[7] ** 2 + a[8] ** 2
        d01 = a[0] * a[3] + a[1] * a[4] + a[2] * a[5]
        ok = (np.abs(r0 - 1) < 0.01) & (np.abs(r1 - 1) < 0.01) & (np.abs(r2 - 1) < 0.01) & (np.abs(d01) < 0.01) \
            & (a[4] > 0.7) & (np.abs(a[9]) > 5) & (np.abs(a[9]) < 3000) & (np.abs(a[11]) < 3000) & (np.abs(a[10]) < 500)
    for h in np.nonzero(ok)[0]:
        print("%08x pos %.1f %.1f %.1f  up %.2f" % (base + h * 4 + 36, f[h + 9], f[h + 10], f[h + 11], f[h + 4]))
