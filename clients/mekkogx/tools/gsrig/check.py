#!/usr/bin/env python3
"""check.py -- the program's screen against the reference: what scene.py's
scripts dumped (NAME.e1, bank $E1's $2000-$9FFF, what shows; NAME.b1, bank
1's $2000-$BFFF; NAME.b0, bank 0) beside tools/gsref's picture of the same
scene (NAME.bg: without the sprites, which are laid over it here as the
program last drew them, for they move and the two do not start together).

    tools/gsrig/check.py DIR NAME...        SHOW=1: a picture of each fault

A clock on the screen (a bar, a number) may stand elsewhere: that is what a
difference may be; look at it.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
REF = os.path.join(ROOT, "build", "gsref", "shots")
TOP = 4
labels = {}
for row in open(os.path.join(ROOT, "build", "apple2gs", "link.lbl")):
    words = row.split()
    labels.setdefault(words[2][1:], int(words[1], 16))
art = {name: [int(val, 0) for val in vals.replace("\n", " ").split(",") if val.strip()] for name, vals in
       re.findall(r"(\w+)\[\d*\]\s*=\s*\{([^}]*)\}", open(os.path.join(ROOT, "gen", "apple2gs", "gsart.h")).read())}


def pixels(data):
    return [val for byte in data[:32000] for val in (byte >> 4, byte & 15)]


def lay(pic, seen):
    shapes, defs = art["gs_shapes"], art["gs_shapedef"]
    for num in range(10):
        shape, frame, xlo, xhi, ylo, yhi, col, flip = seen[num * 8:num * 8 + 8]
        if shape == 255:
            continue
        left = int.from_bytes(bytes((xlo, xhi)), "little", signed=True)
        top = int.from_bytes(bytes((ylo, yhi)), "little", signed=True)
        start, across, wide, high = defs[shape * 4:shape * 4 + 4]
        for down in range(high):
            for right in range(wide):
                bit = wide - 1 - right if flip & 1 else right
                if shapes[start + (frame * high + down) * across + (bit >> 3)] & 0x80 >> (bit & 7) and \
                        0 <= left + right < 160 and 0 <= top + down < 192:
                    pos = (top + down + TOP) * 320 + (left + right) * 2
                    pic[pos] = pic[pos + 1] = col


def picture(where, name, got, want, tone):
    from PIL import Image
    img = Image.new("RGB", (960, 200))
    for pos in range(64000):
        row, col = divmod(pos, 320)
        img.putpixel((col, row), tone(row, got[pos]))
        img.putpixel((320 + col, row), tone(row, want[pos]))
        img.putpixel((640 + col, row), (255, 0, 0) if got[pos] != want[pos] else (0, 0, 0))
    img.resize((1920, 400), 0).save("%s/%s-differs.png" % (where, name))


def check(where, name):
    shown, one, low = (open("%s/%s.%s" % (where, name, end), "rb").read() for end in ("e1", "b1", "b0"))
    ref = open("%s/%s.gs" % (REF, name), "rb").read()
    want = list(open("%s/%s.bg" % (REF, name), "rb").read())
    if low[0x032C]:                             # (LIFTED)
        print("%s: in the middle of a redraw" % name)
        return 1
    pos = labels["seen"] - 0x2000
    lay(want, one[pos:pos + 80])
    work, out = pixels(one), pixels(shown)
    diff = [pos for pos in range(64000) if work[pos] != want[pos]]
    waits = one[labels["D_B"] - 0x2000:]
    late = set()
    for num in range(0, low[0x032E], 2):        # (NDIRTY: boxes still to go out)
        left, wide, top, high = (waits[pos + num] for pos in (0, 56, 112, 168))
        late.update((row * 320 + col) for row in range(top, top + high) for col in range(left * 2, (left + wide + 1) * 2))
    stale = [pos for pos in range(64000) if out[pos] != work[pos] and pos not in late]
    tones = shown[0x7D00:0x7DC8] == ref[0x7D00:0x7DC8] and shown[0x7E00:0x8000] == ref[0x7E00:0x8000]

    def where_at(marks):
        rows, cols = [pos // 320 for pos in marks], [pos % 320 // 2 for pos in marks]
        return " (x %d-%d, y %d-%d)" % (min(cols), max(cols), min(rows) - TOP, max(rows) - TOP) if marks else ""
    print("%-24s %5d differ%s; %d shown wrong%s; palettes %s" % (
        name, len(diff), where_at(diff), len(stale), where_at(stale), "ok" if tones else "DIFFER"))
    if diff and os.environ.get("SHOW"):
        def tone(row, val):
            pos = 0x7E00 + (shown[0x7D00 + row] & 15) * 32 + val * 2
            word = shown[pos] | shown[pos + 1] << 8
            return tuple(17 * (word >> cut & 15) for cut in (8, 4, 0))
        picture(where, name, work, want, tone)
    return len(diff) + len(stale) + (not tones)


sys.exit(1 if sum(check(sys.argv[1], name) for name in sys.argv[2:]) else 0)
