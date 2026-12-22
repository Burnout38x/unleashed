#!/bin/zsh
# Races with the generated cars: for each roster car drawn by a generated look
# (cars/look_map.json), the player in it and the other four on the racing line,
# on Saltline and Lowtide.
#   race_runs.sh            one lap to the results, headless (prints RACE_RUN lines),
#                           then a chase camera capture mid corner of each car on each
#                           track: build-gen/race/<car>_race_race_chase_<track>.png
# One Godot at a time.
TOOLS=${0:A:h}
U=${TOOLS:h:h:h:h}
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
CARS=(blade tempest lumen arc meridian)
OUT="$U/build-gen/race"
mkdir -p "$OUT"
cd "$U"
: > "$OUT/race_runs.txt"
for T in saltline lowtide; do
  for C in $CARS; do
    timeout 600 "$GODOT" --headless --fixed-fps 60 --path . --script res://games/unleashed/cars/showroom_check.gd -- \
      --car $C --shots race_chase --race-track $T --race-finish --lineup ${(j:,:)CARS} 2>&1 \
      | grep -E "RACE_RUN|SCRIPT ERROR|^ERROR" >> "$OUT/race_runs.txt"
  done
done
for T in saltline lowtide; do
  for C in $CARS; do
    timeout 300 "$GODOT" --path . --resolution 960x540 --script res://games/unleashed/cars/showroom_check.gd -- \
      --car $C --tag race --out "$OUT" --shots race_chase --race-track $T --lineup ${(j:,:)CARS} 2>&1 \
      | grep -E "^SHOT" >> "$OUT/race_runs.txt"
  done
done
cat "$OUT/race_runs.txt"
