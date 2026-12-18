"""Counts how often the 1998 game updates a moving car and its race clock.

Run during a race: python fps_probe.py [seconds]. Each car moves once per
game frame, so distinct positions a second is roughly the frames it draws.
"""
import struct
import sys
import time
import win
from car import Car

RACE_CLOCK = 0x00728B00

secs = float(sys.argv[1]) if len(sys.argv) > 1 else 3.0
p = win.Proc(win.find_pid())
cars = [Car(p, k) for k in range(4)]
last = [None] * 4
changes = [0] * 4
clock0 = struct.unpack("<i", p.read(RACE_CLOCK, 4))[0]
t0 = time.perf_counter()
while time.perf_counter() - t0 < secs:
    for k, c in enumerate(cars):
        pos = c.read()["pos"]
        if pos != last[k]:
            changes[k] += 1
            last[k] = pos
clock1 = struct.unpack("<i", p.read(RACE_CLOCK, 4))[0]
el = time.perf_counter() - t0
print("screen", win.screen_size())
print("clock ticks/s %.1f" % ((clock1 - clock0) / el))
print("position updates/s per car", [round(n / el, 1) for n in changes])
