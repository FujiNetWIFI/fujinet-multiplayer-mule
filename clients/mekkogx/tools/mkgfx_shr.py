#!/usr/bin/env python3
"""Build the Apple IIgs client's graphics from the original Atari disk:
gen/apple2gs/gsart.h, tables in C (for tools/gsref, the reference pictures, and
tools/apple2gs, which packs them for the program).

usage: mkgfx_shr.py [--atr "M.U.L.E. (1983)(Electronic Arts)(US).atr"] out.h

Super Hi-Res is 320 pixels across, exactly two a colour clock, so the art is
the Atari's own, unscaled (the PCjr too: tools/mkgfx_dos.py, whose tables
these are). Without --atr, stand-in art is used and the Makefile warns. The
generated file must not be committed.

A pixel is a colour number, 0-15. What a number looks like is the line's
palette's business: each of the 200 lines picks one of 16, a set of 16 for
each kind of screen (PALETTES, LINES below). Numbers 1-7 are the same in all
of them, so a sprite and the text keep their colours wherever they are.
"""
import argparse
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mkgfx_hgr as hgr  # noqa: E402
import mkgfx_dos as dos  # noqa: E402

intv = hgr.intv

(GROUND, BLACK, WHITE, P0, P1, P2, P3, YELLOW, RED, LTBLUE, BROWN,
 ALT1, ALT2, ALT3, ALT4, ALT5) = range(16)
# on the map                      in the town
RIVER, BED, ROCK, CREST = ALT1, ALT2, ALT3, ALT4
TEAL, GREEN, SIGN, CORRAL = ALT1, ALT2, ALT3, ALT4

# The Atari's colours (NTSC, tools/extract/ntsc.pal) as a television's glow
# rather than the numbers' own dark: the hue kept, the light raised.
FIXED = {BLACK: 0x000, WHITE: 0xFFF, P0: 0x54D, P1: 0xC3A, P2: 0x1A2, P3: 0xE70, YELLOW: 0xFE3}
RED_, LTBLUE_, BROWN_ = 0xC23, 0x5BF, 0x960

# C_* (gfx.h) as numbers
C_OF = [GROUND, WHITE, P0, P1, P2, P3, RED, YELLOW, ALT3, LTBLUE, BROWN, BROWN, LTBLUE, P2, P1, P3]


def rgb(red, green, blue):
    col = [max(0, min(15, int(value + 0.5))) for value in (red, green, blue)]
    return col[0] << 8 | col[1] << 4 | col[2]


def mix(first, second, part):
    """From one 12-bit colour to another, as three floats."""
    return [((first >> shift) & 15) * (1 - part) + ((second >> shift) & 15) * part for shift in (8, 4, 0)]


def base():
    colours = [0] * 16
    for idx, value in FIXED.items():
        colours[idx] = value
    colours[RED], colours[LTBLUE], colours[BROWN] = RED_, LTBLUE_, BROWN_
    return colours


def pal_text():
    """The text screens and the auctions: space, down to a dusk near the
    ground. Palette 0 is the top's; line_text says which line has which."""
    out = []
    for idx in range(16):
        colours = base()
        part = max(0, idx - 2) / 13
        colours[GROUND] = rgb(*mix(0x000, 0x116, part ** 1.4))
        colours[ALT3] = 0x888
        out.append(colours)
    return out


def dither(value, ypos):
    """The nearest whole number: on every other line rounded up from a
    quarter, else from three quarters, so a step is a blend."""
    return int(value + (0.75 if ypos & 1 else 0.25))


def lines_text():
    return [min(15, dither(ypos / 199 * 15, ypos)) for ypos in range(200)]


def pal_map():
    """The planet: 8 steps down a plot's 32 lines, over and over, each two
    palettes that its even and odd lines take by turns (half a step of the
    4096 colours). The plains roll, the rocks are lit from above, the river
    glints."""
    out = []
    for which in range(16):
        colours = base()
        band, odd = which >> 1, which & 1
        part = 0.5 - 0.5 * math.cos(2 * math.pi * (band + 0.5) / 8)       # 0 at a plot's edges
        colours[GROUND] = 0x888 if part + (0.35 if odd else -0.35) > 0.5 else 0x777
        wave = 0.5 + 0.5 * math.sin(2 * math.pi * band / 2.67)
        colours[RIVER] = rgb(*mix(0x59E, 0x8CF, wave))
        colours[BED] = rgb(*mix(0x239, 0x35B, wave))
        colours[ROCK] = rgb(*mix(0x543, 0x321, band / 6))
        colours[CREST] = 0xDCB
        out.append(colours)
    return out


def lines_map():
    return [(((ypos - 4 - 16) & 31) >> 2) * 2 + (ypos & 1) for ypos in range(200)]


# the town's lines (Atari's), and what each building's paint does down them
TOWN_BANDS = [(0, 24)] + [(24 + num * 6, 30 + num * 6) for num in range(6)] + [(60, 88)] + \
             [(88 + num * 8, 96 + num * 8) for num in range(7)] + [(144, 200)]


def pal_town():
    out = []
    for idx, (first, last) in enumerate(TOWN_BANDS):
        colours = base()
        ypos = (first + last) / 2
        colours[GROUND] = rgb(*mix(0x888, 0x666, ypos / 170))
        lower = first >= 60
        part = (idx - 8) / 6 if lower else (idx - 1) / 5           # down a building
        part = max(0, min(1, part))
        colours[TEAL] = rgb(*mix(0x1B9, 0x064, part))
        colours[GREEN] = rgb(*mix(0x5C2, 0x260, part))
        colours[RED] = rgb(*mix(0xE34, 0x812, min(1, part * 1.5))) if lower else RED_
        colours[BROWN] = rgb(*mix(0xC92, 0x740, part)) if not lower else BROWN_
        colours[SIGN] = rgb(*mix(0xDDC, 0xBBA, part))
        colours[CORRAL] = rgb(*mix(0xCB9, 0xA97, part))
        out.append(colours)
    return out


def lines_town():
    out = []
    for ypos in range(200):
        line = max(0, min(191, ypos - 4))
        out.append(next(idx for idx, (first, last) in enumerate(TOWN_BANDS) if first <= line < last))
    return out


SETS = [("text", pal_text, lines_text), ("map", pal_map, lines_map), ("town", pal_town, lines_town)]

TOWN_OF = {0x00: BLACK, 0x08: SIGN, 0x0C: SIGN, 0x24: BROWN, 0xB4: TEAL, 0xC4: TEAL, 0xD4: GREEN, 0x44: RED}


def town(atari):
    img = dos.town_colours(atari)
    left, top, right, bottom = dos.corral(img)
    out = []
    for ypos, row in enumerate(img):
        out.append([CORRAL if col == 0x08 and left <= xpos <= right and top <= ypos <= bottom else TOWN_OF.get(col, SIGN)
                    for xpos, col in enumerate(row)])
    return out


def crest(img):
    """A mountain's lit edge: its pixels with none above."""
    return [[1 if value and (ypos == 0 or not img[ypos - 1][xpos]) else 0 for xpos, value in enumerate(row)]
            for ypos, row in enumerate(img)]


def corral_mule(atari):
    """The corral's M.U.L.E.: the town's characters $7B and $7C, 8 clocks x 8."""
    if not atari:
        return [row[:] for row in intv.from_art(intv.MULE_ART[0])][:8]
    chars = atari.main[0x1400:0x1800]
    out = []
    for ypos in range(8):
        left, right = chars[0x7B * 8 + ypos], chars[0x7C * 8 + ypos]
        out.append([1 if (value >> (6 - 2 * idx)) & 3 == 3 else 0 for value in (left, right) for idx in range(4)])
    return out


def c_array(name, vals, typ="uint8_t", per=16, fmt="0x%02X"):
    rows = ["    " + ",".join(fmt % value for value in vals[num:num + per]) + "," for num in range(0, len(vals), per)]
    return ["static const %s %s[%d] = {" % (typ, name, len(vals))] + rows + ["};"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--atr")
    parser.add_argument("out")
    args = parser.parse_args()
    atari = hgr.Atari(args.atr) if args.atr else None
    src = ["/* gsart.h -- GENERATED by tools/mkgfx_shr.py (%s). Do not edit or commit. */" %
           ("converted from the Atari disk" if atari else "STAND-IN art: no ATR given"), ""]
    for label, value in (("BG", GROUND), ("BLACK", BLACK), ("WHITE", WHITE), ("P0", P0), ("RIVER", RIVER), ("BED", BED),
                 ("ROCK", ROCK), ("CREST", CREST), ("CORRAL", CORRAL)):
        src.append("#define N_%s %d" % (label, value))
    src += c_array("n_of", C_OF)
    src += c_array("gs_font", [val for glyph in dos.font_dos() for val in glyph])

    parts = dos.plot_images(atari)
    for size in (1, 2, 3):
        parts["crest%d" % size] = crest(parts["mount%d" % size])
    order = ["border", "icon_house", "icon_food", "icon_energy", "icon_smithore", "icon_crystite",
             "icon_mule", "mount1", "mount2", "mount3", "store", "river", "crest1", "crest2", "crest3"]
    src.append("/* plot parts, 32 lines x 16 clocks (2 bytes, MSB left): " + " ".join(order) + " */")
    src += c_array("gs_parts", [val for label in order for row in parts[label] for val in dos.pack_bits(row, 2)])
    src += c_array("gs_dots", [value for item in dos.plot_dots() for value in item])
    shs = dos.shapes(atari)
    data, defs = [], []
    for shape in shs:
        wide = (shape.w + 7) // 8
        defs.append((len(data), wide, shape.w, shape.h))
        for frame in shape.frames:
            for row in frame:
                data += hgr.pack_row(list(row) + [0] * (wide * 8 - len(row)))
    src.append("/* sprites: 1 bit a clock, MSB left; offset, bytes a row, width, height */")
    src += c_array("gs_shapes", data)
    src += c_array("gs_shapedef", [value for item in defs for value in item], "uint16_t", 4, "%d")
    src += c_array("gs_pics", [value for _name, art in hgr.PICS for row in intv.from_art(art) for value in hgr.pack_row(row)])
    img = town(atari)
    src.append("/* the town: 144 lines x 96 clocks, a number a clock */")
    src += c_array("gs_town", [value for row in img for value in row], per=48, fmt="%d")
    src += c_array("gs_cmule", [value for row in corral_mule(atari) for value in hgr.pack_row(row)])
    for name, pal, lines in SETS:
        src += c_array("pal_" + name, [value for colours in pal() for value in colours], "uint16_t", 16, "0x%03X")
        src += c_array("lines_" + name, lines(), per=40, fmt="%d")
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    open(args.out, "w").write("\n".join(src) + "\n")
    print("%s: %s" % (args.out, "Atari graphics" if atari else "STAND-IN art"))


if __name__ == "__main__":
    main()
