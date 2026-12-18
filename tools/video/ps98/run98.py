"""Records a race in the 1998 game with the bot driving.

python run98.py --track desert --car "feral max" --view chase --seconds 25 --out desert-1998.mp4

Starts the game if it isn't running, picks a Single Race with the track and
car, records from the menu click through the race, finds the green light
from the AI cars starting to move, and trims the clip to start --lead
seconds before it, as tools/video/record_remake.ps1 does.
"""
import argparse
import os
import struct
import subprocess
import tempfile
import time

import car
import win
from bot import Bot
from record import Recorder

GAME_DIR = r"C:\Steam\steamapps\common\Powerslide"
# Single Race menus, 640x480 shell coordinates.
TRACK_ROWS = {"desert": 68, "speedway": 107, "dam": 147, "mf": 187, "mineshaft": 227}
CAR_ROWS = {"feral max": 75, "mustang": 117, "pickup": 157, "skeeto": 197, "exotic": 217, "orc": 257}
# Space cycles the views; presses from the starting (chase) view.
VIEW_PRESSES = {"chase": 0, "close": 1, "bumper": 2, "low": 3}


def start_game():
    if win.find_pid():
        return
    subprocess.Popen([os.path.join(GAME_DIR, "powerslide.exe")], cwd=GAME_DIR)
    time.sleep(10)
    for k in ("esc", "esc"):
        win.tap(k)
        time.sleep(3)
    win.tap("enter")      # player profile
    time.sleep(3)


def pick_race(track, car_name):
    win.focus_game()
    time.sleep(0.5)
    steps = [(55, 430), (400, 117), (365, 186), (167, 430), (400, TRACK_ROWS[track]),
             (270, 430), (400, CAR_ROWS[car_name]), (480, 430), (480, 430)]
    for x, y in steps:
        win.game_click(x, y)
        time.sleep(1.5)


def wait_for_race(timeout=40):
    t = time.time()
    while time.time() - t < timeout:
        if win.screen_size() != (640, 480):
            return True
        time.sleep(0.2)
    return False


def wait_for_go(proc, timeout=40):
    """The moment AI car 0 starts to move."""
    c = car.Car(proc, 0)
    t = time.time()
    # While the race loads the record jumps about; wait until the car sits still.
    start, still_since = c.read()["pos"], time.time()
    while time.time() - still_since < 0.7 and time.time() - t < timeout:
        p = c.read()["pos"]
        if abs(p[0] - start[0]) + abs(p[2] - start[2]) > 0.05 or (p[0] == 0 and p[2] == 0):
            start, still_since = p, time.time()
        time.sleep(0.01)
    while time.time() - t < timeout:
        p = c.read()["pos"]
        if abs(p[0] - start[0]) + abs(p[2] - start[2]) > 1.5:   # past settling on its springs
            return time.perf_counter()
        time.sleep(0.005)
    return None


def leave_race():
    win.tap("esc")
    time.sleep(2)
    win.game_click(385, 157)   # Exit Race
    time.sleep(2)
    win.game_click(288, 242)   # Yes
    time.sleep(4)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--track", required=True)
    ap.add_argument("--car", default="feral max")
    ap.add_argument("--view", default="chase", choices=VIEW_PRESSES)
    ap.add_argument("--seconds", type=float, default=25)
    ap.add_argument("--lead", type=float, default=3)
    ap.add_argument("--slot", type=int, default=7)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    start_game()
    pick_race(a.track, a.car)
    if not wait_for_race():
        raise SystemExit("race did not start")
    tmp = tempfile.mkdtemp()
    raw, wav = os.path.join(tmp, "raw.mkv"), os.path.join(tmp, "raw.wav")
    time.sleep(1.0)
    rec = Recorder(raw, wav)
    rec.start()
    proc = win.Proc(win.find_pid())
    for _ in range(VIEW_PRESSES[a.view]):
        win.tap("space")
        time.sleep(0.2)
    go = wait_for_go(proc)
    if go is None:
        rec.stop()
        raise SystemExit("no green light")
    Bot(a.track, a.slot).run(a.seconds + 1)
    offset = rec.stop()
    leave_race()

    start = max(0.0, go - rec.video_t0 - a.lead)
    length = a.seconds + a.lead
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                    "-ss", f"{start:.3f}", "-t", f"{length:.3f}", "-i", raw,
                    "-ss", f"{start + offset:.3f}", "-t", f"{length:.3f}", "-i", wav,
                    "-map", "0:v", "-map", "1:a",
                    "-vf", "crop=1440:1080:240:0",
                    "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-r", "60",
                    "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", a.out], check=True)
    print("Wrote", a.out, "go at %.2fs of the raw recording" % (go - rec.video_t0))


if __name__ == "__main__":
    main()
