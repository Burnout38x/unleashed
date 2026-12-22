#!/bin/zsh
# sf_make.sh <src> <car_id>: a ready made car from art_src/cars/sketchfab/<src>/ into the game. One heavy process at a time.
set -e
SRC=${1:?src}; CAR=${2:?car id}; T=${0:A:h}; U=${T:h:h:h:h}; W="$U/art_src/cars/generated/work/$SRC"
BL=/Applications/Blender.app/Contents/MacOS/Blender; GD=/Applications/Godot.app/Contents/MacOS/Godot
mkdir -p "$W"
"$BL" -b --factory-startup --python-exit-code 1 -P "$T/sf_build.py" -- "$SRC" "$CAR" > "$W/build_log.txt" 2>&1 || { grep -E 'Error|File "' "$W/build_log.txt" | tail -8; exit 1; }
grep -E 'LEVEL|size w|failed|missed' "$W/build_log.txt" | cut -c1-200
mkdir -p "$U/games/unleashed/models/$CAR"
# a car the game already draws (cars/look_map.json) is only replaced by a build that passes its test
LIVE=0; grep -q "\"look\": \"$CAR\"" "$U/games/unleashed/cars/look_map.json" && LIVE=1
if [ $LIVE = 1 ]; then
  rm -rf "$W/last_good"; mkdir -p "$W/last_good"
  cp -p "$U/games/unleashed/models/$CAR"/* "$W/last_good/"; cp -p "$U/games/unleashed/cars/$CAR.json" "$W/last_good.json"
fi
for f in "$W/staging/$CAR"/*; do mv -f "$f" "$U/games/unleashed/models/$CAR/"; done
python3 "$T/sf_look.py" "$SRC" "$CAR"
cd "$U"
"$GD" --headless --path . --import > "$W/import_log.txt" 2>&1 || true
python3 "$U/art_src/cars/copy_imports.py" "$CAR"
"$GD" --headless --path . --import >> "$W/import_log.txt" 2>&1 || true
"$GD" --headless --path . --script res://games/unleashed/tests/car_model_test.gd -- --car "$CAR" > "$W/test_log.txt" 2>&1 || true
grep -E "^  |CARGEN" "$W/test_log.txt" | tail -30
if [ $LIVE = 1 ] && ! grep -q "CARGEN PASS" "$W/test_log.txt"; then
  rm -rf "$W/failed"; mkdir -p "$W/failed"; cp -p "$U/games/unleashed/models/$CAR"/* "$W/failed/"
  cp -p "$W/last_good"/* "$U/games/unleashed/models/$CAR/"; cp -p "$W/last_good.json" "$U/games/unleashed/cars/$CAR.json"
  "$GD" --headless --path . --import >> "$W/import_log.txt" 2>&1 || true
  echo "NOT SHIPPED: $CAR is in the game, so the last good version is back; this build is in $W/failed"; exit 1
fi
