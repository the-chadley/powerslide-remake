"""Counts the Glide calls the running 1998 game makes each second, by pointing
its glide2x import slots at small counting stubs. Run during a race; the
stubs stay until the game exits."""
import ctypes
import ctypes.wintypes as wt
import struct
import time
import win

k = ctypes.WinDLL("kernel32", use_last_error=True)
k.OpenProcess.restype = wt.HANDLE
k.VirtualAllocEx.restype = ctypes.c_void_p
k.VirtualAllocEx.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.c_size_t, wt.DWORD, wt.DWORD]
k.WriteProcessMemory.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p]
k.VirtualProtectEx.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.c_size_t, wt.DWORD, ctypes.POINTER(wt.DWORD)]

pid = win.find_pid()
p = win.Proc(pid)
h = k.OpenProcess(0x1F0FFF, False, pid)
BASE = 0x400000


def win_modules(pid):
    psapi = ctypes.WinDLL("psapi")
    mods = (ctypes.c_void_p * 1024)()
    need = wt.DWORD()
    psapi.EnumProcessModulesEx(h, mods, ctypes.sizeof(mods), ctypes.byref(need), 3)
    out = []
    for m in mods[: need.value // ctypes.sizeof(ctypes.c_void_p)]:
        name = ctypes.create_unicode_buffer(260)
        psapi.GetModuleBaseNameW(h, ctypes.c_void_p(m), name, 260)
        out.append((m or 0, name.value))
    return out


def wr(addr, data):
    old = wt.DWORD()
    k.VirtualProtectEx(h, addr, len(data), 0x40, ctypes.byref(old))
    buf = ctypes.create_string_buffer(data)
    if not k.WriteProcessMemory(h, addr, buf, len(data), None):
        raise OSError(ctypes.get_last_error())


gbase = next(m for m in win_modules(pid) if m[1].lower() == "glide2x.dll")[0]
ghdr = p.read(gbase, 0x400)
gpe = struct.unpack_from("<I", ghdr, 0x3C)[0]
exp_rva = struct.unpack_from("<I", ghdr, gpe + 0x78)[0]
nfunc, nname, afunc, aname, aord = struct.unpack_from("<IIIII", p.read(gbase + exp_rva, 40), 20)
funcs = struct.unpack("<%dI" % nfunc, p.read(gbase + afunc, 4 * nfunc))
names = struct.unpack("<%dI" % nname, p.read(gbase + aname, 4 * nname))
ords = struct.unpack("<%dH" % nname, p.read(gbase + aord, 2 * nname))
exports = {gbase + funcs[o]: p.read(gbase + nr, 64).split(b"\0")[0].decode() for nr, o in zip(names, ords)}
data = p.read(0x4B0000, 0x2C0000)
slots = []
for off in range(0, len(data) - 3, 4):
    v = struct.unpack_from("<I", data, off)[0]
    if v in exports:
        slots.append((0x4B0000 + off, exports[v]))
print(len(slots), "glide pointers found")
n = len(slots)
mem = k.VirtualAllocEx(h, None, 0x1000 + n * 32, 0x3000, 0x40)
counters = mem
stubs = mem + 0x800
origs = mem + 0x1000
for idx, (slot, nm) in enumerate(slots):
    orig = struct.unpack("<I", p.read(slot, 4))[0]
    wr(origs + 4 * idx, struct.pack("<I", orig))
    stub = stubs + 16 * idx
    code = b"\xF0\xFF\x05" + struct.pack("<I", counters + 4 * idx) + b"\xFF\x25" + struct.pack("<I", origs + 4 * idx)
    wr(stub, code)
for idx, (slot, nm) in enumerate(slots):
    wr(slot, struct.pack("<I", stubs + 16 * idx))

c0 = struct.unpack("<%dI" % n, p.read(counters, 4 * n))
time.sleep(3)
c1 = struct.unpack("<%dI" % n, p.read(counters, 4 * n))
rows = sorted(((b - a) / 3, nm) for a, b, (_, nm) in zip(c0, c1, slots))
for r, nm in reversed(rows):
    if r:
        print("%9.1f/s  %s" % (r, nm))
