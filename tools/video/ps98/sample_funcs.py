"""Samples the 1998 game's busiest thread and names the function it is in
(nearest export below the address, for any loaded DLL; raw address for the
game itself), plus the game return address nearest the top of the stack."""
import collections
import ctypes
import struct
import time
import sample_eip as s
import win

p = win.Proc(s.pid)


def exports_of(base):
    try:
        hdr = p.read(base, 0x400)
        pe = struct.unpack_from("<I", hdr, 0x3C)[0]
        rva = struct.unpack_from("<I", hdr, pe + 0x78)[0]
        if not rva:
            return []
        nf, nn, af, an, ao = struct.unpack_from("<IIIII", p.read(base + rva, 40), 20)
        funcs = struct.unpack("<%dI" % nf, p.read(base + af, 4 * nf))
        names = struct.unpack("<%dI" % nn, p.read(base + an, 4 * nn))
        ords = struct.unpack("<%dH" % nn, p.read(base + ao, 2 * nn))
        return sorted((base + funcs[o], p.read(base + n, 64).split(b"\0")[0].decode(errors="replace"))
                      for n, o in zip(names, ords))
    except Exception:
        return []


ex = {a: exports_of(a) for a, b, n in s.ranges}


def name(v):
    for a, b, n in s.ranges:
        if a <= v < b:
            if n.lower() == "powerslide.exe":
                return "game:%08x" % v
            best = "?"
            for ea, en in ex[a]:
                if ea <= v:
                    best = en
                else:
                    break
            return "%s!%s" % (n, best)
    return "?"


code = p.read(0x401000, 0x100000)


def is_ret(v):
    o = v - 0x401000
    return 6 <= o < len(code) and (code[o - 5] == 0xE8 or (code[o - 6] == 0xFF and code[o - 5] == 0x15))


here = collections.Counter()
caller = collections.Counter()
for _ in range(400):
    s.k.SuspendThread(s.h)
    ctx = s.WOW64_CONTEXT()
    ctx.ContextFlags = 0x10001
    s.k.Wow64GetThreadContext(s.h, ctypes.byref(ctx))
    st = p.read(ctx.Esp, 0x400)
    s.k.ResumeThread(s.h)
    here[name(ctx.Eip)] += 1
    r = next((v for v in struct.unpack("<256I", st) if is_ret(v)), 0)
    caller["%08x" % r] += 1
    time.sleep(0.004)
print("in:")
for n, c in here.most_common(10):
    print("%5d  %s" % (c, n))
print("nearest game return:", caller.most_common(8))
