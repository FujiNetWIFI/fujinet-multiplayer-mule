#!/usr/bin/env bash
# scenes.sh [OUTDIR] [NAME...] -- every scene of screenshots/scenes and
# tools/gsref/scenes in the rig (JOBS at once), then check.py over them all.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
OUT=$(realpath -m "${1:-$HERE/build/gs/scenes}"); shift || true
make -s -C "$HERE/tools/gsref" shots > /dev/null
mkdir -p "$OUT"
"$HERE/tools/gsrig/rig.sh" /dev/null "$OUT"
names=()
for scen in "$HERE"/../../screenshots/scenes/*.scen "$HERE"/tools/gsref/scenes/*.scen; do
    name=$(basename "$scen" .scen)
    if [ $# -gt 0 ] && [[ " $* " != *" $name "* ]]; then continue; fi
    if [ "$name" = 01-title ] && [[ "$scen" == */screenshots/* ]]; then continue; fi
    python3 "$HERE/tools/gsrig/scene.py" "$scen" > "$OUT/$name.txt"
    names+=("$name")
done
export HERE OUT
printf '%s\n' "${names[@]}" | xargs -P "${JOBS:-8}" -I{} bash -c '
    READY=1 RIG="$HERE/build/rig-many/{}" FAST=1 LIMIT=180 LINES_OUT=0 "$HERE/tools/gsrig/rig.sh" "$OUT/{}.txt" "$OUT/{}"'
for name in "${names[@]}"; do cp "$OUT/$name/$name".* "$OUT/"; done
python3 "$HERE/tools/gsrig/check.py" "$OUT" "${names[@]}"
