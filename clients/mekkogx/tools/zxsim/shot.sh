#!/usr/bin/env bash
# shot.sh SCENE OUTDIR -- a screenshots/scenes scene (test mode) on the ZX
# Spectrum: the tape opened on a 48K (MODEL), then the scene, through
# zxsim.sh; its snapshots land in OUTDIR (screenshots/make-shots.sh).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(realpath -m "$2")
mkdir -p "$OUT"
{ printf 'model %s\nopen\n' "${MODEL:-48k}"; cat "$1"; } > "$OUT/scene.txt"
"$HERE/zxsim.sh" "$OUT/scene.txt" "$OUT/run"
cp "$OUT"/run/*.png "$OUT"/ 2>/dev/null || true
