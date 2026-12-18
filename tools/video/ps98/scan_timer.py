"""Find floats that count up at one per second (the race clock) in the
game's own static data (exe image)."""
import time
import numpy as np
import win

p = win.Proc(win.find_pid())


def snap():
    out = {}
    for base, size in p.regions():
        if base > 0x01000000 or size > 16 * 1024 * 1024:
            continue
        d = p.read(base, size)
        if d:
            out[base] = np.frombuffer(d[: len(d) // 4 * 4], dtype="<i4").copy()
    return out


a = snap(); t0 = time.perf_counter()
time.sleep(1.0)
b = snap(); t1 = time.perf_counter()
time.sleep(1.0)
c = snap(); t2 = time.perf_counter()
for base in a:
    if base not in b or base not in c or len(a[base]) != len(b[base]) or len(b[base]) != len(c[base]):
        continue
    d1 = (b[base] - a[base]).astype(np.float64) / (t1 - t0)
    d2 = (c[base] - b[base]).astype(np.float64) / (t2 - t1)
    for rate in (1000, 100, 60, 30):
        ok = (np.abs(d1 - rate) < rate * 0.08) & (np.abs(d2 - rate) < rate * 0.08)
        for i in np.nonzero(ok)[0]:
            print(rate, "%08x %d %d %d" % (base + i * 4, a[base][i], b[base][i], c[base][i]))
