"""Keyboard, mouse, screenshots and process memory for driving the 1998 game."""
import ctypes
import ctypes.wintypes as wt
import os
import subprocess
import time

user32 = ctypes.WinDLL("user32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

# DirectInput reads scan codes, so keys are sent as scan codes.
SC = {
    "esc": 0x01, "1": 0x02, "2": 0x03, "enter": 0x1C, "space": 0x39,
    "up": 0xC8, "down": 0xD0, "left": 0xCB, "right": 0xCD,
    "a": 0x1E, "z": 0x2C, "x": 0x2D, "c": 0x2E, "q": 0x10, "w": 0x11,
    "lshift": 0x2A, "lctrl": 0x1D, "f1": 0x3B, "f2": 0x3C, "f3": 0x3D, "f4": 0x3E,
    "tab": 0x0F, "y": 0x15, "n": 0x31,
}
EXTENDED = {"up", "down", "left", "right"}
SC["backspace"] = 0x0E
for _row, _start in (("qwertyuiop", 0x10), ("asdfghjkl", 0x1E), ("zxcvbnm", 0x2C)):
    for _i, _ch in enumerate(_row):
        SC[_ch] = _start + _i


def type_text(text):
    for ch in text.lower():
        tap("space" if ch == " " else ch, 0.04)


class KEYBDINPUT(ctypes.Structure):
    _fields_ = [("wVk", wt.WORD), ("wScan", wt.WORD), ("dwFlags", wt.DWORD),
                ("time", wt.DWORD), ("dwExtraInfo", ctypes.c_size_t)]


class MOUSEINPUT(ctypes.Structure):
    _fields_ = [("dx", wt.LONG), ("dy", wt.LONG), ("mouseData", wt.DWORD),
                ("dwFlags", wt.DWORD), ("time", wt.DWORD), ("dwExtraInfo", ctypes.c_size_t)]


class _U(ctypes.Union):
    _fields_ = [("ki", KEYBDINPUT), ("mi", MOUSEINPUT), ("pad", ctypes.c_byte * 32)]


class INPUT(ctypes.Structure):
    _fields_ = [("type", wt.DWORD), ("u", _U)]


def _send(inp):
    user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(INPUT))


def key(name, down):
    flags = 0x0008 | (0 if down else 0x0002)   # SCANCODE, KEYUP
    if name in EXTENDED:
        flags |= 0x0001
    i = INPUT(type=1)
    i.u.ki = KEYBDINPUT(0, SC[name] & 0xFF, flags, 0, 0)
    _send(i)


def tap(name, hold=0.08):
    key(name, True)
    time.sleep(hold)
    key(name, False)
    time.sleep(0.05)


def click(x, y, w=None, h=None):
    """Click at (x, y) in screen pixels."""
    sw, sh = user32.GetSystemMetrics(0), user32.GetSystemMetrics(1)
    i = INPUT(type=0)
    i.u.mi = MOUSEINPUT(int(x * 65535 / (sw - 1)), int(y * 65535 / (sh - 1)), 0, 0x8001 | 0x4000, 0, 0)
    _send(i)
    time.sleep(0.05)
    for f in (0x0002, 0x0004):
        i.u.mi = MOUSEINPUT(0, 0, 0, f, 0, 0)
        _send(i)
        time.sleep(0.05)


def _rel(dx, dy):
    i = INPUT(type=0)
    i.u.mi = MOUSEINPUT(int(dx), int(dy), 0, 0x0001, 0, 0)
    _send(i)


# The game shell draws its own cursor from DirectInput mouse movement, at
# about half a pixel per mickey; it stops at the screen edges.
MICKEYS_PER_PIXEL = 2.0


def grab_rgb():
    """The screen as (width, height, bytes RGB) at its own size."""
    out = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi",
                          "-i", "ddagrab=output_idx=0:framerate=5", "-frames:v", "1",
                          "-vf", "hwdownload,format=bgra,format=rgb24", "-f", "rawvideo", "-"],
                         capture_output=True).stdout
    w, h = screen_size()
    return w, h, out


def find_cursor():
    """The tip of the shell's blue arrow cursor, or None."""
    w, h, px = grab_rgb()
    if len(px) < w * h * 3:
        return None
    def blue(x, y):
        if x >= w or y >= h:
            return False
        i = (y * w + x) * 3
        return px[i] < 24 and 0x14 < px[i + 1] < 0x40 and px[i + 2] > 0xC8

    for y in range(h):
        for x in range(w):
            if blue(x, y):
                n = sum(blue(x + a, y + b) for a in range(-2, 12) for b in range(0, 12))
                if n >= 12:
                    return (x, y)   # first match in reading order is the tip
    return None


def game_click(x, y, tries=8):
    """Click at (x, y) in the game's 640x480 shell, steering its cursor."""
    for _ in range(tries):
        c = find_cursor()
        if c is None:
            _rel(5, 5)
            time.sleep(0.1)
            continue
        dx, dy = x - c[0], y - c[1]
        if abs(dx) <= 2 and abs(dy) <= 2:
            break
        n = max(1, int(max(abs(dx), abs(dy)) / 4))
        for _ in range(n):
            _rel(dx / n * 0.8, dy / n * 0.8)
            time.sleep(0.01)
        time.sleep(0.15)
    time.sleep(0.1)
    i = INPUT(type=0)
    for f in (0x0002, 0x0004):
        i.u.mi = MOUSEINPUT(0, 0, 0, f, 0, 0)
        _send(i)
        time.sleep(0.08)


def focus_game(title="PowerSlide (TM)"):
    hwnd = user32.FindWindowW(None, title)
    if hwnd:
        user32.ShowWindow(hwnd, 9)   # SW_RESTORE
        user32.SetForegroundWindow(hwnd)
    return hwnd


def screen_size():
    return user32.GetSystemMetrics(0), user32.GetSystemMetrics(1)


def shot(path, width=1280):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi",
                    "-i", "ddagrab=output_idx=0:framerate=5", "-frames:v", "1",
                    "-vf", f"hwdownload,format=bgra,scale={width}:-1", path], check=False)
    return path


# --- process memory -----------------------------------------------------------

PROCESS_VM_READ = 0x0010
PROCESS_QUERY_INFORMATION = 0x0400


class MBI(ctypes.Structure):
    _fields_ = [("BaseAddress", ctypes.c_void_p), ("AllocationBase", ctypes.c_void_p),
                ("AllocationProtect", wt.DWORD), ("PartitionId", wt.WORD),
                ("RegionSize", ctypes.c_size_t), ("State", wt.DWORD),
                ("Protect", wt.DWORD), ("Type", wt.DWORD)]


def find_pid(name="powerslide.exe"):
    out = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {name}", "/FO", "CSV", "/NH"],
                         capture_output=True, text=True).stdout
    for line in out.splitlines():
        parts = line.strip('"').split('","')
        if len(parts) > 1 and parts[0].lower() == name:
            return int(parts[1])
    return None


class Proc:
    def __init__(self, pid):
        self.h = kernel32.OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION, False, pid)
        if not self.h:
            raise OSError(ctypes.get_last_error())

    def read(self, addr, size):
        buf = ctypes.create_string_buffer(size)
        n = ctypes.c_size_t()
        if not kernel32.ReadProcessMemory(self.h, ctypes.c_void_p(addr), buf, size, ctypes.byref(n)):
            return None
        return buf.raw[:n.value]

    def regions(self):
        """Committed, readable, writable private or image memory."""
        addr = 0
        mbi = MBI()
        while addr < 0x7FFF0000:
            if not kernel32.VirtualQueryEx(self.h, ctypes.c_void_p(addr), ctypes.byref(mbi), ctypes.sizeof(mbi)):
                break
            base = mbi.BaseAddress or 0
            if mbi.State == 0x1000 and mbi.Protect in (0x04, 0x40, 0x08, 0x80) and not (mbi.Protect & 0x100):
                yield base, mbi.RegionSize
            addr = base + mbi.RegionSize
