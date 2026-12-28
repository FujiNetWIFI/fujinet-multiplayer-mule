#!/usr/bin/env bash
# finder.sh -- the disk in the Finder: GS/OS on the desk accessory's test
# machine (~/Workspace/fujinet-iigs/tools/rig, whose gsrig.c lists the
# script's words), mule.po in FujiNet's drive, and a private muleserver, all in a
# network namespace of their own.
#
#   tools/gsrig/finder.sh SCRIPT OUTDIR
#
#   DISK=image    the game's disk (default r2r/apple2/mule.po)
#   HD=image      the GS/OS disk, copied for each run
#   HDPREP=cmd    run on the copy ($COPY) before the start
#   BOOTFN=1      the GS/OS disk is in FujiNet's slot 1 and the game in slot 2
#   GSRIG_ROM     a ROM file (else ROM 01)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
SCRIPT=$(realpath "$1"); OUT=$(realpath -m "$2")
IIGS=${IIGS:-$HOME/Workspace/fujinet-iigs}
A2D=${A2D:-$HOME/Workspace/fujinet-go-apple2-desktop}
FNOUT=${FNOUT:-$A2D/tools/fujinet/work/out}
mkdir -p "$HERE/build"
RUN=$(mktemp -d "$HERE/build/rig-finder.XXXXXX")        # (a new one each run)
HD=${HD:-$IIGS/build/rig/gsos.hdv}
DISK=${DISK:-$HERE/r2r/apple2/mule.po}
ROOT=$RUN/fn
mkdir -p "$OUT" "$RUN"
make -s -C "$IIGS/tools/rig" OUT="$RUN"
( cd "$HERE/../.." && go build -o "$RUN/muleserver" ./cmd/muleserver )
mkdir -p "$ROOT/SD/FujiNet"
cp -a "$FNOUT/data" "$ROOT/"
cp --reflink=auto "$HD" "$RUN/hd.hdv"
chmod u+w "$RUN/hd.hdv"
if [ -n "${HDPREP:-}" ]; then COPY=$RUN/hd.hdv AC_BACKUP_STRATEGY='' bash -euc "$HDPREP"; fi
cp "$DISK" "$ROOT/SD/mule.po"
printf GS > "$ROOT/SD/FujiNet/00010100.key"
printf 'http://127.0.0.1:9900/?table=dev1' > "$ROOT/SD/FujiNet/00010111.key"
{   printf '[General]\ndevicename=\nconfigenabled=0\nboot_mode=0\n'
    printf '[WiFi]\nenabled=1\nSSID=Dummy Cafe\npassphrase=\n'
    printf '[BOIP]\nenabled=1\nhost=127.0.0.1\nport=1985\n[Host1]\ntype=SD\nname=SD\n'
    if [ -n "${BOOTFN:-}" ]; then
        mv "$RUN/hd.hdv" "$ROOT/SD/gsos.hdv"
        printf '[Mount1]\nhostslot=1\npath=/gsos.hdv\nmode=w\n'
        printf '[Mount2]\nhostslot=1\npath=/mule.po\nmode=r\n'
    else
        printf '[Mount1]\nhostslot=1\npath=/mule.po\nmode=r\n'
    fi
} > "$ROOT/fnconfig.ini"
export GSRIG_FN=$FNOUT/libfujinet.so
if [ -z "${BOOTFN:-}" ]; then export GSRIG_HD=$RUN/hd.hdv GSRIG_FIRST=1; fi
printf '127.0.0.1 localhost\n' > "$RUN/hosts"
printf 'hosts: files\n' > "$RUN/nsswitch.conf"
export RUN ROOT OUT SCRIPT LIMIT="${LIMIT:-900}"
cd "$RUN"
exec unshare -rnm bash -c '
    ip link set lo up
    mount --bind "$RUN/hosts" /etc/hosts
    mount --bind "$RUN/nsswitch.conf" /etc/nsswitch.conf
    PORT=9900 MULE_APPKEY=0 "$RUN/muleserver" -stream :9902 > "$OUT/server.log" 2>&1 &
    srv=$!
    trap "kill $srv 2>/dev/null; true" EXIT
    timeout "$LIMIT" "$RUN/gsrig" "$ROOT" "$OUT" < "$SCRIPT" 2> "$OUT/gsrig.err"
'
