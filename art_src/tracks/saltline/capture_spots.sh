#!/bin/sh
# Saves Saltline's six chase height spots on every tier, one Godot at a time.
#   sh capture_spots.sh <out dir> [tiers...]     (default: ultra high medium low)
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$(cd "$HERE/../../.." && pwd)"
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
OUT="$1"; shift
TIERS=${*:-"ultra high medium low"}
mkdir -p "$OUT"
for t in $TIERS; do
  case $t in low|medium) R="--rendering-method gl_compatibility";; *) R="";; esac
  timeout 300 "$GODOT" --path "$PROJECT" $R res://games/unleashed/tracks/saltline/preview.tscn -- --tier $t --spots "$OUT" 2>&1 | grep -E "saved|ERROR|SCRIPT" | head -20
done
