#!/usr/bin/env python3
"""mkicon.py ART OUT -- the Finder's icon file (type ICN, $CA; Apple's File
Type Note $CA) for the Apple II's disk, from the pictures in ART
(gfx/finder-icon.txt): the large icon, then the small one, each a line
"big" or "small" and its rows. A digit is a colour, a dot is outside the
mask. With --png OUT.png instead of OUT: how the Finder shows them (its
640-dot colours; Pillow). The file has one icon, for MULE.SYSTEM of type SYS."""
import struct
import sys

NAME = b"MULE.SYSTEM"
SYS = 0xFF


def pictures(text):
    pics, rows = {}, None
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line in ("big", "small"):
            rows = pics[line] = []
        else:
            rows.append(line)
    return pics


def image(rows):
    width = len(rows[0])
    if width % 2 or any(len(row) != width for row in rows):
        sys.exit("mkicon: rows of one even width, please")
    colour = bytes.fromhex("".join(rows).replace(".", "0"))
    mask = bytes.fromhex("".join("0" if dot == "." else "f" for row in rows for dot in row))
    return struct.pack("<4H", 0x8000, len(colour), len(rows), width) + colour + mask


def pstring(string, size):
    return (bytes([len(string)]) + string).ljust(size, b"\0")


def png(pics, out):
    from PIL import Image
    left = [(0, 0, 0), (221, 0, 0), (0, 221, 0), (255, 255, 255)]
    right = [(0, 0, 0), (0, 0, 255), (255, 255, 0), (255, 255, 255)]
    img = Image.new("RGB", (480, 200), (255, 255, 255))
    for left0, name, zoom in ((16, "big", 6), (180, "big", 2), (260, "small", 6), (400, "small", 2)):
        for ypos, row in enumerate(pics[name]):
            for xpos, dot in enumerate(row):
                if dot != ".":
                    val = int(dot, 16)
                    img.paste(left[val >> 2], (left0 + xpos * zoom, 16 + ypos * zoom, left0 + xpos * zoom + zoom // 2, 16 + ypos * zoom + zoom))
                    img.paste(right[val & 3], (left0 + xpos * zoom + zoom // 2, 16 + ypos * zoom, left0 + xpos * zoom + zoom, 16 + ypos * zoom + zoom))
    img.resize((960, 400), Image.NEAREST).save(out)


def main():
    pics = pictures(open(sys.argv[1]).read())
    if sys.argv[2] == "--png":
        return png(pics, sys.argv[3])
    entry = (pstring(b"", 64)               # no application behind it: it is one
             + pstring(NAME, 16)
             + struct.pack("<2H", SYS, 0)   # the type, and any aux type
             + image(pics["big"]) + image(pics["small"]))
    head = struct.pack("<LHL", 0, 1, 0) + bytes(16)
    with open(sys.argv[2], "wb") as target:
        target.write(head + struct.pack("<H", len(entry) + 2) + entry + bytes(2))


main()
