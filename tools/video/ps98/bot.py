"""Drives the player's car in the running 1998 game along the track's AI
racing line, by pressing the arrow keys.

python bot.py <track folder> <seconds> [slot]
"""
import json
import math
import os
import sys
import time

import car
import win

HERE = os.path.dirname(os.path.abspath(__file__))


def densify(pts, per=16):
    """Closed Catmull-Rom through the racing line's points."""
    n = len(pts)
    out = []
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for s in range(per):
            t = s / per
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * (2 * p1[k] + (-p0[k] + p2[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2
                                    + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t3) for k in range(3)))
    return out


def wrap(a):
    while a > math.pi:
        a -= 2 * math.pi
    while a < -math.pi:
        a += 2 * math.pi
    return a


class Keys:
    """Holds keys down and only sends changes."""

    def __init__(self):
        self.down = set()

    def set(self, name, on):
        if on and name not in self.down:
            win.key(name, True)
            self.down.add(name)
        elif not on and name in self.down:
            win.key(name, False)
            self.down.discard(name)

    def release(self):
        for k in list(self.down):
            self.set(k, False)


class Bot:
    def __init__(self, track, slot, look=60.0, look_per_speed=0.9, damp=0.35, full=0.25, brake_err=0.6):
        data = json.load(open(os.path.join(HERE, "lines", track + ".json")))
        self.line = densify(data["line"])
        self.slot = slot if slot >= 0 else len(data["grid"]) - 1
        self.look = look
        self.look_per_speed = look_per_speed
        self.damp = damp
        self.full = full            # heading error that holds the key down all the time
        self.brake_err = brake_err  # heading error beyond which it brakes
        self.idx = None
        self.keys = Keys()
        self.proc = win.Proc(win.find_pid())
        self.car = car.Car(self.proc, self.slot)

    def nearest(self, x, z):
        n = len(self.line)
        rng = range(n) if self.idx is None else [(self.idx + d) % n for d in range(-10, 60)]
        best = min(rng, key=lambda i: (self.line[i][0] - x) ** 2 + (self.line[i][2] - z) ** 2)
        self.idx = best
        return best

    def target(self, x, z, dist):
        n = len(self.line)
        i = self.nearest(x, z)
        while True:
            j = (i + 1) % n
            if math.hypot(self.line[j][0] - x, self.line[j][2] - z) >= dist or j == self.idx:
                return self.line[j], j
            i = j

    def run(self, seconds, log=None):
        t0 = time.perf_counter()
        last = None
        last_h = None
        yaw = 0.0
        speed = 0.0
        slow_since = None
        reverse_until = 0.0
        pwm_t0 = time.perf_counter()
        try:
            while time.perf_counter() - t0 < seconds:
                now = time.perf_counter()
                s = self.car.read()
                x, _, z = s["pos"]
                dt = 0
                if last:
                    dt = now - last[0]
                    if dt > 0:
                        v = math.hypot(x - last[1], z - last[2]) / dt
                        speed = speed * 0.8 + v * 0.2
                last = (now, x, z)
                (tx, _, tz), ti = self.target(x, z, self.look + self.look_per_speed * speed)
                h = car.heading(s["fwd"])
                if last_h is not None and dt > 0:
                    yaw = yaw * 0.7 + wrap(h - last_h[1]) / (now - last_h[0]) * 0.3
                last_h = (now, h)
                err = wrap(math.atan2(tx - x, tz - z) - h)
                # Where the heading will be shortly, given how fast the car is turning.
                pred = err - yaw * self.damp

                # Stuck against something: back off, steering the other way.
                if speed < 8 and now - t0 > 4:
                    slow_since = slow_since or now
                    if now - slow_since > 1.5 and now > reverse_until:
                        reverse_until = now + 1.3
                        slow_since = None
                else:
                    slow_since = None
                if now < reverse_until:
                    self.keys.set("up", False)
                    self.keys.set("down", True)
                    self.keys.set("left", err > 0)
                    self.keys.set("right", err < 0)
                    time.sleep(0.01)
                    continue

                duty = min(1.0, abs(pred) / self.full)
                phase = ((now - pwm_t0) % 0.05) / 0.05
                steer = phase < duty and abs(pred) > 0.04
                self.keys.set("left", steer and pred < 0)
                self.keys.set("right", steer and pred > 0)
                brake = abs(err) > self.brake_err and speed > 60
                self.keys.set("up", not brake)
                self.keys.set("down", brake)
                if log is not None:
                    log.append((round(now - t0, 3), round(x, 1), round(z, 1), round(speed, 1), round(err, 3), ti))
                time.sleep(0.005)
        finally:
            self.keys.release()


if __name__ == "__main__":
    track = sys.argv[1]
    secs = float(sys.argv[2]) if len(sys.argv) > 2 else 30
    slot = int(sys.argv[3]) if len(sys.argv) > 3 else -1
    win.focus_game()
    time.sleep(0.3)
    b = Bot(track, slot)
    log = []
    b.run(secs, log)
    for row in log[::25]:
        print(*row)
