#!/bin/sh
# Rebuilds the Terrace Pass end to end from its sources: the textures it
# owns, both scene variants, the materials, the Godot import and track.json.
# One heavy process at a time (Blender, then Godot); run it through
# tools/one_at_a_time.sh:
#   tools/one_at_a_time.sh sh art_src/tracks/terrace/rebuild.sh            everything
#   tools/one_at_a_time.sh sh art_src/tracks/terrace/rebuild.sh quick      skip the textures
#   tools/one_at_a_time.sh sh art_src/tracks/terrace/rebuild.sh stage1     the lap and simple shapes only
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$(cd "$HERE/../../.." && pwd)"
if [ -z "$BLENDER" ]; then
  if [ -x /Applications/Blender.app/Contents/MacOS/Blender ]; then BLENDER=/Applications/Blender.app/Contents/MacOS/Blender
  else BLENDER=/opt/homebrew/bin/blender; fi
fi
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
STAGE=stage2
if [ "$1" = "stage1" ]; then STAGE=stage1; fi
if [ "$1" != "quick" ] && [ "$1" != "stage1" ] && [ -f "$HERE/make_textures.py" ]; then
  "$BLENDER" -b --factory-startup --python "$HERE/make_textures.py" -- all 2>&1 | grep -E "wrote|Error|Traceback|line [0-9]"
fi
"$BLENDER" -b --factory-startup --python "$HERE/build_terrace.py" -- both $STAGE 2>&1 | grep -E "VARIANT|wrote|collision|terrain|WARNING|Error|Traceback|line [0-9]"
if [ "$STAGE" != "stage1" ]; then
  "$BLENDER" -b --factory-startup --python "$HERE/make_lightmap.py" 2>&1 | grep -E "wrote|Error|Traceback"
  python3 "$HERE/write_materials.py"
fi
"$GODOT" --headless --path "$PROJECT" --import 2>&1 | grep -E "ERROR|track import" || true
"$GODOT" --headless --path "$PROJECT" --script res://games/unleashed/tools/track_import/setup_imports.gd -- terrace 2>&1 | grep -E "ERROR|setup_imports"
python3 "$HERE/fix_imports.py"
"$GODOT" --headless --path "$PROJECT" --import 2>&1 | grep -E "ERROR|track import" || true
"$GODOT" --headless --path "$PROJECT" --script res://games/unleashed/tools/track_import/import_track.gd -- terrace 2>&1 | grep -E "ERROR|import_track"
python3 "$HERE/finish_json.py"
