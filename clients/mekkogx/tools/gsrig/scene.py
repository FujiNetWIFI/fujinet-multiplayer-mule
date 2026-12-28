#!/usr/bin/env python3
"""scene.py -- one scene (screenshots/scenes, tools/gsref/scenes) turned into a script
for rig.sh: the offline test mode through the game's own hooks, and at each
snap the picture and the memory check.py wants.

    tools/gsrig/scene.py FILE.scen > SCRIPT
"""
import sys

DIRS = {"d": 1, "r": 2, "u": 4, "l": 8}
print("until @test_hook+1 0xC3 1500")
tested = False
for row in open(sys.argv[1]):
    word = row.split("#")[0].split()
    if not word:
        continue
    if word[0] == "test":
        vals = [int(val) for val in word[1:]] + [0, 0, 0]
        for num, val in ((1, vals[0] + 1), (2, vals[1]), (3, vals[2]), (0, 0x5A)):
            print("poke @test_hook+%d %d" % (num, val))
        print("until @test_hook 0xA5 300")
    elif word[0] == "hold":
        print("poke @inp_hook 1")
        print("poke @inp_hook_dir %d" % (0 if word[1] == "none" else sum(DIRS[val] for val in word[1])))
    elif word[0] == "press":
        print("poke @inp_hook 1\npoke @inp_hook_btn 1\nwait 6\npoke @inp_hook_btn 0")
    elif word[0] == "key":
        print("poke @inp_hook 1\npoke @inp_hook_key %s" % word[1])
    elif word[0] == "snap":
        print("snap %s" % word[1])
        print("dump %s.e1 0xE12000 0x8000" % word[1])
        print("dump %s.b1 0x012000 0xA000" % word[1])
        print("dump %s.b0 0x000000 0xC000" % word[1])
    else:
        print(row.strip())
