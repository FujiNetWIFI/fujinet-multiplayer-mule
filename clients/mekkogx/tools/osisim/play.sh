#!/usr/bin/env bash
# play.sh [24|48] [color] [--local] -- M.U.L.E. on the Challenger 1P in a
# FujiNet Go OSI window (the desktop's GNOME app, on a profile of its own),
# the disk (r2r/osic1p/mule.65d) on its SD card.
#
#   tools/osisim/play.sh            24x24, black and white
#   tools/osisim/play.sh 48 color   48x12 with the 630's colour and tone
#
# The disk's own server (fujinet.online:9900, its tables). --local: a
# private muleserver here instead (HTTP 9900, stream 9902, which must be
# free), its table list.
#
# In CONFIG: RETURN on the SD host, D twice (past the FujiNet folder and the
# header) to MULE.65D, RETURN, RETURN (read only), then ESC twice to boot it.
# Keys: W A S D (or joystick 1) walk and push; SPACE the button; RETURN ends
# your turn; 0 sits a good out; ESC leaves (asks first in a game); RUB OUT
# rubs out; CTRL-S the sound. The app's keys are positional (held as long as
# yours are). The name you give is kept, with CONFIG's settings, in
# build/osisim/play-live (play-local): delete it to start over. Close the
# window to end.
#
#   OSI=~/Workspace/fujinet-go-osi-desktop (built in build-gnome)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
OSI=${OSI:-$HOME/Workspace/fujinet-go-osi-desktop}
APP=$OSI/build-gnome/frontends/gnome/fujinet-go-osi-gnome
PREFS=0 LOCAL=
for arg in "$@"; do
    case $arg in
    24) ;;
    48) PREFS=$((PREFS | 1)) ;;
    color|colour) PREFS=$((PREFS | 2)) ;;
    --local) LOCAL=1 ;;
    -h|--help) sed -n '2,/^set -euo/{/^set -euo/d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    *) echo "play.sh: unknown argument $arg" >&2; exit 2 ;;
    esac
done
DISK=$HERE/r2r/osic1p/mule.65d
[ -f "$DISK" ] || { echo "play.sh: no $DISK (make osic1p)" >&2; exit 2; }
[ -x "$APP" ] || { echo "play.sh: no $APP (build the desktop)" >&2; exit 2; }
OUT=$HERE/build/osisim/play-$([ -n "$LOCAL" ] && echo local || echo live)
SD=$OUT/data/fujinet-go-osi/fujinet/SD
mkdir -p "$OUT/config/fujinet-go-osi" "$SD/FujiNet"
cp "$DISK" "$SD/MULE.65D"
printf 'card_prefs=%d\nkey_mode=1\n' "$PREFS" > "$OUT/config/fujinet-go-osi/settings.ini"
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
if [ -n "$LOCAL" ]; then
    for port in 9900 9902; do
        if ss -ltn | grep -q ":$port "; then echo "play.sh: port $port is taken" >&2; exit 1; fi
    done
    # the lobby's table appkey (creator 1, app 1, key 17): this server, no table (its list)
    printf 'http://127.0.0.1:9900/' > "$SD/FujiNet/00010111.key"
    ( cd "$HERE/../.." && go build -o "$OUT/muleserver" ./cmd/muleserver )
    ( cd "$OUT" && PORT=9900 exec ./muleserver -stream 127.0.0.1:9902 ) > "$OUT/server.log" 2>&1 &
    pids+=($!)
    for _wait in $(seq 40); do ss -ltn | grep -q ":9902 " && break; sleep 0.25; done
    ss -ltn | grep -q ":9902 " || { echo "play.sh: no server (see $OUT/server.log)" >&2; exit 1; }
else
    rm -f "$SD/FujiNet/00010111.key"
fi
XDG_CONFIG_HOME=$OUT/config XDG_DATA_HOME=$OUT/data "$APP"
