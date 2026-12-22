#!/usr/bin/env python3
"""ovlcheck.py MULE.MAP OBJDIR -- the Challenger 1P build's overlays, checked.

Each phase's code is an overlay in one window (src/osic1p/mule.cfg); while
one is in, the others aren't, so code outside an overlay must not call into
it, nor one overlay into another. This reads the link's map (each module's
segments, each symbol's address) and each object's imports (od65), and
fails on any reference into an overlay from outside it, but for those made
only once their overlay is in:
  main.o   its phase tables (state_arrived loads the phase's overlay first),
           and the start's calls (bank_init loads the boot's overlay first)
  plat.o   plat_quit's fujinet-lib (only the boot's table list calls it)
  bank.o   osi_card_info, once bank_init has read the boot's overlay
It also prints how full the window is.
"""
import os
import re
import subprocess
import sys

ALLOW = {"main.o": None,                # (None: any)
         "plat.o": {"_fuji_bus_call_portio"},
         "bank.o": {"_osi_card_info"}}


def main():
    mapfile, objdir = sys.argv[1], sys.argv[2]
    text = open(mapfile).read()
    mods = {}                   # module -> its overlay (0: none)
    mod = None
    sizes = {}
    for line in text.split("Segment list:")[0].splitlines():
        found = re.match(r"^(\S+\.o):\s*$", line) or re.match(r"^(\S+\.lib\(\S+\.o\)):\s*$", line)
        if found:
            mod = found.group(1)
            mods.setdefault(mod, 0)
            continue
        found = re.match(r"^\s+OVERLAY(\d)\s+Offs=\w+\s+Size=(\w+)", line)
        if found and mod:
            mods[mod] = int(found.group(1))
    for name, start, end in re.findall(r"^(OVERLAY\d)\s+([0-9A-F]{6})\s+([0-9A-F]{6})", text, re.M):
        sizes[name] = int(end, 16) - int(start, 16) + 1
    syms = {}
    for name, addr in re.findall(r"(\S+)\s+([0-9A-F]{6})\s+[A-Z]+", text.split("Exports list by name:")[1]):
        syms[name] = int(addr, 16)
    window = syms["__OVL1_START__"]
    top = 0x8000
    # which overlay each symbol is in: its exporter's, if its address is in the window
    where = {}
    for path in mods:
        if ".lib(" in path or not os.path.exists(path):
            continue
        out = subprocess.run(["od65", "--dump-exports", path], capture_output=True, text=True).stdout
        for name in re.findall(r'Name:\s+"([^"]+)"', out):
            if name in syms and window <= syms[name] < top and mods[path]:
                where[name] = mods[path]
    bad = []
    for path, ovl in mods.items():
        if ".lib(" in path or not os.path.exists(path):
            continue
        allow = ALLOW.get(os.path.basename(path), set())
        if allow is None:
            continue
        out = subprocess.run(["od65", "--dump-imports", path], capture_output=True, text=True).stdout
        for name in re.findall(r'Name:\s+"([^"]+)"', out):
            if name in where and where[name] != ovl and name not in allow:
                bad.append("%s (overlay %s) -> %s (overlay %d)" % (path, ovl or "none", name, where[name]))
    room = top - window
    print("ovlcheck: window $%04X, %d bytes: %s" % (window, room, " ".join(
        "%s %d" % (key[-1], value) for key, value in sorted(sizes.items()))))
    if bad:
        print("ovlcheck: into an overlay from outside it:\n  " + "\n  ".join(bad))
        sys.exit(1)


if __name__ == "__main__":
    main()
