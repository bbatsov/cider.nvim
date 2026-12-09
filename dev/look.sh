#!/usr/bin/env bash
# Runs a tape in a real terminal and shows what was on the screen, for
# checking by eye what the tests can't see: colors, windows, menus.
#
#   dev/look.sh TAPE OUT_DIR [SECONDS...]
#
# It records TAPE like the site's recordings (see site/casts/record.sh)
# and writes OUT_DIR/last.png, plus a SECONDS.png for every second given.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
tape=$1
out=$2
shift 2
mkdir -p "$out"
# So that a run that fails doesn't leave the last one's frames to look at.
rm -f "$out"/look.cast "$out"/look.cast.failed "$out"/*.png

"$repo/site/casts/record.sh" "$tape" "$out/look.cast"
"$repo/site/casts/frame-at.sh" "$out/look.cast" 99999 "$out/last.png"
for second in "$@"; do
  "$repo/site/casts/frame-at.sh" "$out/look.cast" "$second" "$out/$second.png"
done
