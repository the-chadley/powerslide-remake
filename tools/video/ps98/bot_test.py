"""Races the bot for a while on a fresh race and compares how far it got
with the AI cars: python bot_test.py <track> <car> <seconds> [bot options as k=v]"""
import math
import struct
import sys
import time

import car
import run98
import win
from bot import Bot

track, car_name, secs = sys.argv[1], sys.argv[2], float(sys.argv[3])
opts = {k: (v if k == "difficulty" else float(v)) for k, v in (a.split("=") for a in sys.argv[4:])}
import subprocess
subprocess.run(["taskkill", "/im", "powerslide.exe", "/f"], capture_output=True)
time.sleep(2)
run98.start_game()
run98.pick_race(track, car_name, opts.pop("difficulty", "expert"))
run98.wait_for_race()
time.sleep(1)
p = win.Proc(win.find_pid())
while struct.unpack("<i", p.read(run98.RACE_CLOCK, 4))[0] == 0:
    time.sleep(0.005)
n = run98.grid_size(p)
cars = [car.Car(p, k) for k in range(n)]
dist = [0.0] * n
last = [c.read()["pos"] for c in cars]
b = Bot(track, n - 1, **opts)
log = []
import threading
th = threading.Thread(target=b.run, args=(secs, log))
th.start()
while th.is_alive():
    time.sleep(0.1)
    for k, c in enumerate(cars):
        q = c.read()["pos"]
        d = math.dist(q, last[k])
        if d < 50:
            dist[k] += d
        last[k] = q
ai = sorted(dist[:-1])
print("bot %.0f  AI median %.0f  AI range %.0f-%.0f" % (dist[-1], ai[len(ai) // 2], ai[0], ai[-1]))
print("slow moments:", sum(1 for r in log if r[3] < 15 and r[0] > 4))
