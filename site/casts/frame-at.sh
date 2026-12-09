#!/bin/sh
# The screen at a second of a recording, as an image, for checking it:
#
#   site/casts/frame-at.sh CAST SECONDS OUT.png
#
# A second past the end gives the last frame. It takes agg and ffmpeg.
set -eu
theme=$(cat "$(dirname "$0")/agg-theme")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -I -c '
import json, sys
lines = [l for l in open(sys.argv[1]).read().splitlines() if l.strip()]
upto = float(sys.argv[2])
kept = [lines[0]] + [l for l in lines[1:] if json.loads(l)[0] <= upto]
open(sys.argv[3], "w").write("\n".join(kept) + "\n")' "$1" "$2" "$tmp/cut.cast"
agg --theme $theme --font-size 14 --last-frame-duration 1 "$tmp/cut.cast" "$tmp/cut.gif" > /dev/null
# Every frame overwrites the image, so the last one stays.
ffmpeg -loglevel error -y -i "$tmp/cut.gif" -update 1 "$3"
