"""Looks for counters in the 1998 game's data that go up steadily, to find
how many frames a second it really draws. Run during a race."""
import time
import numpy as np
import win

p = win.Proc(win.find_pid())
regs = [(b, s) for b, s in p.regions() if 0x00400000 <= b < 0x01000000 and s < 0x800000]


def snap():
    out = {}
    for b, s in regs:
        try:
            out[b] = np.frombuffer(p.read(b, s), np.int32).copy()
        except Exception:
            pass
    return out


win.focus_game()
time.sleep(0.5)
snaps, times = [], []
for _ in range(4):
    times.append(time.perf_counter())
    snaps.append(snap())
    time.sleep(1.0)
hits = []
for b in snaps[0]:
    if not all(b in s and len(s[b]) == len(snaps[0][b]) for s in snaps):
        continue
    a = np.stack([s[b] for s in snaps]).astype(np.int64)
    d = np.diff(a, axis=0)
    rates = d / np.diff(times)[:, None]
    ok = (d > 0).all(axis=0) & (rates.min(axis=0) > 5) & (rates.max(axis=0) < 400)
    ok &= (rates.max(axis=0) - rates.min(axis=0)) < 0.25 * rates.mean(axis=0)
    for i in np.nonzero(ok)[0]:
        hits.append((b + 4 * int(i), rates[:, i].mean(), int(a[0, i])))
for addr, r, v in sorted(hits, key=lambda h: h[1]):
    print("0x%08X  %.1f/s  value %d" % (addr, r, v))
