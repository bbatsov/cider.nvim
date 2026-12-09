#!/usr/bin/env bash
# Records the tapes here into ../static/casts, and makes the README's GIF:
#
#   site/casts/record-all.sh            every tape
#   site/casts/record-all.sh overview   just these
#
# record.sh says what a recording needs. The GIF takes agg.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
out="$repo/site/static/casts"

tapes=("$@")
if [ ${#tapes[@]} -eq 0 ]; then
  # The order the site shows them in.
  tapes=(overview)
fi

# Outside the repo, so a failed recording, which record.py leaves next to
# where the cast would go, doesn't end up on the site.
work=$(mktemp -d)

for name in "${tapes[@]}"; do
  echo "Recording $name"
  if ! "$here/record.sh" "$here/$name.tape" "$work/$name.cast"; then
    echo "What it got to is in $work/$name.cast.failed, for frame-at.sh" >&2
    exit 1
  fi
  cp "$work/$name.cast" "$out/$name.cast"
done

# The README's screencast is the overview as a GIF, which GitHub shows, in
# the colors the site gives the recordings (main.css), which agg-theme
# has.
case " ${tapes[*]} " in
  *" overview "*)
    if command -v agg > /dev/null; then
      mkdir -p "$repo/doc/images"
      agg --theme "$(cat "$here/agg-theme")" \
        --font-size 16 --last-frame-duration 4 \
        "$out/overview.cast" "$repo/doc/images/overview.gif" > /dev/null
    else
      echo "There's no agg on the PATH, so doc/images/overview.gif stays as it was" >&2
    fi
    ;;
esac

rm -rf "$work"
