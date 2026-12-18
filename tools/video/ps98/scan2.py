"""Find the live player position: float triples (x, y, z) near a point.
python scan2.py new x z radius      -> candidates.json
python scan2.py keep moved|still    -> keep those that moved / stayed (and still look like positions)"""
import json
import struct
import sys
import numpy as np
import win

p = win.Proc(win.find_pid())
F = "candidates.json"


def read3(a):
    b = p.read(a, 12)
    return struct.unpack("<3f", b) if b and len(b) == 12 else None


if sys.argv[1] == "new":
    cx, cz, r = map(float, sys.argv[2:5])
    out = {}
    for base, size in p.regions():
        if size > 64 * 1024 * 1024:
            continue
        data = p.read(base, size)
        if not data:
            continue
        n = len(data) // 4
        f = np.frombuffer(data[:n * 4], dtype="<f4")
        with np.errstate(invalid="ignore"):
            ok = (np.abs(f[:-2] - cx) < r) & (np.abs(f[2:] - cz) < r) & (f[1:-1] > -50) & (f[1:-1] < 100)
        for h in np.nonzero(ok)[0]:
            out[str(base + h * 4)] = [float(f[h]), float(f[h + 1]), float(f[h + 2])]
    json.dump(out, open(F, "w"))
    print(len(out), "candidates")
else:
    want_moved = sys.argv[2] == "moved"
    old = json.load(open(F))
    out = {}
    for a, v in old.items():
        now = read3(int(a))
        if not now or any(x != x for x in now):
            continue
        d = ((now[0] - v[0]) ** 2 + (now[2] - v[2]) ** 2) ** 0.5
        if (d > 0.5) == want_moved and (d < 300):
            out[a] = list(now)
    json.dump(out, open(F, "w"))
    print(len(out), "candidates")
    for a, v in list(out.items())[:20]:
        print("%08x" % int(a), " ".join("%.2f" % x for x in v))
