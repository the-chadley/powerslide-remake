"""Looks for the 1998 game's "which car the camera follows" setting: tries
each int that holds the player's slot, sets it to the car ahead's slot for a
moment, and keeps the ones that move the camera onto that car."""
import math
import struct
import sys
import time

import numpy as np

import car
import poke
import run98
import win

p = win.Proc(win.find_pid())
slot = run98.grid_size(p) - 1
other = slot - 1
lo, hi = int(sys.argv[1], 0) if len(sys.argv) > 1 else 0x4E0000, int(sys.argv[2], 0) if len(sys.argv) > 2 else 0x800000


def cam_to(k):
    c = struct.unpack("<3f", p.read(run98.CAMERA, 12))
    return math.dist(c, car.Car(p, k).read()["pos"])


cands = []
for b, sz in p.regions():
    if b + sz <= lo or b >= hi or sz > 0x800000:
        continue
    try:
        a = np.frombuffer(p.read(b, sz), np.int32)
    except Exception:
        continue
    for i in np.nonzero(a == slot)[0]:
        addr = b + 4 * int(i)
        if lo <= addr < hi:
            cands.append(addr)
print(len(cands), "candidates")
win.focus_game()
base = (cam_to(slot), cam_to(other))
for addr in cands:
    if struct.unpack("<i", p.read(addr, 4))[0] != slot:
        continue
    poke.poke(addr, struct.pack("<i", other))
    time.sleep(0.3)
    d_other = cam_to(other)
    poke.poke(addr, struct.pack("<i", slot))
    if d_other < base[1] * 0.8:
        print("hit", hex(addr), "camera to other car %.1f (was %.1f)" % (d_other, base[1]))
        time.sleep(0.3)
print("done; camera to player %.1f, to other %.1f" % base)
