#!/usr/bin/env python3
"""stalls.py -- a gsrig `stalls` file: for every phase and kind (long,
short) the share of each step of the main loop (dbg_at), and its functions.

usage: LABELS=LBL stalls.py FILE [PHASE...]
"""
import os
import subprocess
import sys
import tempfile
from collections import defaultdict

rows = defaultdict(list)
for row in open(sys.argv[1]):
    key, addr, num = row.split()
    rows[key].append((addr, int(num)))
sums = {key: sum(num for _frame, num in each) for key, each in rows.items()}
for key in sorted(rows, key=lambda key: (key[:-1], -sums[key])):
    if sys.argv[2:] and key[0] not in sys.argv[2:]:
        continue
    whole = sum(num for other, num in sums.items() if other[:-1] == key[:-1])
    if sums[key] * 20 < whole:
        continue
    print("== phase %s, %s, step %s: %.0f%% of %d" % (key[0], key[1:-1], key[-1], 100 * sums[key] / whole, whole))
    with tempfile.NamedTemporaryFile("w") as out:
        out.writelines("%s %d\n" % each for each in rows[key])
        out.flush()
        prof = os.path.join(os.path.dirname(os.path.abspath(__file__)), "prof.py")
        print(subprocess.run([sys.executable, prof, out.name, "9"], capture_output=True, text=True).stdout, end="")
