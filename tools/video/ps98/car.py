"""Reads car state from the running 1998 game (powerslide.exe 1.04)."""
import math
import struct
import win

# Each car's record is 0xB1C bytes; car k's start transform is at
# START0 - k * STRIDE and its live transform (3 axes then position, in the
# game's left-handed space) 0xA4C bytes before that.
START0 = 0x0074ED50
STRIDE = 0xB1C
LIVE = -0xA4C


class Car:
    def __init__(self, proc, slot):
        self.p = proc
        self.addr = START0 - slot * STRIDE + LIVE - 36

    def read(self):
        f = struct.unpack("<12f", self.p.read(self.addr, 48))
        return {"x_axis": f[0:3], "up": f[3:6], "fwd": f[6:9], "pos": f[9:12]}


def heading(fwd):
    return math.atan2(fwd[0], fwd[2])
