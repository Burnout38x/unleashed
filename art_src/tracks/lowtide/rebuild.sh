#!/bin/sh
# Rebuilds Lowtide Quarter end to end from its sources: the textures it owns,
# both scene variants, the light map, the materials, the Godot import and
# track.json. One heavy process at a time (Blender, then Godot).
#   sh rebuild.sh            everything
#   sh rebuild.sh quick      skip the textures
#   sh rebuild.sh scenes     only the scenes, materials, import and track.json
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$(cd "$HERE/../../.." && pwd)"
if [ -z "$BLENDER" ]; then
  if [ -x /Applications/Blender.app/Contents/MacOS/Blender ]; then BLENDER=/Applications/Blender.app/Contents/MacOS/Blender
  else BLENDER=/opt/homebrew/bin/blender; fi
fi
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
if [ "$1" != "quick" ] && [ "$1" != "scenes" ]; then
  "$BLENDER" -b --factory-startup --python "$HERE/make_textures.py" -- all 2>&1 | grep -E "wrote|Error|Traceback|line [0-9]"
fi
"$BLENDER" -b --factory-startup --python "$HERE/build_lowtide.py" -- both 2>&1 | grep -E "VARIANT|wrote|collision|WARNING|Error|Traceback|line [0-9]"
"$BLENDER" -b --factory-startup --python "$HERE/make_lightmap.py" 2>&1 | grep -E "wrote|Error|Traceback"
python3 "$HERE/write_materials.py"
"$GODOT" --headless --path "$PROJECT" --import 2>&1 | grep -E "ERROR|track import" || true
"$GODOT" --headless --path "$PROJECT" --script res://games/unleashed/tools/track_import/setup_imports.gd -- lowtide 2>&1 | grep -E "ERROR|setup_imports"
python3 "$HERE/fix_imports.py"
"$GODOT" --headless --path "$PROJECT" --import 2>&1 | grep -E "ERROR|track import" || true
"$GODOT" --headless --path "$PROJECT" --script res://games/unleashed/tools/track_import/import_track.gd -- lowtide 2>&1 | grep -E "ERROR|import_track"
python3 "$HERE/finish_json.py"
