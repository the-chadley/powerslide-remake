"""Reads and sets nGlide's options through its configurator window.
python nglide.py                -> list each option and its choices
python nglide.py 0=Desktop 1=4:3 -> pick choices (by text start) and Apply"""
import ctypes
import ctypes.wintypes as wt
import subprocess
import sys
import time

u = ctypes.WinDLL("user32")
CB_GETCOUNT, CB_GETCURSEL, CB_SETCURSEL, CB_GETLBTEXT, CB_GETLBTEXTLEN = 0x146, 0x147, 0x14E, 0x148, 0x149
WM_COMMAND, BM_CLICK = 0x111, 0xF5
u.SendMessageW.argtypes = [wt.HWND, wt.UINT, wt.WPARAM, wt.LPARAM]
u.SendMessageW.restype = ctypes.c_ssize_t

def find_config():
    found = []
    TOP = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)

    def each(h, _):
        t = ctypes.create_unicode_buffer(128)
        u.GetWindowTextW(h, t, 128)
        if t.value.startswith("nGlide") and t.value.endswith("configurator"):
            found.append(h)
        return True
    u.EnumWindows(TOP(each), 0)
    return found[0] if found else None


hwnd = find_config()
if not hwnd:
    subprocess.Popen([r"C:\Steam\steamapps\common\Powerslide\nglide_config.exe"])
    time.sleep(2)
    hwnd = find_config()

kids = []
PROC = ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)


def cb(h, _):
    name = ctypes.create_unicode_buffer(64)
    u.GetClassNameW(h, name, 64)
    text = ctypes.create_unicode_buffer(128)
    u.GetWindowTextW(h, text, 128)
    kids.append((h, name.value, text.value))
    return True


u.EnumChildWindows(hwnd, PROC(cb), 0)
combos = [k[0] for k in kids if k[1] == "ComboBox"]


def items(c):
    out = []
    for i in range(u.SendMessageW(c, CB_GETCOUNT, 0, 0)):
        n = u.SendMessageW(c, CB_GETLBTEXTLEN, i, 0)
        buf = ctypes.create_unicode_buffer(n + 1)
        u.SendMessageW(c, CB_GETLBTEXT, i, ctypes.cast(buf, ctypes.c_void_p).value)
        out.append(buf.value)
    return out


if len(sys.argv) == 1:
    for i, c in enumerate(combos):
        its = items(c)
        cur = u.SendMessageW(c, CB_GETCURSEL, 0, 0)
        print(i, "now:", its[cur] if 0 <= cur < len(its) else "?", "| choices:", " ; ".join(its))
else:
    for arg in sys.argv[1:]:
        i, want = arg.split("=", 1)
        c = combos[int(i)]
        its = items(c)
        k = next(j for j, t in enumerate(its) if t.startswith(want))
        u.SendMessageW(c, CB_SETCURSEL, k, 0)
        cid = u.GetDlgCtrlID(c)
        u.SendMessageW(hwnd, WM_COMMAND, (1 << 16) | cid, c)   # CBN_SELCHANGE
        print(i, "->", its[k])
    apply_btn = next(k[0] for k in kids if k[1] == "Button" and k[2].replace("&", "") == "Apply")
    u.SendMessageW(apply_btn, BM_CLICK, 0, 0)
    print("applied")
