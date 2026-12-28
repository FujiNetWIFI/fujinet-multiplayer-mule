#!/usr/bin/env bash
# rig.sh -- the Apple IIgs client in gsrig (GSplus's core with an in-process
# FujiNet, no window), with a private muleserver, in a network namespace of
# their own (unshare -rn).
#
#   tools/gsrig/rig.sh SCRIPT OUTDIR
#
# Uses r2r/apple2/mule.po as built (DISK= another), in FujiNet's slot 1. The
# lobby's appkeys are seeded: NAME (GS), TABLE (dev1; empty: none, so the
# table list). ROMVER=1 (default) or 3; MEM: bytes of expansion memory (0:
# ROM 01's own 256K). The ROMs come from MAMEROMS/apple2gs.zip, into RIG
# alone. MAPFILE: a map for @symbol[+n] in the script (build/apple2gs/
# link.map; bank 1's too). FAST=1: frames flat out (never for play). EXTRA:
# a command run in the namespace beside it (another player, a cut link).
# SERVER: another muleserver's path. STREAM: the server's stream port (9903, with a proxy from 9902 as EXTRA).
# Several at once: rig.sh /dev/null DIR builds, then READY=1 and a RIG of
# its own for each. Never the production server. Ends what it started.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
SCRIPT=$(realpath "$1")
OUT=$(realpath -m "$2")
RIG=$(realpath -m "${RIG:-$HERE/build/rig-gs}")
A2D=${A2D:-$HOME/Workspace/fujinet-go-apple2-desktop}
FNOUT=$A2D/tools/fujinet/work/out
MAMEROMS=${MAMEROMS:-$HOME/Workspace/mame/roms}
DISK=${DISK:-$HERE/r2r/apple2/mule.po}
NAME=${NAME-GS}
TABLE=${TABLE-dev1}
MAPFILE=${MAPFILE:-$HERE/build/apple2gs/link.map}
ROMVER=${ROMVER:-1}
MEM=${MEM:-0}
mkdir -p "$RIG" "$OUT"
if [ -z "${READY:-}" ]; then
    make -s -C "$HERE/tools/gsrig" gsrig
    ( cd "$HERE/../.." && go build -o "$HERE/build/gsrig/muleserver" ./cmd/muleserver )
fi
if [ "$SCRIPT" = /dev/null ]; then exit 0; fi       # (the building alone)

if [ "$ROMVER" = 3 ]; then
    # (the second chip's halves are the other way round: its high address line)
    { unzip -p "$MAMEROMS/apple2gs.zip" 341-0728
      unzip -p "$MAMEROMS/apple2gs.zip" 341-0748 > "$RIG/half"
      tail -c 65536 "$RIG/half"; head -c 65536 "$RIG/half"; } > "$RIG/rom$ROMVER"
else
    unzip -p "$MAMEROMS/apple2gs.zip" apple2gsr1/342-0077-b > "$RIG/rom$ROMVER"
fi

python3 - "$MAPFILE" "$SCRIPT" "$OUT/script.txt" <<'PY'
import os, re, sys
s = {}
if os.path.exists(sys.argv[1]):
    t = open(sys.argv[1]).read().split("Exports list by name:")[1].split("Exports list by value:")[0]
    s = {n: int(a, 16) for n, a in re.findall(r"(\S+)\s+([0-9A-F]{6})\s+\S+", t)}
def addr(m):
    n = m.group(1)
    return "0x%x" % ((s["_" + n] if "_" + n in s else s[n]) + int(m.group(2) or "0", 0))
open(sys.argv[3], "w").write(re.sub(r"@(\w+)(?:\+(\w+))?", addr, open(sys.argv[2]).read()))
PY

mkdir -p "$RIG/fn/SD/FujiNet"
cp -a "$FNOUT/data" "$RIG/fn/"
python3 - "$FNOUT/fnconfig.ini" "$RIG/fn/fnconfig.ini" <<'PY'
import re, sys
out, sec = [], ""
for line in open(sys.argv[1]).read().splitlines():
    m = re.match(r"\[(.*)\]", line)
    if m:
        sec = m.group(1)
    if sec in ("GoogleDrive", "S3", "OneDrive"):
        continue
    if sec == "General" and line.startswith("configenabled="):
        line = "configenabled=0"
    if sec == "BOIP" and line.startswith("host="):
        line = "host=127.0.0.1"
    if sec == "BOIP" and line.startswith("port="):
        line = "port=1985"
    out.append(line)
out += ["", "[Mount1]", "hostslot=1", "path=/mule.po", "mode=r"]
open(sys.argv[2], "w").write("\n".join(out) + "\n")
PY
cp "$DISK" "$RIG/fn/SD/mule.po"
# (an empty key is no key)
printf '%s' "$NAME" > "$RIG/fn/SD/FujiNet/00010100.key"
printf '%s' "http://127.0.0.1:9900/${TABLE:+?table=$TABLE}" > "$RIG/fn/SD/FujiNet/00010111.key"
printf 'g_cfg_rom_path = %s\n' "$RIG/rom$ROMVER" > "$RIG/config.txt"

export GSRIG_FN="$FNOUT/libfujinet.so" GSRIG_ROOT="$RIG/fn" GSRIG_SCRIPT="$OUT/script.txt" \
       GSRIG_OUT="$OUT" GSRIG_FAST="${FAST:-}" RIG OUT MEM EXTRA HERE STREAM
exec unshare -rn bash -c '
    ip link set lo up
    cd "$RIG"
    PORT=9900 MULE_APPKEY=0 "${SERVER:-$HERE/build/gsrig/muleserver}" -stream ":${STREAM:-9902}" > "$OUT/server.log" 2>&1 &
    srv=$!
    more=
    trap "kill $srv \$more 2>/dev/null; true" EXIT
    for i in $(seq 40); do ss -ltn | grep -q ":${STREAM:-9902} " && break; sleep 0.25; done
    if [ -n "${EXTRA:-}" ]; then bash -c "$EXTRA" > "$OUT/extra.log" 2>&1 & more=$!; fi
    timeout ${LIMIT:-600} "$HERE/build/gsrig/GSplus" -config "$RIG/config.txt" -mem "$MEM" > "$OUT/gsrig.log" 2>&1
    echo "gsrig exit $?" >> "$OUT/gsrig.log"
    tail -${LINES_OUT:-40} "$OUT/gsrig.out"
'
