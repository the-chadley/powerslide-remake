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
from race_log import RaceLog
from record import Recorder

GAME_DIR = r"C:\Steam\steamapps\common\Powerslide"
# Single Race menus, 640x480 shell coordinates.
TRACK_ROWS = {"desert": 68, "speedway": 107, "dam": 147, "mf": 187, "mineshaft": 227,
              "alpine": 267, "citytrack": 307, "nutopia": 347}
CAR_ROWS = {"feral max": 75, "mustang": 117, "pickup": 157, "exotic": 217, "orc": 257,
            "skeeto": 297, "supercar": 357}
# Space cycles the views: chase, bumper, close, low.
VIEW_PRESSES = {"chase": 0, "bumper": 1, "close": 2, "low": 3}
CAMERA = 0x00516DF0   # the race camera's position (3 floats)


def current_view(proc, slot):
    """Which view the camera is in, from where it sits behind the player's car."""
    c = struct.unpack("<3f", proc.read(CAMERA, 12))
    s = car.Car(proc, slot).read()
    d = [c[j] - s["pos"][j] for j in range(3)]
    along = sum(d[j] * s["fwd"][j] for j in range(3))
    up = sum(d[j] * s["up"][j] for j in range(3))
    if along > -12:
        return "bumper"
    if along > -23:
        return "close"
    return "low" if up < 9.5 else "chase"


def set_view(proc, slot, want):
    for _ in range(5):
        if current_view(proc, slot) == want:
            return True
        win.tap("space")
        time.sleep(0.8)
    return current_view(proc, slot) == want


def start_game():
    if win.find_pid():
        return
    subprocess.Popen([os.path.join(GAME_DIR, "powerslide.exe")], cwd=GAME_DIR)
    time.sleep(10)
    for k in ("esc", "esc"):
        win.tap(k)
        time.sleep(3)
    # The profile "megasaxon" (in the game's own player.str) has everything unlocked.
    win.tap("backspace", 0.04)
    for _ in range(20):
        win.tap("backspace", 0.02)
    win.type_text("megasaxon")
    win.tap("enter")
    time.sleep(3)


# Right edge of each shell screen's white title, to check where we are.
TITLE_SELECT_CAR, TITLE_CHARACTER, TITLE_TRANSMISSION = 444, 521, 561


def title_right():
    import numpy as np
    w, h, px = win.grab_rgb()
    if (w, h) != (640, 480):
        return None
    a = np.frombuffer(px, np.uint8)[: w * h * 3].reshape(h, w, 3)[6:34, 320:640]
    cols = np.nonzero((a.min(axis=2) > 200).any(axis=0))[0]
    return 320 + int(cols.max()) if len(cols) else None


def click_until(x, y, title, tries=4):
    """Click (x, y) until the screen with that title shows; a missed click
    used to leave the last race's car selected."""
    for _ in range(tries):
        win.game_click(x, y)
        time.sleep(1.5)
        if abs((title_right() or 0) - title) <= 3:
            return
    raise SystemExit("menu click at %d,%d did not reach the expected screen" % (x, y))


DIFFICULTY_ROWS = {"novice": 186, "advanced": 211, "expert": 236, "insane": 261}


def pick_race(track, car_name, difficulty="advanced"):
    win.focus_game()
    time.sleep(0.5)
    for x, y in [(55, 430), (400, 117), (365, 186), (345, DIFFICULTY_ROWS[difficulty]),
                 (167, 430), (400, TRACK_ROWS[track])]:
        win.game_click(x, y)
        time.sleep(1.5)
    click_until(270, 430, TITLE_SELECT_CAR)
    click_until(355, CAR_ROWS[car_name], TITLE_CHARACTER)   # x on the name: "Orc" is short
    # Its first driver: picking the driver sets the car. Most cars then ask
    # for a transmission; the Supercar stays on its driver list.
    win.game_click(355, 77)
    time.sleep(1.5)
    if car_name != "supercar" and abs((title_right() or 0) - TITLE_TRANSMISSION) > 3:
        click_until(355, 77, TITLE_TRANSMISSION)
    for _ in range(2):
        win.game_click(480, 430)
        time.sleep(1.5)


def wait_for_race(timeout=40):
    t = time.time()
    while time.time() - t < timeout:
        if win.screen_size() != (640, 480):
            return True
        time.sleep(0.2)
    return False


# The race clock: 60 ticks a second from the green light, 0 before it.
RACE_CLOCK = 0x00728B00


def wait_for_go(proc, timeout=40):
    """The moment the race clock starts."""
    t = time.time()
    seen_zero = False
    while time.time() - t < timeout:
        ticks = struct.unpack("<i", proc.read(RACE_CLOCK, 4))[0]
        if ticks == 0:
            seen_zero = True
        elif seen_zero and 0 < ticks < 600:
            return time.perf_counter() - ticks / 60.0
        time.sleep(0.002)
    return None

def game_area(screen):
    """The 4:3 picture on a wider screen: (width, height, left)."""
    sw, sh = screen
    w = sh * 4 // 3 // 2 * 2
    return w, sh, (sw - w) // 2


def lights_green_at(raw, guess, screen):
    """When the start lights turn green in the recording (seconds), or None.
    Looks at the lamps (bright green against the dull countdown) near guess."""
    import numpy as np
    w, h = 450, 110
    gw, gh, left = game_area(screen)
    s = gh / 1080
    crop = "crop=%d:%d:%d:%d,scale=%d:%d" % (w * s, h * s, left + 460 * s, 90 * s, w, h)
    t0 = max(0.0, guess - 4)
    data = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{t0:.3f}", "-t", "8", "-i", raw,
                           "-vf", crop, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                          capture_output=True).stdout
    f = np.frombuffer(data, np.uint8)
    f = f[: f.size // (w * h * 3) * w * h * 3].reshape(-1, h, w, 3).astype(np.int16)
    g = (f[..., 1] - f[..., 0]).clip(0).mean(axis=(1, 2))
    for i in range(1, len(g)):
        if g[i] - g[i - 1] > 30:
            return t0 + i / 60.0
    return None


def grid_size(proc):
    """Cars in the race: records with a live position. The player starts last."""
    n = 0
    for k in range(12):
        p = car.Car(proc, k).read()["pos"]
        if p[0] == 0 and p[2] == 0:
            break
        n = k + 1
    return n


def settled_grid(proc, timeout=15):
    """The grid size once it has stopped changing (more than one car)."""
    t = time.time()
    last, since = 0, time.time()
    while time.time() - t < timeout:
        n = grid_size(proc)
        if n != last:
            last, since = n, time.time()
        elif n > 1 and time.time() - since > 1.0:
            return n
        time.sleep(0.1)
    return max(last, 1)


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
    ap.add_argument("--difficulty", default="advanced", choices=DIFFICULTY_ROWS,
                    help="the AI cars' level; on insane they outpace the bot")
    ap.add_argument("--seconds", type=float, default=25)
    ap.add_argument("--lead", type=float, default=3)
    ap.add_argument("--slot", type=int, default=-1, help="player's car record; default the last on the grid")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    start_game()
    if win.screen_size() != (640, 480):   # still in a race
        win.focus_game()
        leave_race()
    pick_race(a.track, a.car, a.difficulty)
    if not wait_for_race():
        raise SystemExit("race did not start")
    tmp = tempfile.mkdtemp()
    raw, wav = os.path.join(tmp, "raw.mkv"), os.path.join(tmp, "raw.wav")
    time.sleep(1.0)
    rec = Recorder(raw, wav)
    rec.start()
    proc = win.Proc(win.find_pid())
    # The game keeps the last view, so read it from the camera and step to the one asked for.
    # The cars are placed a moment after the race screen shows: wait for the grid.
    n = settled_grid(proc)
    slot = a.slot if a.slot >= 0 else n - 1
    if not set_view(proc, slot, a.view):
        print("warning: could not confirm the", a.view, "view")
    log = RaceLog(proc, n)
    log.start()
    go = wait_for_go(proc)
    if go is None:
        rec.stop()
        raise SystemExit("no green light")
    Bot(a.track, slot).run(a.seconds + 1)
    offset = rec.stop()
    log.stop()
    # Every car's path, for the remake to replay (record_remake.ps1 -Replay).
    log.save(os.path.splitext(a.out)[0] + ".replay.json", track=a.track, car=a.car, view=a.view, player=slot)
    screen = win.screen_size()
    leave_race()

    go_s = go - rec.video_t0
    seen = lights_green_at(raw, go_s, screen)
    if seen is not None:
        go_s = seen
    start = max(0.0, go_s - a.lead)
    length = a.seconds + a.lead
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                    "-ss", f"{start:.3f}", "-t", f"{length:.3f}", "-i", raw,
                    "-ss", f"{start + offset:.3f}", "-t", f"{length:.3f}", "-i", wav,
                    "-map", "0:v", "-map", "1:a",
                    "-vf", "crop=%d:%d:%d:0,scale=1440:1080:flags=lanczos" % game_area(screen),
                    "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-r", "60",
                    "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", a.out], check=True)
    print("Wrote", a.out, "lights green at %.2fs of the raw recording (clock said %.2f)" % (go_s, go - rec.video_t0))


if __name__ == "__main__":
    main()
