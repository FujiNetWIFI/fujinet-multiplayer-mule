#!/usr/bin/env bash
# scene.sh SCENE OUTDIR -- a screenshots/scenes scene (src/test.c's offline
# test mode) on the C1P: its "test PHASE [ARG [EVENT]]" poked into the
# game's test_hook (the phase + 1: src/test.c) as the title shows, "wait N"
# jiffies, "hold l|r|u|d|b|none" (W/A/S/D/SPACE), "snap NAME"
# (OUTDIR/NAME.png). Env as osisim.sh's.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
SCENE=$(realpath -m "$1")
OUT=$(realpath -m "$2")
mkdir -p "$OUT"
STEPS=$OUT.steps
awk '
    BEGIN { titled = 0 }
    $1 != "test" && !titled { print "wait \"TOURNAMENT\" 90"; titled = 1 }
    $1 == "test" {
        titled = 1
        print "wait \"TOURNAMENT\" 90"
        print "poke @_test_hook+1@ " sprintf("%02X", $2 + 1)
        print "poke @_test_hook+2@ " sprintf("%02X", $3 + 0)
        print "poke @_test_hook+3@ " sprintf("%02X", $4 + 0)
        print "poke @_test_hook@ 5A"
        next }
    $1 == "wait" { printf "sleep %.2f\n", $2 / 60; next }
    $1 == "hold" {
        print "release"
        k = $2 == "l" ? "A" : $2 == "r" ? "D" : $2 == "u" ? "W" : $2 == "d" ? "S" : $2 == "b" ? "SPACE" : ""
        if (k != "") print "hold " k
        next }
    $1 == "snap" { print "shot @/" $2 ".ppm"; print "dump"; next }
    { print "; " $0 }
    END { print "pass" }
' "$SCENE" > "$STEPS"
TABLE=- NAME=- "$HERE/tools/osisim/osisim.sh" "$STEPS" "$OUT"
