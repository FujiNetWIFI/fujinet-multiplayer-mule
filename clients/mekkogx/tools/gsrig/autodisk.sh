#!/usr/bin/env bash
# autodisk.sh -- build/gsrig/auto.po: ProDOS, the loader and a MULEGS that
# plays its own seat (src/autoplay.c), for whole games in the rig: DISK= it,
# with MAPFILE=build/apple2gs-auto/link.map. After make apple2.
set -euo pipefail
cd "$(dirname "$0")/../.."
LIB=${FUJINET_LIB:-$HOME/Workspace/fujinet-lib}
make -s -f tools/apple2gs/build.mk AUTOPLAY=1 FNINC="$LIB/include" FNDIR="$LIB/r2r/apple2" FNLIB=fujinet.apple2.lib
disk=build/gsrig/auto.po
acx create -d $disk --format _cache/apple2/PRODOS8-2.4.3.po --prodos --size=140kb --name=AUTO
acx rename -d $disk BASIC.SYSTEM BASIC           # (ProDOS starts the first .SYSTEM)
ac -p $disk MULE.SYSTEM SYS 0x2000 < build/a2loader.bin
ac -p $disk MULEGS BIN 0x0803 < build/apple2gs-auto/mulegs
ac -g $disk MULEGS | cmp - build/apple2gs-auto/mulegs
ac -l $disk | tail -6
