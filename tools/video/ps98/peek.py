"""Print the 8 car positions (and the floats before them) from the running game."""
import struct
import sys
import win

BASE = 0x0074ED50   # slot 0 position, desert
STRIDE = -0xB1C
p = win.Proc(win.find_pid())
for i in range(8):
    a = BASE + STRIDE * i
    b = p.read(a - 36, 48)
    f = struct.unpack("<12f", b)
    print(i, "pos %.2f %.2f %.2f" % f[9:12], " axes", " ".join("%.2f" % v for v in f[:9]))
