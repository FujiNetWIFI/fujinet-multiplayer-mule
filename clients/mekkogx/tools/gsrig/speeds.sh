#!/usr/bin/env bash
# speeds.sh [NAME...] -- speed.py's cases (all) in the rig, JOBS at once.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/../.." && pwd)
OUT=$HERE/build/gs/speed
if [ $# = 0 ]; then
    set -- walk-town walk-map grant ship trading land-auction declare declare-held production event-1 event-3 fire summary lobby goods
fi
mkdir -p "$OUT"
"$HERE/tools/gsrig/rig.sh" /dev/null "$OUT"
export HERE OUT
printf '%s\n' "$@" | xargs -P "${JOBS:-8}" -I{} bash -c '
    python3 "$HERE/tools/gsrig/speed.py" {} > "$OUT/{}.txt"
    READY=1 RIG="$HERE/build/rig-many/{}" FAST=1 LIMIT=180 LINES_OUT=0 "$HERE/tools/gsrig/rig.sh" "$OUT/{}.txt" "$OUT/{}"'
for name in "$@"; do python3 "$HERE/tools/gsrig/speed.py" --read "$OUT/$name"; done
