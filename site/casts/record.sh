#!/usr/bin/env bash
# Records one tape, in a copy of the demo project, with this checkout's
# cider.nvim and a babashka nREPL server that's already running there:
#
#   site/casts/record.sh TAPE OUT.cast
#
# It needs nvim and bb on the PATH. The recording gets a home of its own,
# so neither your config nor your history shows up in it.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
tape=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
out=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")

work=$(mktemp -d)
demo="$work/demo"
mkdir -p "$work/home/.config/nvim" "$demo"
cp "$here/init.lua" "$work/home/.config/nvim/init.lua"
cp -R "$here/demo/." "$demo"
# One that a server started by hand in the demo project left behind.
rm -f "$demo/.nrepl-port"
cd "$demo"

path="$(dirname "$(command -v nvim)"):$(dirname "$(command -v bb)"):/usr/bin:/bin"
in_demo=(
  env -i \
    PATH="$path" \
    HOME="$work/home" \
    XDG_CONFIG_HOME="$work/home/.config" \
    XDG_DATA_HOME="$work/home/.local/share" \
    XDG_STATE_HOME="$work/home/.local/state" \
    XDG_CACHE_HOME="$work/home/.cache" \
    CIDER_NVIM="$repo" \
    CAST_WIDTH="${CAST_WIDTH:-96}" \
    CAST_HEIGHT="${CAST_HEIGHT:-28}" \
    LANG=en_US.UTF-8 \
    PS1='$ ' \
    BASH_SILENCE_DEPRECATION_WARNING=1
)

# The server stops with the script, however it ends.
server=
cleanup() {
  if [ -n "$server" ]; then
    kill "$server" 2> /dev/null || true
    wait "$server" 2> /dev/null || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT
"${in_demo[@]}" bb nrepl-server localhost:0 > "$work/server.log" 2>&1 &
server=$!
until [ -s .nrepl-port ]; do
  kill -0 "$server" 2> /dev/null || { cat "$work/server.log"; exit 1; }
  sleep 0.2
done

"${in_demo[@]}" python3 -I "$here/record.py" "$tape" "$out"
