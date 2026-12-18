"""Samples where the 1998 game's busiest thread spends its time, by module.
Needs a 32-bit view: uses Wow64GetThreadContext. Run during a race."""
import collections
import ctypes
import ctypes.wintypes as wt
import time
import win

k = ctypes.WinDLL("kernel32", use_last_error=True)
psapi = ctypes.WinDLL("psapi")
pid = win.find_pid()


class WOW64_CONTEXT(ctypes.Structure):
    _fields_ = [("ContextFlags", wt.DWORD), ("Dr", wt.DWORD * 6), ("Float", ctypes.c_byte * 112),
                ("SegGs", wt.DWORD), ("SegFs", wt.DWORD), ("SegEs", wt.DWORD), ("SegDs", wt.DWORD),
                ("Edi", wt.DWORD), ("Esi", wt.DWORD), ("Ebx", wt.DWORD), ("Edx", wt.DWORD),
                ("Ecx", wt.DWORD), ("Eax", wt.DWORD), ("Ebp", wt.DWORD), ("Eip", wt.DWORD),
                ("SegCs", wt.DWORD), ("EFlags", wt.DWORD), ("Esp", wt.DWORD), ("SegSs", wt.DWORD),
                ("Ext", ctypes.c_byte * 512)]


class THREADENTRY32(ctypes.Structure):
    _fields_ = [("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("th32ThreadID", wt.DWORD),
                ("th32OwnerProcessID", wt.DWORD), ("tpBasePri", wt.LONG), ("tpDeltaPri", wt.LONG),
                ("dwFlags", wt.DWORD)]


class FILETIME(ctypes.Structure):
    _fields_ = [("lo", wt.DWORD), ("hi", wt.DWORD)]


def threads():
    snap = k.CreateToolhelp32Snapshot(4, 0)
    te = THREADENTRY32()
    te.dwSize = ctypes.sizeof(te)
    out = []
    ok = k.Thread32First(snap, ctypes.byref(te))
    while ok:
        if te.th32OwnerProcessID == pid:
            out.append(te.th32ThreadID)
        ok = k.Thread32Next(snap, ctypes.byref(te))
    k.CloseHandle(snap)
    return out


def cpu(h):
    a, b, c, d = FILETIME(), FILETIME(), FILETIME(), FILETIME()
    k.GetThreadTimes(h, ctypes.byref(a), ctypes.byref(b), ctypes.byref(c), ctypes.byref(d))
    return ((c.hi << 32 | c.lo) + (d.hi << 32 | d.lo)) / 1e7


k.OpenThread.restype = wt.HANDLE
hs = {t: k.OpenThread(0x1FFFFF, False, t) for t in threads()}
c0 = {t: cpu(h) for t, h in hs.items()}
time.sleep(1)
busy = max(hs, key=lambda t: cpu(hs[t]) - c0[t])
print("busiest thread", busy, "cpu %.2f" % (cpu(hs[busy]) - c0[busy]))
h = hs[busy]

# module map
k.OpenProcess.restype = wt.HANDLE
ph = k.OpenProcess(0x0410, False, pid)
mods = (ctypes.c_void_p * 1024)()
need = wt.DWORD()
psapi.EnumProcessModulesEx(ph, mods, ctypes.sizeof(mods), ctypes.byref(need), 1)


class MODINFO(ctypes.Structure):
    _fields_ = [("base", ctypes.c_void_p), ("size", wt.DWORD), ("entry", ctypes.c_void_p)]


ranges = []
for m in mods[: need.value // ctypes.sizeof(ctypes.c_void_p)]:
    name = ctypes.create_unicode_buffer(260)
    psapi.GetModuleBaseNameW(ph, ctypes.c_void_p(m), name, 260)
    mi = MODINFO()
    psapi.GetModuleInformation(ph, ctypes.c_void_p(m), ctypes.byref(mi), ctypes.sizeof(mi))
    ranges.append((mi.base or 0, (mi.base or 0) + mi.size, name.value))

counts = collections.Counter()
eips = collections.Counter()
for _ in range(400):
    k.SuspendThread(h)
    ctx = WOW64_CONTEXT()
    ctx.ContextFlags = 0x10001
    if k.Wow64GetThreadContext(h, ctypes.byref(ctx)):
        e = ctx.Eip
        mod = next((n for a, b, n in ranges if a <= e < b), "?")
        counts[mod] += 1
        if mod.lower() == "powerslide.exe":
            eips[e & ~0xFF] += 1
    k.ResumeThread(h)
    time.sleep(0.005)
for m, n in counts.most_common(12):
    print("%5d  %s" % (n, m))
print("hot game code:", ["0x%08X:%d" % (e, n) for e, n in eips.most_common(8)])
