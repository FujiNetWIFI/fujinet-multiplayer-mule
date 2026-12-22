#!/usr/bin/env python3
"""profile.py PROFILE LABELS [N] -- a probe profile (osisim's "profile"
step: cycles by PC) summed by the function each PC is in, from the disk's
labels (mule.lbl): the N biggest (default 30), with their share."""
import bisect
import re
import sys


def main():
    labels = []
    for line in open(sys.argv[2]):
        found = re.match(r"al ([0-9A-F]{6}) \.(\S+)", line)
        if found and not found.group(2).startswith("__"):
            labels.append((int(found.group(1), 16), found.group(2)))
    labels.sort()
    addrs = [addr for addr, label in labels]
    total, by_name = 0, {}
    for line in open(sys.argv[1]):
        addr, cycles = line.split()
        addr, cycles = int(addr, 16), int(cycles)
        slot = bisect.bisect_right(addrs, addr) - 1
        name = labels[slot][1] if slot >= 0 else "?"
        if addr >= 0xF800:
            name = "(ROM)"
        by_name[name] = by_name.get(name, 0) + cycles
        total += cycles
    top = int(sys.argv[3]) if len(sys.argv) > 3 else 30
    for name, spent in sorted(by_name.items(), key=lambda item: -item[1])[:top]:
        print("%6.2f%%  %8d  %s" % (100.0 * spent / total, spent, name))


if __name__ == "__main__":
    main()
