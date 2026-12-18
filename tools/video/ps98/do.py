"""Run steps against the 1998 game: python do.py "click 365 186" "wait 1" "key enter" "shot out.png"."""
import sys
import time
import win

win.focus_game()
time.sleep(0.3)
for step in sys.argv[1:]:
    p = step.split()
    if p[0] == "click":
        win.game_click(int(p[1]), int(p[2]))
    elif p[0] == "wait":
        time.sleep(float(p[1]))
    elif p[0] == "key":
        win.tap(p[1], float(p[2]) if len(p) > 2 else 0.08)
    elif p[0] == "shot":
        win.shot(p[1], int(p[2]) if len(p) > 2 else 640)
