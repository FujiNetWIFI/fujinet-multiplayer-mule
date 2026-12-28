#!/usr/bin/env bash
# rig.sh -- the //e's hi-res client in a2rig (AppleWin's core with an
# in-process FujiNet, no window), with a private muleserver, in a network
# namespace of their own (unshare -rn). tools/gsrig/rig.sh's counterpart.
#
#   tools/a2rig/rig.sh SCRIPT OUTDIR
#
# Uses r2r/apple2/mule.po as built (DISK= another), in FujiNet's slot 1. The
# lobby's appkeys are seeded: NAME (A2), TABLE (dev1; empty: none, so the
# table list). MAPFILE: a map for @symbol[+n] in the script
# (build/mule-apple2.map). FAST=1: frames flat out (never for play). EXTRA:
# a command run in the namespace beside it (another player, a cut link).
# STREAM: the server's stream port (9903, with a proxy from 9902 as EXTRA).
# Several at once: rig.sh /dev/null DIR builds, then READY=1 and a RIG of
# its own for each. Never the production server. Ends what it started.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
SCRIPT=$(realpath "$1")
OUT=$(realpath -m "$2")
RIG=$(realpath -m "${RIG:-$HERE/build/rig-a2}")
A2D=${A2D:-$HOME/Workspace/fujinet-go-apple2-desktop}
FNOUT=$A2D/tools/fujinet/work/out
DISK=${DISK:-$HERE/r2r/apple2/mule.po}
NAME=${NAME-A2}
TABLE=${TABLE-dev1}
MAPFILE=${MAPFILE:-$HERE/build/mule-apple2.map}
mkdir -p "$RIG" "$OUT"
if [ -z "${READY:-}" ]; then
    make -s -C "$HERE/tools/a2rig" a2rig
    ( cd "$HERE/../.." && go build -o "$HERE/build/a2muleserver" ./cmd/muleserver )
fi
if [ "$SCRIPT" = /dev/null ]; then exit 0; fi       # (the building alone)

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

export FNLIBSO="$FNOUT/libfujinet.so" FAST="${FAST:-}" RIG OUT EXTRA HERE STREAM
exec unshare -rn bash -c '
    ip link set lo up
    cd "$RIG"
    PORT=9900 MULE_APPKEY=0 "$HERE/build/a2muleserver" -stream ":${STREAM:-9902}" > "$OUT/server.log" 2>&1 &
    srv=$!
    more=
    trap "kill $srv \$more 2>/dev/null; true" EXIT
    for i in $(seq 40); do ss -ltn | grep -q ":${STREAM:-9902} " && break; sleep 0.25; done
    if [ -n "${EXTRA:-}" ]; then bash -c "$EXTRA" > "$OUT/extra.log" 2>&1 & more=$!; fi
    timeout ${LIMIT:-600} "$HERE/tools/a2rig/a2rig" ${FAST:+-fast} -fn "$FNLIBSO" "$RIG/fn" "$OUT/script.txt" "$OUT" > "$OUT/a2rig.log" 2>&1
    echo "a2rig exit $?" >> "$OUT/a2rig.log"
    tail -${LINES_OUT:-40} "$OUT/a2rig.out"
'
