"""Tries handing the player's car to the game's AI: starts a fresh race,
writes the given record fields (offset=value, offsets from the car's start
transform) before the green light, and reports how far the car gets."""
import math
import struct
import sys
import time

import car
import poke
import run98
import win

win.focus_game()
run98.leave_race()
run98.pick_race("desert", "feral max")
run98.wait_for_race()
time.sleep(1.0)
p = win.Proc(win.find_pid())
slot = run98.grid_size(p) - 1
start = car.START0 - slot * car.STRIDE
for arg in sys.argv[1:]:
    off, val = arg.split("=")
    poke.poke(start + int(off, 0), struct.pack("<i", int(val, 0))[:1])
while struct.unpack("<i", p.read(run98.RACE_CLOCK, 4))[0] == 0:
    time.sleep(0.01)
me, rival = car.Car(p, slot), car.Car(p, slot - 1)
a, b = me.read()["pos"], rival.read()["pos"]
time.sleep(12)
print("player moved %.0f, car ahead moved %.0f" % (math.dist(a, me.read()["pos"]), math.dist(b, rival.read()["pos"])))
