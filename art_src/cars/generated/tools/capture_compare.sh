#!/bin/zsh
# Showroom captures of a generated car beside a reference car, same cameras, both renderers.
#   capture_compare.sh <car_id> [<reference id, default blade>] [<shots>]
# Writes build-gen/<car>/<renderer>/<car>_cmp_<shot>.png (and the reference's), then
# side by side sheets build-gen/<car>/pair_<renderer>_<shot>.png. One Godot at a time.
set -e
CAR=${1:?car id}
REF=${2:-blade}
SHOTS=${3:-front34,rear34,side,wheel,night_lights}
TOOLS=${0:A:h}
U=${TOOLS:h:h:h:h}
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
BLENDER=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
OUT="$U/build-gen/$CAR"
mkdir -p "$OUT"
cd "$U"
for R in forward_plus gl_compatibility; do
  mkdir -p "$OUT/$R"
  for C in "$CAR" "$REF"; do
    timeout 300 "$GODOT" --path . --resolution 960x540 --rendering-method $R \
      --script res://games/unleashed/cars/showroom_check.gd -- --car $C --tag cmp --out "$OUT/$R" --shots $SHOTS \
      2>&1 | grep -E "SHOWROOM DONE|SCRIPT ERROR" || true
  done
  # both cars on Saltline's grid, chase camera distance and front three quarter (a first plain shot
  # puts the rig in the tree before the place shots, which need global transforms)
  timeout 300 "$GODOT" --path . --resolution 960x540 --rendering-method $R \
    --script res://games/unleashed/cars/showroom_check.gd -- --car $CAR --with $REF --tag grid --out "$OUT/$R" \
    --shots side,place_chase,place_front --tier $([[ $R == gl_compatibility ]] && echo low || echo high) \
    2>&1 | grep -E "SHOWROOM DONE|SCRIPT ERROR" || true
done
"$BLENDER" -b --factory-startup --python-exit-code 1 -P "$TOOLS/pair_sheets.py" -- "$OUT" "$CAR" "$REF" "$SHOTS" > /dev/null 2>&1 || true
ls "$OUT"
