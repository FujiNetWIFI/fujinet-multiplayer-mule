#!/usr/bin/env python3
"""speed.py -- a script for rig.sh: frames lost and where the time goes, in
the test mode. With OUT given, reads the rig's gsrig.out instead.

    tools/gsrig/speed.py NAME > SCRIPT;  tools/gsrig/speed.py --read OUTDIR
"""
import re
import sys

# phase + 1, what (test.c), frames before, the hooks held
CASES = {"walk-town": (4, 0, 0, 200, 2), "walk-map": (4, 0, 0, 230, 8), "grant": (2, 0, 0, 1000, 0), "ship": (2, 0, 0, 300, 0),
         "trading": (7, 3, 0, 200, 4), "land-auction": (3, 3, 0, 200, 4), "declare": (6, 1, 0, 300, 0), "declare-held": (6, 1, 0, 300, 4),
         "production": (5, 0, 0, 200, 0), "event-1": (5, 1, 0, 200, 0), "event-3": (5, 3, 0, 200, 0),
         "fire": (5, 8, 0, 200, 0), "summary": (8, 0, 0, 100, 0), "lobby": (1, 0, 0, 100, 0), "goods": (6, 0, 0, 100, 0)}
if sys.argv[1] == "--read":
    text = open(sys.argv[2] + "/gsrig.out").read()
    vals = [int(low, 16) | int(high, 16) << 8 for low, high in re.findall(r"peek \w+: (\w\w) (\w\w)", text)]
    frames, passes = (vals[pos + 2] - vals[pos] & 0xFFFF for pos in (0, 1))
    print("%-14s %d frames, %d passes: %.1f%% lost" % (sys.argv[2].split("/")[-1], frames, passes, 100 * (frames - passes) / frames))
    sys.exit()
phase, arg, more, before, held = CASES[sys.argv[1]]
print("until @test_hook+1 0xC3 1500")
for num, val in ((1, phase), (2, arg), (3, more), (0, 0x5A)):
    print("poke @test_hook+%d %d" % (num, val))
print("until @test_hook 0xA5 300\npoke @inp_hook 1\npoke @inp_hook_dir %d" % held)
print("wait %d\npeek @frame_count 2\npeek @passes 2\nprof 300 prof.txt\npeek @frame_count 2\npeek @passes 2\nsnap end" % before)
