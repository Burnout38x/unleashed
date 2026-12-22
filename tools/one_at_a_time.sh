#!/bin/sh
# Runs one heavy command (a Blender build, bake or render) in one of two slots shared by the whole Mac.
# Use:  tools/one_at_a_time.sh sh art_src/tracks/lowtide/rebuild.sh
# The first slot starts at 35% free memory or more; the second only at 60% or more, so two large
# builds never start together on a full Mac. It waits for its turn; after 20 minutes of low memory it
# starts anyway in the first slot.
# A job that runs too long is stopped so it cannot block the queue: 15 minutes for a Godot command, 60
# minutes for anything else. Set HEAVY_MAX_S (seconds) to allow more for one job.
L="${TMPDIR:-/tmp}/unleashed-heavy-slot"
free() { memory_pressure | tail -1 | grep -oE '[0-9]+'; }
S=""
grab() {
  if (set -C; echo $$ > "$1") 2>/dev/null; then S="$1"; return 0; fi
  p="$(cat "$1" 2>/dev/null)"
  if [ -n "$p" ] && ! kill -0 "$p" 2>/dev/null; then rm -f "$1"; fi
  return 1
}
trap '[ -n "$S" ] && rm -f "$S"' EXIT
trap 'exit 130' INT TERM
while :; do
  if grab "$L"; then break; fi
  if [ "$(free)" -ge 60 ] && grab "$L-2"; then break; fi
  sleep 4
done
n=0
while [ "$(free)" -lt 35 ] && [ "$n" -lt 240 ]; do sleep 5; n=$((n+1)); done
case "$1 $2 $3 $4" in *Godot*) MAX=900 ;; *) MAX=3600 ;; esac
MAX="${HEAVY_MAX_S:-$MAX}"
timeout -k 10 "$MAX" nice -n 5 "$@"
rc=$?
[ "$rc" -eq 124 ] && echo "one_at_a_time: stopped after $MAX seconds: $*" >&2
exit "$rc"
