#!/usr/bin/env python3
"""mkdisk.py -- M.U.L.E.'s .65d disk for the Challenger 1P.

    mkdisk.py --boot BOOT.BIN --program MULE.BIN --map MULE.MAP
              --layouts LAY24.BIN LAY48.BIN -o OUT.65d

Track 0 is BOOT.BIN (tools/osi/boot.s, which the ROM loads at $0E00); the
program follows from track 1, then each of what it reads itself
(src/osic1p/bank.c), on whole tracks: the two screen layouts, then the
phases' overlays MULE.BIN.1 to .5. Each track is an OS-65D sector of up to
8 pages, so osiemu boots the disk too. The loader's "FN65" block gets the
program's place (both of its layouts' blocks the same: the program is one);
the program's "MOVL" table each item's first track and its pages.

A .65d holds the bytes the 610's ACIA reads of each track, 2304 to a track,
from the index on, with no gaps (pico/osic1p/tools/mk65d.py in
fujinet-firmware).
"""
import argparse
import re
import sys

TRACK = 2304
PAGE = 256
SECTOR_PAGES = 7                # (one turn of the disk a track: 8 end too late to step
                                # before the next index, and cost two)
BOOT_AT = 0x0E00
LOAD_AT = 0x1000
MAX_TRACKS = 40


def bcd(value):
    return (value // 10) << 4 | value % 10


def sector_track(track, data):
    """An OS-65D track: header, then sector 1 holding data (whole pages)."""
    pages = len(data) // PAGE
    body = bytes([0x43, 0x57, bcd(track), 0x58, 0x76, 0x01, pages]) + data + b"\x47\x53"
    return body + bytes(TRACK - len(body))


def pad(data):
    pages = (len(data) + PAGE - 1) // PAGE
    return data + bytes(pages * PAGE - len(data)), pages


def symbol(mapfile, name):
    for line in open(mapfile):
        for sym, addr in re.findall(r"(\S+)\s+([0-9A-F]{6})\s+[A-Z]+", line):
            if sym == name:
                return int(addr, 16)
    sys.exit("mkdisk: no %s in %s" % (name, mapfile))


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--boot", required=True)
    parser.add_argument("--program", required=True)
    parser.add_argument("--map", required=True)
    parser.add_argument("--layouts", nargs=2, required=True)
    parser.add_argument("-o", dest="out", required=True)
    args = parser.parse_args()

    program, prog_pages = pad(open(args.program, "rb").read())
    program = bytearray(program)
    if LOAD_AT + prog_pages * PAGE > symbol(args.map, "__OVL1_START__"):
        sys.exit("mkdisk: the program runs into the overlay window")
    items = [open(layout, "rb").read() for layout in args.layouts]
    for part in range(1, 6):
        items.append(open("%s.%d" % (args.program, part), "rb").read())

    tracks = []                         # from track 1

    def put(data):
        first = len(tracks) + 1
        data, pages = pad(data)
        for start in range(0, len(data), SECTOR_PAGES * PAGE):
            tracks.append(data[start:start + SECTOR_PAGES * PAGE])
        return first, pages

    prog_track, prog_len = put(bytes(program))         # (its table is filled in below)
    table = program.find(b"MOVL")
    if table < 0:
        sys.exit("mkdisk: the program has no MOVL table")
    pos = table + 4
    for data in items:
        first, pages = put(data)
        if not data:
            first = pages = 0
        program[pos:pos + 2] = bytes([first, pages])
        pos += 2
    # the program again, with its table
    for index, start in enumerate(range(0, len(program), SECTOR_PAGES * PAGE)):
        tracks[prog_track - 1 + index] = bytes(program[start:start + SECTOR_PAGES * PAGE])

    loader = bytearray(open(args.boot, "rb").read())
    info = loader.find(b"FN65")
    if info < 0:
        sys.exit("mkdisk: the loader has no FN65 block")
    pos = info + 4
    for copy in range(2):
        loader[pos:pos + 2] = LOAD_AT.to_bytes(2, "little")
        loader[pos + 2:pos + 4] = LOAD_AT.to_bytes(2, "little")
        loader[pos + 4] = prog_pages
        loader[pos + 5] = prog_track
        pos += 6

    boot_pages = (len(loader) + PAGE - 1) // PAGE
    track0 = bytes([BOOT_AT >> 8, BOOT_AT & 0xFF, boot_pages]) + bytes(loader)
    image = track0 + bytes(TRACK - len(track0))
    for number, data in enumerate(tracks, start=1):
        image += sector_track(number, data)
    count = len(image) // TRACK
    if count > MAX_TRACKS:
        sys.exit("mkdisk: %d tracks, a disk has %d" % (count, MAX_TRACKS))
    open(args.out, "wb").write(image)
    print("mkdisk: %s: %d tracks; program %d pages, overlays %s" % (
        args.out, count, prog_pages, " ".join("%d" % ((len(d) + 255) // 256) for d in items[2:])))


if __name__ == "__main__":
    main()
