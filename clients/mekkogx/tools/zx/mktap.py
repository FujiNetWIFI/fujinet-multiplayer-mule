#!/usr/bin/env python3
"""mktap.py -- M.U.L.E.'s ZX Spectrum tape (src/zxspectrum/mule.asm, bank.c):

  1. a BASIC loader: 10 CLEAR VAL "clear": LOAD ""CODE: RANDOMIZE USR VAL "start"
  2. the program: PROG.bin at START
  3. the blobs, each in 4K data blocks (the last padded): the overlays
     PROG_OV1.bin .. PROG_OV5.bin, the art PROG_ART.bin, the strings
     PROG_STR.bin. The program loads them itself (bank_init) and copies each
     block into its page of the FujiNet card's RAM; it knows how many blocks
     each has from the same sizes (z88dk's __OVn_size ...).

    mktap.py BINDIR PROG OUT.tap [--start 0x8000] [--clear 0x5FFF] [--name MULE]

It checks the map (src/zxspectrum/mule.asm): the program and its variables
must leave the stack STACK bytes under FDFCh, the low variables (BSSLO) end
under 8000h, every overlay fit the window, and the art and the strings two
pages (8K).
"""
import argparse
import os
import re
import sys

PAGE = 0x1000
STACK = 0x200                   # the stack's room at least (a game used ~210 bytes)
SP_TOP = 0xFDFC
BLOBS = ["OV1", "OV2", "OV3", "OV4", "OV5", "ART", "STR"]


def block(flag, data):
    body = bytes([flag]) + data
    check = 0
    for byte in body:
        check ^= byte
    return len(body + bytes([check])).to_bytes(2, "little") + body + bytes([check])


def header(kind, name, length, param1, param2):
    return bytes([kind]) + name.ljust(10)[:10].encode() + length.to_bytes(2, "little") \
        + param1.to_bytes(2, "little") + param2.to_bytes(2, "little")


def number(value):
    """A literal as BASIC keeps it: its digits, then 0E and the 5-byte small integer."""
    return str(value).encode() + bytes([0x0E, 0, 0]) + value.to_bytes(2, "little") + b"\0"


def loader(clear, start):
    clear_kw, load, quote, code_kw, rand, usr = 0xFD, 0xEF, 0x22, 0xAF, 0xF9, 0xC0
    line = bytes([clear_kw]) + number(clear) + b":" + bytes([load, quote, quote, code_kw]) \
        + b":" + bytes([rand, usr]) + number(start) + b"\r"
    return (10).to_bytes(2, "big") + len(line).to_bytes(2, "little") + line


def symbols(path):
    syms = {}
    for line in open(path):
        hit = re.match(r"^(\S+)\s+=\s+\$([0-9A-Fa-f]+)", line)
        if hit:
            syms.setdefault(hit.group(1), int(hit.group(2), 16))
    return syms


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bindir")
    parser.add_argument("prog")
    parser.add_argument("out")
    parser.add_argument("--start", type=lambda txt: int(txt, 0), default=0x8000)
    parser.add_argument("--clear", type=lambda txt: int(txt, 0), default=0x5FFF)
    parser.add_argument("--name", default="MULE")
    args = parser.parse_args()
    base = os.path.join(args.bindir, args.prog)
    code = open(base + ".bin", "rb").read()
    syms = symbols(base + ".map")
    win, win_size = syms["WIN_ORG"], syms["WIN_SIZE"]
    errors = []
    end = args.start + len(code)
    bss_end = syms.get("__BSS_END_tail", 0)
    if bss_end > SP_TOP - STACK:
        errors.append("the program and its variables (%04X-%04X) leave the stack %d bytes, under %d"
                      % (args.start, bss_end - 1, SP_TOP - bss_end, STACK))
    lo_end = syms.get("__BSSLO_tail", 0)
    if lo_end > args.start:
        errors.append("the low variables run to %04X, into the program at %04X" % (lo_end, args.start))
    blobs = []
    for name in BLOBS:
        path = "%s_%s.bin" % (base, name)
        data = open(path, "rb").read() if os.path.exists(path) else b""
        limit = win_size if name.startswith("OV") else 2 * PAGE
        if len(data) > limit:
            errors.append("%s is %d bytes, over %d" % (name, len(data), limit))
        size = syms.get("__%s_size" % name, len(data))
        if size != len(data):
            errors.append("%s: the map says %d bytes, the file has %d" % (name, size, len(data)))
        blobs.append((name, data))
    if errors:
        sys.exit("mktap.py: " + "; ".join(errors))

    prog = loader(args.clear, args.start)
    tap = block(0x00, header(0, args.name, len(prog), 10, len(prog)))
    tap += block(0xFF, prog)
    tap += block(0x00, header(3, args.name, len(code), args.start, 32768))
    tap += block(0xFF, code)
    nblocks = 0
    for name, data in blobs:
        for off in range(0, len(data), PAGE):
            part = data[off:off + PAGE]
            tap += block(0xFF, part + bytes(PAGE - len(part)))
            nblocks += 1
    open(args.out, "wb").write(tap)
    print("mktap.py: %s: program %04X-%04X, variables to %04X (stack %d bytes), low variables to %04X "
          "(%d to spare), %s, %d blocks of 4K"
          % (args.out, args.start, end - 1, bss_end, SP_TOP - bss_end, lo_end, args.start - lo_end,
             " ".join("%s %d" % (bname, len(bdata)) for bname, bdata in blobs), nblocks))


if __name__ == "__main__":
    main()
