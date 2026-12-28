#!/usr/bin/env python3
"""sounds.py -- a script for rig.sh that records the IIgs's twelve effects,
each alone: their voices (snd.s) are started by poking while a screen
stands. --level DIR: how loud each came out.

    tools/gsrig/sounds.py > SCRIPT
"""
import array
import glob
import math
import os
import sys
import wave

NAMES = "select sample error buy alert over trade event founder step tick tock".split()
if sys.argv[1:2] == ["--level"]:
    for name in sorted(glob.glob(sys.argv[2] + "/*.wav")):
        with wave.open(name) as snd:
            rate, chans = snd.getframerate(), snd.getnchannels()
            pcm = array.array("h", snd.readframes(snd.getnframes()))[::chans]
        loud = max((math.sqrt(sum(val * val for val in pcm[pos:pos + rate // 20]) / (rate // 20))
                    for pos in range(0, len(pcm) - rate // 20, rate // 20)), default=0)
        heard = [pos for pos, val in enumerate(pcm) if abs(val) > 200]
        print("%-22s peak %5d  loudest 50 ms rms %5d  heard %4d ms" % (
            os.path.basename(name), max(map(abs, pcm)), loud, 1000 * (heard[-1] - heard[0]) // rate if heard else 0))
    sys.exit()
here = os.path.dirname(os.path.abspath(__file__))
labels = {}
for row in open(os.path.join(here, "../../build/apple2gs/link.lbl")):
    words = row.split()
    labels.setdefault(words[2][1:], int(words[1], 16))
print("until @test_hook+1 0xC3 1500\nwait 120")
for num, name in enumerate(NAMES):
    first = 2 if num >= 9 else 0
    for voice, part in ((first, "a"), (first + 1, "b")):
        track = labels["trk_%s_%s" % (name, part)]
        print("poke %d 0" % (labels["s_left"] + voice))
        print("poke %d %d" % (labels["s_lo"] + voice, track & 255))
        print("poke %d %d" % (labels["s_hi"] + voice, track >> 8))
    print("wav 75 %02d-%s.wav" % (num, name))
