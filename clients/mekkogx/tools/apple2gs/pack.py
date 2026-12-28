#!/usr/bin/env python3
"""pack.py -- MULEGS, the IIgs's program, from the link's files (src/apple2gs/
mulegs.cfg), each piece packed with ZX0 (z88dk's zx0, version 1's format):

    tools/apple2gs/pack.py OUT LINK

LINK is the link's own file, the program; LINK.art, LINK.eng and LINK.1, .4,
.5 are beside it. OUT is five words, how long each packed piece is, then the
pieces: the art (for bank 1's $0800), the engine ($A000), the auctions' and
the turn's overlays (the language card at $D000), the boot's (its other 4K),
the program (bank 0's $0803). The loader (tools/a2loader/loader.s) unpacks
them.
"""
import os
import shutil
import subprocess
import sys

ZX0 = ["z88dk-zx0"] if shutil.which("z88dk-zx0") else ["defoogi", "z88dk-zx0"]
ROOM = 0xBE00 - 0x4000          # what the loader reads a piece into
OVL5AT = 0xE940 - 0xD000        # (mulegs.cfg's __OVL5AT__)


def unzx0(data):
    """what the loader does, to check a piece"""
    out, pos, bits, left, last = bytearray(), 0, 0, 0, 1
    back = [None]

    def byte():
        nonlocal pos
        pos += 1
        return data[pos - 1]

    def bit():
        nonlocal bits, left
        if back[0] is not None:
            val, back[0] = back[0], None
            return val
        if not left:
            bits, left = byte(), 8
        left -= 1
        return bits >> left & 1

    def gamma():
        val = 1
        while not bit():
            val = val << 1 | bit()
        return val

    def copy(count):
        for _count in range(count):
            out.append(out[-last])
    literal = True
    while True:
        if literal:
            for _count in range(gamma()):
                out.append(byte())
            if not bit():
                copy(gamma())
                literal = not bit()
                if literal:
                    continue
        high = gamma()
        if high == 256:
            return bytes(out), pos
        low = byte()
        last = high * 128 - (low >> 1)
        back[0] = low & 1
        copy(gamma() + 1)
        literal = not bit()


def main():
    out, link = sys.argv[1:3]

    def part(end):
        with open(link + end, "rb") as file:
            return file.read()
    auction, turn = part(".4"), part(".5")
    if len(auction) > OVL5AT or OVL5AT + len(turn) > 0x3000 or len(part(".1")) > 0x1000:
        raise SystemExit("pack: the overlays do not fit the language card")
    card = auction.ljust(OVL5AT, b"\0") + turn
    head, body = b"", b""
    for name, raw in (("art", part(".art")), ("engine", part(".eng")), ("auctions, turn", card),
                      ("boot", part(".1")), ("program", part(""))):
        with open(out + ".raw", "wb") as file:
            file.write(raw)
        subprocess.run(ZX0 + ["-f", out + ".raw", out + ".zx0"], check=True, stdout=subprocess.DEVNULL)
        with open(out + ".zx0", "rb") as file:
            data = file.read()
        os.remove(out + ".raw")
        os.remove(out + ".zx0")
        if unzx0(data) != (raw, len(data)):
            raise SystemExit("pack: %s does not unpack" % name)
        if len(data) > ROOM:
            raise SystemExit("pack: %s is %d bytes, the loader has room for %d" % (name, len(data), ROOM))
        print("  %s: %d bytes, %d packed" % (name, len(raw), len(data)))
        head += len(data).to_bytes(2, "little")
        body += data
    with open(out, "wb") as dest:
        dest.write(head + body)
    print("  %s: %d bytes" % (out, len(head + body)))


if __name__ == "__main__":
    main()
