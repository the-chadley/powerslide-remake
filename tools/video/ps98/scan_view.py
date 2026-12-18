"""Finds where the 1998 game keeps the camera view: presses Space a few times
during a race and lists small bytes that change on every press but hold
still otherwise. Run with the game in a race."""
import time
import numpy as np
import win

p = win.Proc(win.find_pid())
regs = [(b, s) for b, s in p.regions() if b < 0x70000000 and s < 0x4000000]


def snap():
    out = {}
    for b, s in regs:
        try:
            out[b] = np.frombuffer(p.read(b, s), np.uint8).copy()
        except Exception:
            pass
    return out


win.focus_game()
time.sleep(1)
s0 = snap()
time.sleep(0.6)
s1 = snap()
snaps = [s1]
for _ in range(9):
    win.tap("space")
    time.sleep(0.6)
    snaps.append(snap())
for b in s1:
    if not all(b in s and len(s[b]) == len(s1[b]) for s in snaps + [s0]):
        continue
    a = np.stack([s[b] for s in snaps]).astype(int)
    steady = s0[b] == s1[b]
    changes = (np.diff(a, axis=0) != 0).all(axis=0)
    cyc = ((a[4:] == a[:-4]).all(axis=0)) & (a[1] != a[0]) & (a[2] != a[0]) & (a[3] != a[0])
    for i in np.nonzero(steady & changes & cyc)[0]:
        print("0x%08X" % (b + int(i)), a[:, i].tolist())
