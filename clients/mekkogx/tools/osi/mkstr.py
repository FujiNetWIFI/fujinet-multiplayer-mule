#!/usr/bin/env python3
"""mkstr.py [--no-pevents] STRINGS.I OUT.C -- src/strings.c packed, for the
Challenger 1P (--no-pevents: the player events' texts left out, for an
AUTOPLAY build).

STRINGS.I is src/strings.c through the C preprocessor with the build's flags
(the key names in it are macros). Its tables (titles, msgs, words, goods,
species, pevents, ratings) are packed here by byte pairs: a byte from 80h up
stands for a pair of bytes, either of which may be a pair again, so the 4K
of text costs about 2.3K with its 128 pairs. OUT.C has the same str_*()
functions as strings.c, which unpack into one of two buffers as strings.c's
far_str copies (two strings can be in use at once).
"""
import collections
import re
import sys

TABLES = ["titles", "msgs", "words", "goods", "species", "pevents", "ratings"]
# tables only one phase's code reads: in that phase's overlay (develop.c's
# player events, status.c's ratings), the rest resident
OVERLAY = {"pevents": "OVERLAY5", "ratings": "OVERLAY2"}
MAX_LEN = 127                   # strings.c's buffers keep 127


def literal(text):
    """The bytes of a C string literal's inside."""
    out = bytearray()
    pos = 0
    while pos < len(text):
        char = text[pos]
        if char == "\\":
            pos += 1
            esc = text[pos]
            if esc == "x":
                digits = re.match(r"[0-9a-fA-F]+", text[pos + 1:])
                out.append(int(digits.group(0), 16))
                pos += len(digits.group(0))
            else:
                out += {"n": b"\n", "r": b"\r", "t": b"\t", "\\": b"\\",
                        '"': b'"', "'": b"'", "0": b"\0"}[esc]
        else:
            out += char.encode("latin-1")
        pos += 1
    return bytes(out)


def tables(source):
    found = {}
    for name in TABLES:
        hit = re.search(r"\b%s\s*\[\s*\]\s*=\s*\{(.*?)\}\s*;" % name, source, re.S)
        if not hit:
            sys.exit("mkstr: no table %s" % name)
        body = hit.group(1)
        items = []
        # entries split at commas outside literals; adjacent literals join
        for entry in re.findall(r'((?:\s*"(?:[^"\\]|\\.)*")+)\s*(?:,|$)', body):
            parts = re.findall(r'"((?:[^"\\]|\\.)*)"', entry)
            items.append(b"".join(literal(part) for part in parts))
        found[name] = items
    return found


def pack(strings):
    data = [list(string) for string in strings]
    pairs = []
    for code in range(0x80, 0x100):
        count = collections.Counter()
        for seq in data:
            for left, right in zip(seq, seq[1:]):
                count[(left, right)] += 1
        if not count:
            break
        (left, right), best = count.most_common(1)[0]
        if best < 3:
            break
        pairs.append((left, right))
        for index, seq in enumerate(data):
            out = []
            pos = 0
            while pos < len(seq):
                if pos + 1 < len(seq) and seq[pos] == left and seq[pos + 1] == right:
                    out.append(code)
                    pos += 2
                else:
                    out.append(seq[pos])
                    pos += 1
            data[index] = out
    return pairs, data


def expand(code, pairs):
    if code < 0x80:
        return bytes([code])
    left, right = pairs[code - 0x80]
    return expand(left, pairs) + expand(right, pairs)


def cbytes(values, per=16):
    values = list(values)
    lines = []
    for start in range(0, len(values), per):
        lines.append("    " + ", ".join("%d" % value for value in values[start:start + per]) + ",")
    return "\n".join(lines)


def main():
    args = sys.argv[1:]
    no_pevents = "--no-pevents" in args          # (an AUTOPLAY build's: no room)
    args = [arg for arg in args if arg != "--no-pevents"]
    source = open(args[0], encoding="latin-1").read()
    found = tables(source)
    if no_pevents:
        found["pevents"] = [b""] * len(found["pevents"])
    strings, base = [], {}
    for name in TABLES:
        base[name] = len(strings)
        for string in found[name]:
            if any(byte >= 0x80 or byte == 0 for byte in string):
                sys.exit("mkstr: a byte this packing can't hold in %r" % string)
            strings.append(string[:MAX_LEN])
    pairs, packed = pack(strings)
    for string, codes in zip(strings, packed):
        assert b"".join(expand(byte, pairs) for byte in codes) == string

    def depth(code):
        if code < 0x80:
            return 0
        left, right = pairs[code - 0x80]
        return max(1 + depth(left), depth(right))
    if max(depth(byte) for codes in packed for byte in codes) >= 24:
        sys.exit("mkstr: pairs nest deeper than unpack's stack")
    # each string in its blob: the resident one, or its overlay's
    blobs = collections.OrderedDict([("RODATA", [])])
    where = []
    for name in TABLES:
        seg = OVERLAY.get(name, "RODATA")
        blobs.setdefault(seg, [])
        for index in range(len(found[name])):
            codes = packed[base[name] + index]
            where.append("b_%s + %d" % (seg.lower(), len(blobs[seg])))
            blobs[seg] += codes + [0]
    blob_c = []
    for seg, data in blobs.items():
        if seg != "RODATA":
            blob_c.append('#pragma rodata-name (push, "%s")' % seg)
        blob_c.append("static const uint8_t b_%s[%d] = {\n%s\n};" % (seg.lower(), len(data), cbytes(data)))
        if seg != "RODATA":
            blob_c.append("#pragma rodata-name (pop)")
    blob = sum(blobs.values(), [])
    raw = sum(len(string) + 1 for string in strings)
    out = open(args[1], "w")
    out.write("""/*
 * GENERATED by tools/osi/mkstr.py from src/strings.c: its %d strings
 * (%d bytes) packed by byte pairs into %d bytes and %d pairs. The
 * player events and the ratings are in the overlays that show them.
 */
#include "mule.h"

static const uint8_t pair_a[%d] = {
%s
};
static const uint8_t pair_b[%d] = {
%s
};
%s
static const uint8_t *const at[%d] = {
%s
};

static char sbuf[2][%d];
static uint8_t sb;

/* A byte from 80h up is a pair: its first part now, its second after. */
static const char *unpack(uint8_t id)
{
    static uint8_t stack[24], depth, count, byte;
    static const uint8_t *src;
    static char *buf;
    buf = sbuf[sb ^= 1];
    src = at[id];
    depth = count = 0;
    for (;;) {
        if (depth)
            byte = stack[--depth];
        else if (!(byte = *src++))
            break;
        while (byte & 0x80) {
            stack[depth++] = pair_b[byte & 0x7F];
            byte = pair_a[byte & 0x7F];
        }
        buf[count++] = byte;
    }
    buf[count] = 0;
    return buf;
}

const char *str_title(uint8_t id)   { return unpack(%d + id); }
const char *str_msg(uint8_t id)     { return unpack(%d + id); }
const char *str_word(uint8_t id)    { return unpack(%d + id); }
const char *str_good(uint8_t id)    { return unpack(%d + (id & 3)); }
const char *str_species(uint8_t id) { return unpack(%d + (id & 7)); }
const char *str_pevent(uint8_t id)  { return unpack(%d + id); }
const char *str_rating(uint8_t id)  { return id < 7 ? unpack(%d + id) : ""; }
""" % (len(strings), raw, len(blob), len(pairs),
       len(pairs), cbytes(left for left, right in pairs), len(pairs), cbytes(right for left, right in pairs),
       "\n".join(blob_c), len(where), "\n".join("    %s," % entry for entry in where), MAX_LEN + 1,
       base["titles"], base["msgs"], base["words"], base["goods"], base["species"],
       base["pevents"], base["ratings"]))
    out.close()
    print("mkstr: %d strings, %d bytes -> %d + %d pairs" % (len(strings), raw, len(blob), len(pairs)))


if __name__ == "__main__":
    main()
