#!/bin/zsh
# The rear and close ups of the five generated cars after a rebuild, and the before and
# after sheet: build-gen/rear/{before,after}/ and build-gen/rear/rear_before_after.png.
# Also chase camera captures in running races (960x540 and 1920x1080, LOD0) and the
# LOD1 chase view on the phone renderer: build-gen/rear/race/.
# Run it through tools/one_at_a_time.sh (it is one long heavy job).
TOOLS=${0:A:h}
U=${TOOLS:h:h:h:h}
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
BLENDER=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
LOOKS=(blade_gt gen_wedge gen_rosso gen_coupe gen_volt)
ROSTER=(blade tempest lumen arc meridian)
R="$U/build-gen/rear"
mkdir -p "$R/after" "$R/race"
cd "$U"
for C in $LOOKS; do
  timeout 300 "$GODOT" --path . --resolution 960x540 --script res://games/unleashed/cars/showroom_check.gd -- \
    --car $C --tag rear --out "$R/after" --shots side,place_chase,rear_low --tier high 2>&1 | grep -c "^SHOT"
  timeout 300 "$GODOT" --path . --resolution 960x540 --script res://games/unleashed/cars/showroom_check.gd -- \
    --car $C --tag close --out "$R/after" --shots paint_shade,glass_grazing 2>&1 | grep -c "^SHOT"
  # LOD1 at the chase camera: the phone renderer's Medium tier
  timeout 300 "$GODOT" --path . --resolution 960x540 --rendering-method gl_compatibility --script res://games/unleashed/cars/showroom_check.gd -- \
    --car $C --tag lod1 --out "$R/race" --shots side,place_chase --tier medium 2>&1 | grep -c "^SHOT"
done
for C in $ROSTER; do
  for RES in 960x540 1920x1080; do
    timeout 300 "$GODOT" --path . --resolution $RES --script res://games/unleashed/cars/showroom_check.gd -- \
      --car $C --tag race_$RES --out "$R/race" --shots race_chase --race-track saltline --lineup ${(j:,:)ROSTER} 2>&1 | grep "^SHOT" | sed 's/.*rear\/race\///'
  done
  timeout 300 "$GODOT" --path . --resolution 960x540 --script res://games/unleashed/cars/showroom_check.gd -- \
    --car $C --tag race_960x540 --out "$R/race" --shots race_chase --race-track lowtide --lineup ${(j:,:)ROSTER} 2>&1 | grep "^SHOT" | sed 's/.*rear\/race\///'
done
"$BLENDER" -b --factory-startup -P "$TOOLS/rear_sheet.py" -- "$R/before" "$R/after" "$R/rear_before_after.png" \
  ${(j:,:)LOOKS} rear_place_chase,rear_rear_low,close_paint_shade,close_glass_grazing > /dev/null 2>&1
ls -la "$R/rear_before_after.png"
