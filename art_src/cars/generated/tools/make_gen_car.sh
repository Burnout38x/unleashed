#!/bin/zsh
# Turns a generated car body into a game ready car, in one go.
#   make_gen_car.sh <src_id> <car_id> [--fast] [--no-test]
# <src_id>: art_src/cars/generated/<src_id>/<src_id>.glb (read only by Blender's importer)
#           with optional hints in art_src/cars/generated/hints/<src_id>.json
# <car_id>: the look id written: games/unleashed/models/<car_id>/ and games/unleashed/cars/<car_id>.json
# Runs one heavy process at a time (Blender, then Godot), never two.
set -e
SRC=${1:?src id}
CAR=${2:?car id}
shift 2
FAST=""
TEST=1
for a in "$@"; do
  [[ "$a" == "--fast" ]] && FAST="--fast"
  [[ "$a" == "--no-test" ]] && TEST=0
done
TOOLS=${0:A:h}
U=${TOOLS:h:h:h:h}
BLENDER=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
WORK="$TOOLS/../work/$SRC"
mkdir -p "$WORK"
# the Mac is shared: before each heavy step, wait (up to 10 minutes) while less than 20 % of memory is free
mem_wait() {
  for i in {1..60}; do
    FREE=$(memory_pressure 2>/dev/null | tail -1 | grep -oE '[0-9]+' | tail -1)
    [[ -z "$FREE" || $FREE -ge ${MEM_MIN:-20} ]] && return 0
    echo "   memory free ${FREE} %, waiting"
    sleep 10
  done
}
T0=$(date +%s)
echo "== 1 orient, scale, ground, read the parts"
mem_wait
"$BLENDER" -b --factory-startup --python-exit-code 1 -P "$TOOLS/gen_prep.py" -- "$SRC" > "$WORK/prep_log.txt" 2>&1
grep "\[gen\]" "$WORK/prep_log.txt" | grep -v "class \|badge like marks \[" || true
echo "== 2 to 6 split, clean, rebuild, bake, levels"
mem_wait
"$BLENDER" -b --factory-startup --python-exit-code 1 -P "$TOOLS/gen_build.py" -- "$SRC" "$CAR" $FAST > "$WORK/build_log.txt" 2>&1
grep "\[gen\].*\(LEVEL\|geometry\|denoised\|topology\|build done\)" "$WORK/build_log.txt" || true
# move the finished set into the game in one step per file (each a rename on the same disk)
STAGE="$WORK/staging/$CAR"
if [[ -d "$STAGE" ]] && ls "$STAGE"/*.glb >/dev/null 2>&1; then
  mkdir -p "$U/games/unleashed/models/$CAR"
  for f in "$STAGE"/*; do mv -f "$f" "$U/games/unleashed/models/$CAR/"; done
  rmdir "$STAGE"
fi
echo "== 7 look file and import settings"
python3 "$TOOLS/make_look.py" "$SRC" "$CAR"
cd "$U"
# an import that failed earlier (valid=false) is not retried by Godot: drop it so it imports again
for f in "$U/games/unleashed/models/$CAR/"*.import(N); do grep -q "valid=false" "$f" && rm "$f"; done
"$GODOT" --headless --path . --import > "$WORK/import_log.txt" 2>&1 || true
python3 "$U/art_src/cars/copy_imports.py" "$CAR"
"$GODOT" --headless --path . --import >> "$WORK/import_log.txt" 2>&1 || true
T1=$(date +%s)
echo "pipeline seconds: $((T1 - T0))"
if [[ $TEST == 1 ]]; then
  echo "== 8 test"
  "$GODOT" --headless --path . --script res://games/unleashed/tests/car_gen_test.gd -- --car "$CAR" 2>&1 | grep -E "^  |CARGEN" | tail -40
fi
