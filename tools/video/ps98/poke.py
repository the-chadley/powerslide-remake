"""Writes bytes into the running 1998 game: python poke.py 0xADDR b1 [b2 ...]
(hex or decimal values). For trying out fields found with dump_records.py."""
import ctypes
import ctypes.wintypes as wt
import sys
import win

k = ctypes.WinDLL("kernel32", use_last_error=True)
k.OpenProcess.restype = wt.HANDLE


def poke(addr, data):
    h = k.OpenProcess(0x1F0FFF, False, win.find_pid())
    old = wt.DWORD()
    k.VirtualProtectEx(h, ctypes.c_void_p(addr), len(data), 0x40, ctypes.byref(old))
    ok = k.WriteProcessMemory(h, ctypes.c_void_p(addr), data, len(data), None)
    k.CloseHandle(h)
    return bool(ok)


if __name__ == "__main__":
    addr = int(sys.argv[1], 0)
    print(poke(addr, bytes(int(v, 0) for v in sys.argv[2:])))
