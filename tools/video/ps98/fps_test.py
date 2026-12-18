"""Starts a fresh desert race and prints the frames a second the game draws
on the grid, so wrapper settings can be compared on the same scene.

nGlide (1.03 and 2.10) only managed 10-20 fps here on an AMD card; dgVoodoo 2
with Resolution = h:1920, v:1440 and ScalingMode = stretched_ar holds 60."""
import struct
import subprocess
import time
import run98
import win

FRAMES = 0x0073C300   # goes up once per drawn frame

subprocess.run(["taskkill", "/im", "powerslide.exe", "/f"], capture_output=True)
time.sleep(2)
run98.start_game()
run98.pick_race("desert", "feral max")
run98.wait_for_race()
time.sleep(8)   # the first seconds are still loading
p = win.Proc(win.find_pid())
r = lambda a: struct.unpack("<i", p.read(a, 4))[0]
f0, t0 = r(FRAMES), time.perf_counter()
time.sleep(3)
print("grid frames/s %.1f" % ((r(FRAMES) - f0) / (time.perf_counter() - t0)))
