#!/usr/bin/env python3
"""mklayout.py OUTDIR -- the Challenger 1P's two screen layouts as data.

The game is one program for both of the C1P's screens: the stock 24 x 24
(of the 600 board's 32 x 32) and the Series II's 48 x 12 (of its 64 x 16).
What differs is data, written here:

    OUTDIR/layout.h     the Layout struct (src/osic1p/gfx.c reads it)
    OUTDIR/lay24.bin    the 24 x 24's
    OUTDIR/lay48.bin    the 48 x 12's

src/osic1p/bank.c reads the one CONFIG's setting names off the disk into
LAYOUT ($0200, src/osic1p/mule.cfg) at the start.

A Layout holds, for each of gfx.c's screens (the text screens, the
auctions, the map, the town): how the Atari's coordinates (x in colour
clocks, y in lines) become a column and a row, and where each of the
game's 24 text rows goes. Then the map's plots, the town's picture and the
sprites' pictures, in the ROM's characters (chgsup2: the C1P can't define
its own).
"""
import os
import struct
import sys

# ---- the ROM's characters ---------------------------------------------------
G_SPACE = 0x20
G_TL, G_TR, G_BL, G_BR = 0xD2, 0xCF, 0xD1, 0xD0    # box corners
G_TOP, G_BOT, G_LEFT, G_RIGHT = 0x87, 0x80, 0x88, 0x8F
G_MULE = 0x00                   # the robot
G_HOUSE, G_BLDG = 0x0E, 0x0F
G_FOOD, G_ENERGY, G_ORE, G_CRYS = 0xE7, 0xE6, 0xB4, 0xE8   # as gfx.c's icon_g
G_MTN = 0x1D                    # ^^
G_RIVER = 0xB8                  # ripples
G_BALL = 0xE8
G_STAR = 0xE6
G_CHECK = 0xBB
G_BLOCK = 0xA1
G_SHIP_L, G_SHIP_R = 0xA7, 0xA5     # lower left / right quadrants
G_HALF_LO = 0x9A

# 630 colours (src/osic1p/osi.h)
CO_PLAIN, CO_RED, CO_GREEN, CO_YELLOW, CO_BLUE, CO_MAGENTA, CO_CYAN, CO_WHITE = 0, 2, 4, 6, 8, 10, 12, 14

# gfx.c's screens
LM_FULL, LM_AUCT, LM_MAP, LM_TOWN = range(4)
LM_COUNT = 4
HIDE = 0x7F                     # a text row not shown
X_DOUBLE = 0x80                       # trow's bit: the text's start scaled by 2, its middle kept

# gfx.h's shapes
SH_SPECIES, SH_FIGURE, SH_MULE, SH_WAMPUS, SH_CURSOR, SH_NOSE, SH_HULL_TOP, SH_HULL_BOT, \
    SH_DOCK, SH_PEST, SH_CLOUD, SH_BOLT, SH_SPARK, SH_METEOR = range(14)
SH_COUNT = 14

MAX_ROWS = 24
TOWN_BYTES = 480                # the town's picture, run-length coded
ART_BYTES = 120
PLOT_CELLS = 10


def mode(x_start, x_mul, col_base, y_start, y_mul, row_base, follow, trow, tcol):
    assert len(trow) == MAX_ROWS and len(tcol) == MAX_ROWS
    return {"x0": x_start, "xm": x_mul, "c0": col_base, "y0": y_start, "ym": y_mul,
            "r0": row_base, "follow": follow, "trow": trow, "tcol": tcol}


def to_col(screen, xpos):
    return screen["c0"] + (((xpos - screen["x0"]) * screen["xm"]) >> 8)


def to_row(screen, ypos):
    return screen["r0"] + (((ypos - screen["y0"]) * screen["ym"]) >> 8)


# ---- the town's picture (the Atari's, from its screen) ----------------------
# x colour clocks, y lines: each building's box, its door's middle (x) on the
# street side, its label and its picture, its colour on the 630
OUTFITTERS = [  # crystite, smithore, energy, food (left to right)
    (36, 52, "CRYSTITE", "CRYST", G_CRYS, CO_GREEN),
    (60, 76, "SMITHORE", "SMITH", G_ORE, CO_GREEN),
    (84, 100, "ENERGY", "ENERGY", G_ENERGY, CO_YELLOW),
    (108, 124, "FOOD", "FOOD", G_FOOD, CO_YELLOW),
]
OUT_Y = (23, 55)
LOWER = [       # assay, land, pub, corral (door: develop.c's door_lo - 4)
    (36, 52, 87, 143, 44, "ASSAY", "ASSAY", CO_GREEN),
    (56, 72, 87, 136, 64, "LAND", "LAND", CO_GREEN),
    (76, 92, 87, 127, 84, "PUB", "PUB", CO_RED),
    (100, 124, 87, 159, 104, "CORRAL", "MULES", CO_PLAIN),
]


def town(screen, width, height):
    """The picture, width x height cells from the town's (0, 0); and its colours as
    rectangles (col_lo, row_lo, col_hi, row_hi, colour)."""
    cells = [[G_SPACE] * width for line in range(height)]
    rects = []
    r_base = to_row(screen, 16)

    def put(col, row, glyph):
        if 0 <= col < width and 0 <= row - r_base < height:
            cells[row - r_base][col] = glyph

    def box(col_lo, row_lo, col_hi, row_hi, door_top, door_c):
        for col in range(col_lo, col_hi + 1):
            put(col, row_lo, G_TOP)
            put(col, row_hi, G_BOT)
        for row in range(row_lo, row_hi + 1):
            put(col_lo, row, G_LEFT)
            put(col_hi, row, G_RIGHT)
        put(col_lo, row_lo, G_TL)
        put(col_hi, row_lo, G_TR)
        put(col_lo, row_hi, G_BL)
        put(col_hi, row_hi, G_BR)
        put(door_c, row_lo if door_top else row_hi, G_SPACE)

    def label(col_lo, col_hi, row, text):
        length = len(text)
        put_at = col_lo + (col_hi - col_lo + 1 - length) // 2
        for index, char in enumerate(text):
            put(put_at + index, row, ord(char))

    for x_from, x_to, name, short, pic, colour in OUTFITTERS:
        col_lo, col_hi = to_col(screen, x_from), to_col(screen, x_to)
        row_lo, row_hi = to_row(screen, OUT_Y[0]), to_row(screen, OUT_Y[1])
        door = to_col(screen, (x_from + x_to) // 2)
        box(col_lo, row_lo, col_hi, row_hi, False, door)
        room = col_hi - col_lo - 1
        text = name if room >= len(name) else short if room >= len(short) else name[0]
        if row_hi - row_lo >= 3:
            label(col_lo + 1, col_hi - 1, row_lo + 1, chr(pic))
            label(col_lo + 1, col_hi - 1, row_lo + 2, text)
        else:
            label(col_lo + 1, col_hi - 1, row_lo + 1, text)
        rects.append((col_lo, row_lo, col_hi, row_hi, colour))
    for x_from, x_to, y_from, y_to, door_x, name, short, colour in LOWER:
        col_lo, col_hi = to_col(screen, x_from), to_col(screen, x_to)
        row_lo, row_hi = to_row(screen, y_from), to_row(screen, y_to)
        door = to_col(screen, door_x)
        box(col_lo, row_lo, col_hi, row_hi, True, door)
        text = name if col_hi - col_lo - 1 >= len(name) else short
        if name == "CORRAL":
            label(col_lo + 1, col_hi - 1, row_hi - 1, text)
            for row in range(row_lo + 1, row_hi - 1):
                for col in range(col_lo + 1, col_hi, 2):
                    if row % 2 == 0:
                        put(col, row, G_MULE)
        elif row_hi - row_lo - 1 >= len(text) and col_hi - col_lo < len(text) + 2:
            for index, char in enumerate(text):       # down its middle
                put((col_lo + col_hi) // 2, row_lo + 1 + index, ord(char))
        else:
            label(col_lo + 1, col_hi - 1, (row_lo + row_hi) // 2, text)
        rects.append((col_lo, row_lo, col_hi, row_hi, colour))
    return cells, rects


def rle(cells):
    """A byte from 80h up repeats the next (count & 7Fh); a row ends at FFh.
    (Glyphs from 80h up go as repeats of one.)"""
    out = []
    for row in cells:
        start = 0
        while start < len(row):
            end = start
            while end < len(row) and row[end] == row[start] and end - start < 0x7E:
                end += 1
            run = end - start
            if run > 1 or row[start] >= 0x80:
                out += [0x80 | run, row[start]]
            else:
                out.append(row[start])
            start = end
        out.append(0xFF)
    return out


# ---- the layouts --------------------------------------------------------------
def same_rows():
    return list(range(MAX_ROWS)), [0] * MAX_ROWS


def layout24():
    trow, tcol = same_rows()
    full = mode(0, 38, 0, 0, 32, 0, 1, trow, tcol)
    auct = mode(0, 38, 0, 0, 32, 0, 0, trow, tcol)
    map_mode = mode(8, 32, 3, 16, 24, 4, 0, trow, tcol)      # plots 2 x 3 at 3 + 2c, 4 + 3r
    # the town: the Atari's 96 x 144 at columns 0-21, rows 1-18; its corral's
    # count (text row 13, column 16) inside the corral
    ttrow, ttcol = same_rows()
    town_mode = mode(32, 59, 0, 16, 32, 1, 0, ttrow, ttcol)
    plot = dict(w=2, h=3, owner=0, icon=1, dots=5, mtn=[2, 3, 4], river=[1, 3, 5])
    store = [G_TL, G_TR, G_HOUSE, G_BLDG, G_BL, G_BR]
    cursor = [G_TL, G_TR, G_LEFT, G_RIGHT, G_BL, G_BR]
    art = dict(
        ship=(3, 1, [G_SHIP_R, G_BLOCK, G_SHIP_L]),
        pirate=(3, 1, [G_SHIP_R, 0xBC, G_SHIP_L]),
        nose=(1, 1, [0x9D]),
        dock=[(3, 1, [G_SHIP_R, G_BLOCK, G_SHIP_L]), (2, 1, [G_BLOCK, G_BLOCK]),
              (1, 1, [G_BLOCK]), (1, 1, [G_HALF_LO])],
        cloud=(2, 1, [G_CHECK, G_CHECK]),
    )
    return {"id": 24, "cols": 24, "rows": 24, "vfirst": 0xD085, "stride": 32, "vctrl": 0,
            "modes": [full, auct, map_mode, town_mode], "plot": plot, "store": store, "cursor": cursor,
            "town_w": 22, "town_h": 18, "art": art}


def layout48():
    # text screens folded: the 24-column rows in pairs, side by side
    frow = [row >> 1 for row in range(MAX_ROWS)]
    fcol = [(row & 1) * 24 for row in range(MAX_ROWS)]
    full = mode(0, 38, 0, 0, 32, 0, 1, frow, fcol)
    # the auction: the title (rows 0, 1) on row 0, the field (lines 16-143)
    # on rows 1-8, the labels, money, units and message on rows 9-11
    arow = [0, 0] + [min(8, max(1, row >> 1)) for row in range(2, 18)] + [9, 9, 10, 10, 11, 11]
    acol = [0, 24] + [0] * 16 + [0, 0, 0, 0, 0, 24]
    arow = arow[:2] + [value | X_DOUBLE for value in arow[2:22]] + arow[22:]
    auct = mode(0, 77, 0, 16, 16, 1, 0, arow, acol)
    # the map: plots 5 x 2 at 1 + 5c, 1 + 2r; the title on row 0, the
    # message on row 11
    mrow = [0 | X_DOUBLE, 0 | X_DOUBLE] + [HIDE] * 18 + [10, 10, 11, 11]
    mcol = [0, 0] + [0] * 18 + [0, 24, 0, 24]
    map_mode = mode(8, 80, 1, 16, 16, 1, 0, mrow, mcol)
    # the town: the Atari's 96 x 144 at columns 0-42, rows 1-9
    # (the corral's count, text row 13, and price, row 19, inside it)
    trow = [0 | X_DOUBLE, 0 | X_DOUBLE] + [HIDE] * 11 + [7] + [HIDE] * 5 + [7, 10, 10, 11, 11]
    tcol = [0, 0] + [0] * 11 + [22] + [0] * 5 + [17, 0, 24, 0, 24]
    town_mode = mode(32, 115, 0, 16, 16, 1, 0, trow, tcol)
    plot = dict(w=5, h=2, owner=0, icon=1, dots=9, mtn=[3, 4, 8], river=[2, 7])
    store = [G_TL, G_TOP, G_HOUSE, G_TOP, G_TR, G_BL, G_BLDG, G_BOT, G_BLDG, G_BR]
    cursor = [G_TL, G_SPACE, G_SPACE, G_SPACE, G_TR, G_BL, G_SPACE, G_SPACE, G_SPACE, G_BR]
    art = dict(
        ship=(4, 1, [G_SHIP_R, G_BLOCK, G_BLOCK, G_SHIP_L]),
        pirate=(4, 1, [G_SHIP_R, 0xBC, 0xBC, G_SHIP_L]),
        nose=(1, 1, [0x9D]),
        dock=[(4, 1, [G_SHIP_R, G_BLOCK, G_BLOCK, G_SHIP_L]), (3, 1, [G_BLOCK, G_BLOCK, G_BLOCK]),
              (2, 1, [G_BLOCK, G_BLOCK]), (1, 1, [G_HALF_LO])],
        cloud=(3, 1, [G_CHECK, G_CHECK, G_CHECK]),
    )
    return {"id": 48, "cols": 48, "rows": 12, "vfirst": 0xD08B, "stride": 64, "vctrl": 1,
            "modes": [full, auct, map_mode, town_mode], "plot": plot, "store": store, "cursor": cursor,
            "town_w": 43, "town_h": 9, "art": art}


# ---- the struct ---------------------------------------------------------------
FIELDS = [
    # name, C type, count (1: a scalar)
    ("id", "uint8_t", 1),
    ("cols", "uint8_t", 1),
    ("rows", "uint8_t", 1),
    ("vctrl", "uint8_t", 1),
    ("row_lo", "uint8_t", MAX_ROWS),
    ("row_hi", "uint8_t", MAX_ROWS),
    ("x0", "uint8_t", LM_COUNT),
    ("xm", "uint8_t", LM_COUNT),
    ("c0", "uint8_t", LM_COUNT),
    ("y0", "uint8_t", LM_COUNT),
    ("ym", "uint8_t", LM_COUNT),
    ("r0", "uint8_t", LM_COUNT),
    ("follow", "uint8_t", LM_COUNT),
    ("trow", "uint8_t", LM_COUNT * MAX_ROWS),
    ("tcol", "int8_t", LM_COUNT * MAX_ROWS),
    ("row_top", "uint8_t", LM_COUNT * MAX_ROWS),
    ("etab", "uint8_t", LM_COUNT * 8),
    ("plot_w", "uint8_t", 1),
    ("plot_h", "uint8_t", 1),
    ("plot_c", "uint8_t", 9),
    ("plot_r", "uint8_t", 5),
    ("pt_owner", "uint8_t", 1),
    ("pt_icon", "uint8_t", 1),
    ("pt_dots", "uint8_t", 1),
    ("pt_mtn", "uint8_t", 3),
    ("pt_river", "uint8_t", 4),
    ("store", "uint8_t", PLOT_CELLS),
    ("cursor", "uint8_t", PLOT_CELLS),
    ("town_c0", "uint8_t", 1),
    ("town_r0", "uint8_t", 1),
    ("town_w", "uint8_t", 1),
    ("town_h", "uint8_t", 1),
    ("town_rects", "uint8_t", 9 * 5),
    ("town", "uint8_t", TOWN_BYTES),
    ("art_at", "uint8_t", SH_COUNT * 4),
    ("art", "uint8_t", ART_BYTES),
]


def field_bytes(name, ctype, count, value):
    if count == 1:
        value = [value]
    value = list(value)
    if len(value) > count:
        sys.exit("mklayout: %s has %d bytes, room for %d" % (name, len(value), count))
    value += [0] * (count - len(value))
    fmt = "b" if ctype == "int8_t" else "B"
    return struct.pack("<%d%s" % (count, fmt), *value)


def build(lay):
    values = {}
    values["id"], values["cols"], values["rows"], values["vctrl"] = lay["id"], lay["cols"], lay["rows"], lay["vctrl"]
    addrs = [lay["vfirst"] + lay["stride"] * row for row in range(lay["rows"])]
    values["row_lo"] = [addr & 0xFF for addr in addrs]
    values["row_hi"] = [addr >> 8 for addr in addrs]
    for key in ("x0", "xm", "c0", "y0", "ym", "r0", "follow"):
        values[key] = [screen[key] for screen in lay["modes"]]
    # each row's top line, and each eighth's line from it, by screen
    values["row_top"], values["etab"] = [], []
    for screen in lay["modes"]:
        step = 256.0 / screen["ym"]
        for row in range(MAX_ROWS):
            top = screen["y0"] + (row - screen["r0"]) * step
            values["row_top"].append(max(0, min(255, int(round(top)))))
        values["etab"] += [int(round(eighth * step / 8)) for eighth in range(8)]
    values["trow"] = sum((screen["trow"] for screen in lay["modes"]), [])
    values["tcol"] = sum((screen["tcol"] for screen in lay["modes"]), [])
    plots = lay["plot"]
    map_mode = lay["modes"][LM_MAP]
    values["plot_w"], values["plot_h"] = plots["w"], plots["h"]
    values["plot_c"] = [to_col(map_mode, 8 + 16 * col) for col in range(9)]
    values["plot_r"] = [to_row(map_mode, 16 + 32 * row) for row in range(5)]
    for col in range(9):
        assert values["plot_c"][col] == values["plot_c"][0] + col * plots["w"], (lay["id"], values["plot_c"])
    for row in range(5):
        assert values["plot_r"][row] == values["plot_r"][0] + row * plots["h"], (lay["id"], values["plot_r"])
    values["pt_owner"], values["pt_icon"], values["pt_dots"] = plots["owner"], plots["icon"], plots["dots"]
    values["pt_mtn"] = plots["mtn"]
    values["pt_river"] = plots["river"] + [255] * (4 - len(plots["river"]))
    values["store"], values["cursor"] = lay["store"], lay["cursor"]
    town_mode = lay["modes"][LM_TOWN]
    values["town_c0"], values["town_r0"] = to_col(town_mode, 32), to_row(town_mode, 16)
    values["town_w"], values["town_h"] = lay["town_w"], lay["town_h"]
    cells, rects = town(town_mode, lay["town_w"], lay["town_h"])
    values["town_rects"] = sum((list(row) for row in rects), [])
    values["town"] = rle(cells)
    # the sprites' pictures: w, step, cells (0 see through); art_at[shape * 4 +
    # frame] the offset of one (255: drawn by gfx.col itself: the players)
    art = lay["art"]
    blob, offsets = [], [255] * (SH_COUNT * 4)

    def add(shape):
        width, height, cells = shape
        off = len(blob)
        blob.extend([width, height] + cells)
        return off
    one = lambda glyph: (1, 1, [glyph])
    for frame in range(4):
        offsets[SH_MULE * 4 + frame] = add(one(G_MULE)) if frame == 0 else offsets[SH_MULE * 4]
        offsets[SH_WAMPUS * 4 + frame] = add(one(G_STAR)) if frame == 0 else offsets[SH_WAMPUS * 4]
        offsets[SH_CURSOR * 4 + frame] = add((plots["w"], plots["h"], lay["cursor"])) if frame == 0 else offsets[SH_CURSOR * 4]
        offsets[SH_NOSE * 4 + frame] = add(art["nose"]) if frame == 0 else offsets[SH_NOSE * 4]
        offsets[SH_DOCK * 4 + frame] = add(art["dock"][frame])
        offsets[SH_CLOUD * 4 + frame] = add(art["cloud"]) if frame == 0 else offsets[SH_CLOUD * 4]
        offsets[SH_BOLT * 4 + frame] = add(one(0xBD)) if frame == 0 else offsets[SH_BOLT * 4]
        offsets[SH_SPARK * 4 + frame] = add(one(0x2B)) if frame == 0 else offsets[SH_SPARK * 4]
        offsets[SH_METEOR * 4 + frame] = add(one(G_BALL)) if frame == 0 else offsets[SH_METEOR * 4]
    offsets[SH_HULL_TOP * 4 + 0] = offsets[SH_HULL_TOP * 4 + 2] = add(art["ship"])
    offsets[SH_HULL_TOP * 4 + 1] = offsets[SH_HULL_TOP * 4 + 3] = add(art["pirate"])
    pest0, pest1 = add(one(0xBC)), add(one(0x2B))
    for frame in range(4):
        offsets[SH_PEST * 4 + frame] = pest1 if frame & 1 else pest0
    values["art_at"], values["art"] = offsets, blob
    out = b""
    for name, ctype, count in FIELDS:
        out += field_bytes(name, ctype, count, values.get(name, 0))
    return out


def header(size):
    lines = ["/* GENERATED by tools/osi/mklayout.py: the screen layout's data",
             " * (lay24.bin, lay48.bin), read into LAYOUT at the start. */",
             "#ifndef LAYOUT_H", "#define LAYOUT_H", "", "#include <stdint.h>", "",
             "#define LM_FULL %d" % LM_FULL, "#define LM_AUCT %d" % LM_AUCT,
             "#define LM_MAP %d" % LM_MAP, "#define LM_TOWN %d" % LM_TOWN,
             "#define LM_COUNT %d" % LM_COUNT,
             "#define LAY_HIDE 0x%02X" % HIDE, "#define LAY_X2 0x%02X" % X_DOUBLE,
             "#define LAY_ROWS %d" % MAX_ROWS, "#define LAY_PLOT_CELLS %d" % PLOT_CELLS,
             "#define LAY_SIZE %d" % size, "", "typedef struct {"]
    for name, ctype, count in FIELDS:
        lines.append("    %s %s%s;" % (ctype, name, "" if count == 1 else "[%d]" % count))
    lines += ["} Layout;", "", "extern Layout lay;", "", "#endif", ""]
    return "\n".join(lines)


def asm_include(size):
    """The fields' offsets for src/osic1p/gfxa.s."""
    lines = ["; GENERATED by tools/osi/mklayout.py: Layout's fields (layout.h)",
             "LM_FULL = %d" % LM_FULL, "LM_AUCT = %d" % LM_AUCT, "LM_MAP = %d" % LM_MAP,
             "LM_TOWN = %d" % LM_TOWN, "LAY_HIDE = $%02X" % HIDE, "LAY_X2 = $%02X" % X_DOUBLE,
             "LAY_ROWS = %d" % MAX_ROWS, "LAY_SIZE = %d" % size]
    offset = 0
    for name, ctype, count in FIELDS:
        lines.append("LF_%s = %d" % (name.upper(), offset))
        offset += count
    return "\n".join(lines) + "\n"


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    blobs = {24: build(layout24()), 48: build(layout48())}
    assert len(blobs[24]) == len(blobs[48])
    for key, data in blobs.items():
        open(os.path.join(out, "lay%d.bin" % key), "wb").write(data)
    new = header(len(blobs[24]))
    for name, text in (("layout.h", new), ("layout.inc", asm_include(len(blobs[24])))):
        path = os.path.join(out, name)
        if not os.path.exists(path) or open(path).read() != text:
            open(path, "w").write(text)
    print("mklayout: %d bytes a layout" % len(blobs[24]))


if __name__ == "__main__":
    main()
