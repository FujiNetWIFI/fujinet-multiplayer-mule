#!/usr/bin/env bash
# osisim.sh STEPS OUTDIR -- M.U.L.E. on the Challenger 1P in the rig's
# runner (tools/osisim/mkprobe.py: FujiNet Go OSI's headless runner, the
# emulated C1P with the FujiNet card and the in-process FujiNet), in a
# network namespace of its own: only 127.0.0.1, so the disk's server
# (fujinet.online) is out of reach, and a live run talks to a private
# muleserver (SERVER=1).
#
# The runner boots CONFIG from the card, which mounts the disk from the SD
# folder (tools/osisim/boot.inc); STEPS go on from the game's start. In
# STEPS, "shot @/NAME.ppm" writes OUTDIR/NAME.png, "include FILE" takes the
# steps of tools/osisim/FILE, and @symbol@ (or @symbol+N@) is a symbol's
# address in hex, from the disk's labels (C's names begin with _).
#
# Env:
#   DISK    the disk (default r2r/osic1p/mule.65d); its .lbl beside it
#   PREFS   CONFIG's screen: 0 24x24 (default), 1 48x12, 2 24x24 in colour,
#           3 48x12 in colour (the 630 board is always there)
#   SERVER  1: a private muleserver (HTTP 9900, stream 9902): this tree's, or
#           MULESERVER (a binary, e.g. one patched to list many tables)
#   NAME    the player's name appkey (default OSI; - for none: the game asks)
#   TABLE   the table appkey: dev1 (default); "list": the private server with
#           no table (the game lists its tables); - for none (the disk's server)
#   NETEM   "delay 30ms 5ms": an internet on the server's ports, each way
#   SSTREAM the server's stream port (default 9902); another for a proxy (EXTRA)
#   EXTRA   a command run in the namespace after the server
#   TNFS    1: the disk on a tnfsd in the namespace (host slot 2, 127.0.0.1),
#           booted from there as the lobby's tnfs:// URL would (boot-tnfs.inc)
#   TNETEM  "delay 50ms 10ms": an internet on the tnfsd's UDP 16384
#   TMO     seconds before the runner is stopped (default 600)
#   OSI     the desktop's tree (default ~/Workspace/fujinet-go-osi-desktop,
#           built in build-gnome)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
STEPS=$(realpath -m "$1")
OUT=$(realpath -m "$2")
DISK=$(realpath -m "${DISK:-$HERE/r2r/osic1p/mule.65d}")
MAP=${DISK%.65d}.lbl
OSI=${OSI:-$HOME/Workspace/fujinet-go-osi-desktop}
PROBE=$HERE/build/osisim/osiprobe
mkdir -p "$HERE/build/osisim"
[ -x "$PROBE" ] && [ "$PROBE" -nt "$HERE/tools/osisim/mkprobe.py" ] ||
    python3 -I "$HERE/tools/osisim/mkprobe.py" "$OSI" "$PROBE"
[ -f "$DISK" ] && [ -f "$MAP" ] && [ -f "$STEPS" ] || {
    echo "osisim.sh: need $DISK, $MAP and $STEPS" >&2; exit 2; }
rm -rf "$OUT"
mkdir -p "$OUT/data/fujinet/SD/FujiNet" "$OUT/data/fujinet/data" "$OUT/tnfs"
cp "$DISK" "$OUT/MULE.65D"
BOOT=boot.inc
IMPORT=(--import "$OUT/MULE.65D")
if [ "${TNFS:-0}" = 1 ]; then
    cp "$DISK" "$OUT/tnfs/MULE.65D"
    BOOT=boot-tnfs.inc
    IMPORT=()
    grep -v '^;' "$HERE/tools/osisim/fnconfig-tnfs.ini" > "$OUT/data/fujinet/fnconfig.ini"
    cp "$HERE/tools/osisim/fnconfig-tnfs-seed.ini" "$OUT/data/fujinet/data/fnconfig.ini"
fi
# the lobby's appkeys (creator 1, app 1): the name (key 0), the table (key 17)
KEYS=$OUT/data/fujinet/SD/FujiNet
NAME=${NAME:-OSI}
TABLE=${TABLE:-dev1}
[ "$NAME" = - ] || printf '%s' "$NAME" > "$KEYS/00010100.key"
if [ "$TABLE" = list ]; then
    printf 'http://127.0.0.1:9900/' > "$KEYS/00010111.key"
elif [ "$TABLE" != - ]; then
    printf 'http://127.0.0.1:9900/?table=%s' "$TABLE" > "$KEYS/00010111.key"
fi
# the steps: the boot's, then the scenario's
cat "$HERE/tools/osisim/$BOOT" "$STEPS" |
awk -v dir="$HERE/tools/osisim" '$1 == "include" {
        while ((getline line < (dir "/" $2)) > 0) print line; next } { print }' |
sed "s|@/|$OUT/|g" > "$OUT/steps.in"
python3 -I - "$MAP" "$OUT/steps.in" "$OUT/steps" <<'PY'
import re, sys
syms = {}
for line in open(sys.argv[1]):
    m = re.match(r"al ([0-9A-F]{6}) \.(\S+)", line)
    if m:
        syms[m.group(2)] = int(m.group(1), 16)
text = open(sys.argv[2]).read()
def sub(m):
    name, plus = m.group(1), int(m.group(2) or "0")
    if name not in syms:
        sys.exit("osisim.sh: no symbol %s in the map" % name)
    return "%04X" % (syms[name] + plus)
open(sys.argv[3], "w").write(re.sub(r"@([A-Za-z_][A-Za-z0-9_]*)(?:\+(\d+))?@", sub, text))
PY
if [ "${SERVER:-0}" = 1 ] && [ -n "${MULESERVER:-}" ]; then
    cp "$MULESERVER" "$OUT/muleserver"
elif [ "${SERVER:-0}" = 1 ]; then
    ( cd "$HERE/../.." && go build -o "$OUT/muleserver" ./cmd/muleserver )
fi
FNLIB=$OSI/tools/fujinet/work/out/libfujinet.so
export OUT PROBE FNLIB TMO="${TMO:-600}" PREFS="${PREFS:-0}" SERVER="${SERVER:-0}"
export NETEM="${NETEM:-}" SSTREAM="${SSTREAM:-9902}" EXTRA="${EXTRA:-}" HERE
export TNFS="${TNFS:-0}" TNETEM="${TNETEM:-}"
unshare -rn bash -c '
    ip link set lo up
    if [ -n "$NETEM" ]; then
        tc qdisc add dev lo root handle 1: prio bands 4
        tc qdisc add dev lo parent 1:4 handle 40: netem $NETEM
        for p in 9900 9902; do
            tc filter add dev lo parent 1: protocol ip prio 1 u32 match ip dport $p 0xffff flowid 1:4
            tc filter add dev lo parent 1: protocol ip prio 1 u32 match ip sport $p 0xffff flowid 1:4
        done
    fi
    trap "kill -9 \$(jobs -p) 2>/dev/null; true" EXIT
    if [ "$TNFS" = 1 ]; then
        if [ -n "$TNETEM" ]; then
            tc qdisc add dev lo root handle 2: prio bands 4 2>/dev/null || true
            tc qdisc add dev lo parent 2:4 handle 41: netem $TNETEM 2>/dev/null ||
                tc qdisc add dev lo parent 1:4 handle 41: netem $TNETEM
            tc filter add dev lo parent 2: protocol ip prio 2 u32 match ip dport 16384 0xffff flowid 2:4 2>/dev/null || true
            tc filter add dev lo parent 2: protocol ip prio 2 u32 match ip sport 16384 0xffff flowid 2:4 2>/dev/null || true
        fi
        tnfsd "$OUT/tnfs" > "$OUT/tnfsd.log" 2>&1 &
    fi
    if [ "$SERVER" = 1 ]; then
        ( cd "$OUT" && PORT=9900 exec ./muleserver -stream :$SSTREAM ) > "$OUT/server.log" 2>&1 &
        for i in $(seq 40); do ss -ltn | grep -q ":$SSTREAM " && break; sleep 0.25; done
    fi
    if [ -n "$EXTRA" ]; then ( cd "$HERE" && exec bash -c "$EXTRA" ) > "$OUT/extra.log" 2>&1 & sleep 0.5; fi
    SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -s KILL "$TMO" \
        "$PROBE" --data "$OUT/data" --fujinet-lib "$FNLIB" --set card_prefs="$PREFS" \
        --set enable_gamepad=0 '"${IMPORT[*]}"' --steps "$OUT/steps" \
        > "$OUT/stdout.txt" 2>&1
    echo "exit $?" >> "$OUT/stdout.txt"
'
for f in "$OUT"/*.ppm; do
    [ -e "$f" ] || continue
    # 384x192 frames, shown 4:3
    magick "$f" -filter point -resize 768x576! "${f%.ppm}.png" && rm -f "$f"
done
grep -E "^(PASS|FAIL|RATE|PEEK|UNTIL|PROFILE)|exit [0-9]" "$OUT/stdout.txt" | tail -n 20
