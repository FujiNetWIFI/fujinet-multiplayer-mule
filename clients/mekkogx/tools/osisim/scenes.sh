#!/usr/bin/env bash
# scenes.sh OUTDIR [SCENE...] -- every screenshots/scenes scene (or those
# named, e.g. 08-develop-town) on the C1P, JOBS at a time (default 4):
# OUTDIR/NAME.png and OUTDIR/NAME/ (its run). PREFS as osisim.sh's.
set -uo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
OUT=$(realpath -m "$1"); shift
SCENES=$HERE/../../screenshots/scenes
mkdir -p "$OUT"
names=("$@")
[ ${#names[@]} -gt 0 ] || names=($(cd "$SCENES" && command ls *.scen | sed 's/\.scen$//'))
# the probe once, before the runs (each would build it at once)
"$HERE/tools/osisim/osisim.sh" /dev/null /dev/null >/dev/null 2>&1 || true
run() {
    local n=$1 s=$SCENES/$1.scen
    [ -f "$SCENES/osic1p/$n.scen" ] && s=$SCENES/osic1p/$n.scen
    TMO=${TMO:-200} "$HERE/tools/osisim/scene.sh" "$s" "$OUT/$n" > "$OUT/$n.log" 2>&1
    cp "$OUT/$n/$n.png" "$OUT/$n.png" 2>/dev/null
    echo "$n: $(tail -n 2 "$OUT/$n.log" | tr '\n' ' ')"
}
export -f run
export HERE OUT SCENES TMO PREFS
printf '%s\n' "${names[@]}" | xargs -P "${JOBS:-4}" -I{} bash -c 'run {}'
