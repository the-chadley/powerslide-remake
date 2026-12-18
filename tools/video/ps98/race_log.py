"""Logs every car's transform in the 1998 game once per game tick (60 a
second, keyed by the race clock), so the remake can replay the same race
(track_viewer --replay=<file>). Runs on its own thread while the bot drives."""
import json
import struct
import threading
import time

import car

RACE_CLOCK = 0x00728B00
CAMERA = 0x00516DF0


class RaceLog(threading.Thread):
    def __init__(self, proc, cars):
        super().__init__(daemon=True)
        self.p = proc
        self.n = cars
        self.frames = {}      # race clock tick -> [12 floats per car]
        self.camera = {}      # tick -> 16 floats from the camera block
        self.grid = None
        self._stop = threading.Event()

    def _cars(self):
        lo = car.START0 - (self.n - 1) * car.STRIDE + car.LIVE - 36
        blob = self.p.read(lo, (self.n - 1) * car.STRIDE + 48)
        out = []
        for k in range(self.n):
            o = (car.START0 - k * car.STRIDE + car.LIVE - 36) - lo
            out.extend(struct.unpack_from("<12f", blob, o))
        return out

    def run(self):
        last = -1
        while not self._stop.is_set():
            tick = struct.unpack("<i", self.p.read(RACE_CLOCK, 4))[0]
            if tick != last:
                last = tick
                if tick == 0:
                    self.grid = self._cars()
                elif tick not in self.frames:
                    self.frames[tick] = self._cars()
                    self.camera[tick] = list(struct.unpack("<16f", self.p.read(CAMERA, 64)))
            time.sleep(0.001)

    def stop(self):
        self._stop.set()
        self.join(2)

    def save(self, path, **info):
        ticks = sorted(self.frames)
        data = dict(info, cars=self.n, grid=self.grid, first_tick=ticks[0] if ticks else 0,
                    frames=[self.frames[t] for t in ticks], ticks=ticks,
                    camera=[self.camera[t] for t in ticks])
        with open(path, "w") as f:
            json.dump(data, f)
