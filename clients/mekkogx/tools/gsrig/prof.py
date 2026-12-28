#!/usr/bin/env python3
"""prof.py -- a gsrig `prof` file (address and samples) by function, C,
assembly and bank 1's.

usage: prof.py PROFILE [N]     (the labels: LABELS=, or build/apple2gs/link.lbl)
"""
import os
import sys
from bisect import bisect_right

here = os.path.dirname(os.path.abspath(__file__))
top = int(sys.argv[2]) if len(sys.argv) > 2 else 30
syms = {(int(row.split()[1], 16), row.split()[2][1:]) for row in
        open(os.environ.get("LABELS", os.path.join(here, "../../build/apple2gs/link.lbl")))}
# (the engine's in bank 1 are at the addresses bank 0 has other things at)
mine = {row.split(":")[0] for row in open(os.path.join(here, "../../src/apple2gs/engine.s")) if row[:1].isalpha() and ":" in row}
syms = [sorted((addr, name) for addr, name in syms if not name.startswith(("__", "@")) and (name in mine) == bool(bank))
        for bank in range(2)]
addrs = [[addr for addr, name in each] for each in syms]
count, total = {}, 0
for row in open(sys.argv[1]):
    addr, num = int(row.split()[0], 16), int(row.split()[1])
    bank, low = addr >> 16, addr & 0xFFFF
    if bank > 1 or (bank == 0 and (0xC000 <= low < 0xD000 or low >= 0xE000)):
        name = "(ROM, I/O, ProDOS)"
    else:
        name = "%d:%s" % (bank, syms[bank][bisect_right(addrs[bank], low) - 1][1])
    count[name] = count.get(name, 0) + num
    total += num
for name, num in sorted(count.items(), key=lambda each: -each[1])[:top]:
    print("%6d %5.1f%%  %s" % (num, 100 * num / total, name))
print("%6d samples" % total)
