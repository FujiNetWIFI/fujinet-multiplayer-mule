#!/usr/bin/env bash
# zxsim.sh SCENARIO OUTDIR -- tools/zxsim/zxsim (the FujiNet Go Spectrum
# desktop's core, its in-process FujiNet) in a network namespace of its own:
# only 127.0.0.1, so the tape's server (fujinet.online) is out of reach, and
# a live scenario talks to a private muleserver (SERVER=1).
# Env:
#   TAP      the tape (default r2r/zxspectrum/mule.tap); its .map beside it
#   SERVER   1: a private muleserver on 127.0.0.1 (HTTP 9900, stream 9902)
#   NETEM    "delay 30ms 5ms": an internet on the server's ports, each way
#   SSTREAM  the server's stream port (default 9902, the client's); another
#            for a proxy in between (EXTRA)
#   EXTRA    a command run in the namespace after the server, e.g.
#            "python3 tools/zxsim/cutproxy.py 9902 9903 60" with SSTREAM=9903
#   TMO      seconds before the run is stopped (default 900)
#   FNLIB    libfujinet (default the desktop's tools/fujinet/work/out/libfujinet.so)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
SCEN=$(realpath -m "$1")
OUT=$(realpath -m "$2")
TAP=$(realpath -m "${TAP:-$HERE/r2r/zxspectrum/mule.tap}")
MAP=${TAP%.tap}.map
FNLIB=$(realpath -m "${FNLIB:-$HOME/Workspace/fujinet-go-spectrum-desktop/tools/fujinet/work/out/libfujinet.so}")
[ -f "$TAP" ] && [ -f "$MAP" ] && [ -f "$SCEN" ] && [ -f "$FNLIB" ] || {
    echo "zxsim.sh: need $TAP, $MAP, $SCEN, $FNLIB" >&2; exit 2; }
[ -x "$HERE/tools/zxsim/zxsim" ] || "$HERE/tools/zxsim/build.sh"
rm -rf "$OUT"; mkdir -p "$OUT"
if [ "${SERVER:-0}" = 1 ]; then
    ( cd "$HERE/../.." && go build -o "$OUT/muleserver" ./cmd/muleserver )
fi
export OUT TAP MAP SCEN FNLIB HERE NETEM="${NETEM:-}" TMO="${TMO:-900}" SERVER="${SERVER:-0}"
export SSTREAM="${SSTREAM:-9902}" EXTRA="${EXTRA:-}"
export NAMCO="$HERE/tools/tms/namco.bin"
exec unshare -rn bash -c '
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
    if [ "$SERVER" = 1 ]; then
        ( cd "$OUT" && PORT=9900 exec ./muleserver -stream :$SSTREAM ) > "$OUT/server.log" 2>&1 &
        for i in $(seq 40); do ss -ltn | grep -q ":$SSTREAM " && break; sleep 0.25; done
    fi
    if [ -n "$EXTRA" ]; then ( cd "$HERE" && exec bash -c "$EXTRA" ) > "$OUT/extra.log" 2>&1 & sleep 0.5; fi
    SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -s KILL "$TMO" \
        "$HERE/tools/zxsim/zxsim" "$OUT" "$MAP" "$TAP" "$FNLIB" "$SCEN" \
        > "$OUT/stdout.txt" 2>&1 || true
    tail -n 3 "$OUT/zxsim.txt"
'
