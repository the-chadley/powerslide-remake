"""Saves every car record of the race in progress to records-<tag>.bin,
for working out which fields say which car each slot is driving."""
import sys
import car
import run98
import win

p = win.Proc(win.find_pid())
n = run98.grid_size(p)
with open("records-%s.bin" % sys.argv[1], "wb") as f:
    for k in range(n):
        # the record runs back from its start transform; take a stride either side
        f.write(p.read(car.START0 - k * car.STRIDE - car.STRIDE, 2 * car.STRIDE))
print(n, "records")
