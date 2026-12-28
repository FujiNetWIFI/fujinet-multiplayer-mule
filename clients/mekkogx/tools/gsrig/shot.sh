#!/usr/bin/env bash
# shot.sh SCENE OUTDIR -- one scene in the rig, for screenshots/make-shots.sh:
# OUTDIR/NAME.png. (scenes.sh does them all at once, and checks them.)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
SCENE=$(realpath "$1")
OUT=$(realpath -m "$2")
mkdir -p "$OUT"
python3 "$HERE/tools/gsrig/scene.py" "$SCENE" > "$OUT.txt"
RIG=${RIG:-$OUT.rig} FAST=1 LIMIT=180 LINES_OUT=0 "$HERE/tools/gsrig/rig.sh" "$OUT.txt" "$OUT"
