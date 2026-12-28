#!/usr/bin/env python3
"""live.py -- whole games in the rig with autodisk.sh's build.

    tools/gsrig/live.py MINUTES > SCRIPT    a picture every 10 s, and four
                                            times a second what --read wants
    tools/gsrig/live.py --read OUTDIR       frames lost, phase by phase; the link's counts
"""
import sys
import zlib

EVERY = 15
PHASES = "lobby grant land-auction develop production declare trading summary game-over".split()
if sys.argv[1] != "--read":
    print("until @test_hook+1 0xC3 3000\nsnap start")
    print("watch 15 watch.gz @phase 1 @rnd 1 @my_seat 1 @frame_count 2 @passes 2 @ns_cnt 4")
    for num in range(int(sys.argv[1]) * 6):
        print("wait 600\nsnap s%03d" % num)
    sys.exit()
data = zlib.decompressobj(31).decompress(open(sys.argv[2] + "/watch.gz", "rb").read())     # (a run still going, too)
rows = [data[pos:pos + 11] for pos in range(0, len(data) - 10, 11)]
if not rows:
    sys.exit("nothing written yet (it comes as the run ends)")
tally, order = {}, []
for old, new in zip(rows, rows[1:]):
    if old[:2] != new[:2]:
        order.append((new[1], new[0]))
        continue
    # (against the rig's own frames: frame_count is put right by the server's
    # clock, and jumps; a pass may fall either side of a sample, so one more
    # or less is nothing)
    ran = EVERY
    drawn = (new[5] | new[6] << 8) - (old[5] | old[6] << 8) & 0xFFFF
    sums = tally.setdefault(new[0], [0, 0, 0])
    sums[0] += ran
    sums[1] += ran - drawn
    sums[2] += ran - drawn if ran - drawn > 7 else 0
for num in sorted(tally):
    ran, lost, worst = tally[num]
    print("%-12s %6d frames, %5.2f%% lost, %5.2f%% but for the changes of screen" %
          (PHASES[num], ran, 100 * lost / ran, 100 * (lost - worst) / ran))
print("%d samples, rounds up to %d, seat %d, ns_cnt %s" % (len(rows), max(row[1] for row in rows), rows[-1][2], list(rows[-1][7:])))
