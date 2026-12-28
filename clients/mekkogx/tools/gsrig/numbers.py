#!/usr/bin/env python3
"""numbers.py -- the auction's money and units as the pixels have them, held
to the state (dumps of a live game: NAME.b0 0x000000 0xC000, NAME.b1
0x012000 0x8000), and st to its two copies.

usage: numbers.py LABELS OUTDIR...
"""
import glob
import os
import re
import sys

syms = {row.split()[2][1:]: int(row.split()[1], 16) for row in open(sys.argv[1]) if row.split()[2].startswith("._")}
st_at = syms["_st"]
art = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../gen/apple2gs/gsart.s")).read().split("_shr_font:")[1]
art = bytes(int(val, 16) for val in re.findall(r"\$([0-9A-Fa-f]{1,2})\b", art)[:64 * 8])
FONT = {art[num * 8:num * 8 + 8]: chr(32 + num) for num in range(64)}
tally = {"right": 0, "behind": 0, "garbled": 0, "dumps": 0, "copies right": 0}
settled = {"right": 0, "wrong": 0}
for outdir in sys.argv[2:]:
    for name in sorted(glob.glob(outdir + "/*.b1")):
        low, scr = open(name[:-3] + ".b0", "rb").read(), open(name, "rb").read()
        state = low[st_at:st_at + 550]
        if state[3] != 6 or state[403] < 2:
            continue
        tally["dumps"] += 1
        tally["copies right"] += low.count(state) >= 3
        good, done = state[397], state[403] == 4
        for seat in range(4):
            here = 16 + 29 * seat
            money = state[here + 12] | state[here + 13] << 8
            for wide, row, left, size, want in ((8, 20, seat * 40, 5, money), (4, 21, seat * 40 + 16, 4, state[here + 14 + good])):
                text = ""
                for num in range(size):
                    bits = []
                    for line in range(8):
                        pos = ((row * 8 + 4 + line) * 160) + left + num * wide
                        cells = scr[pos:pos + wide]
                        nibs = cells if wide == 8 else [nib for byte in cells for nib in (byte >> 4, byte & 15)]
                        bits.append(sum(128 >> bit for bit, val in enumerate(nibs) if val))
                    text += FONT.get(bytes(bits), "#")
                shown = text.strip()
                if shown == str(want) and text == shown.rjust(size):
                    tally["right"] += 1
                    settled["right"] += done
                else:
                    fine = shown.isdigit() and text == shown.rjust(size) and abs(int(shown) - want) < 1500
                    tally["behind" if fine else "garbled"] += 1
                    settled["wrong"] += done
                    if not fine or done:
                        print(name, "seat", seat, repr(text), "state", want)
print(tally, "; the auction over:", settled)
