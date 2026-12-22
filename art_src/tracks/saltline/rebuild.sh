#!/bin/sh
# Rebuilds Saltline end to end from its sources: every texture it owns (not
# the sky, which is the lighting builder's), both scene variants, the
# materials (with the photoreal road and ground, make_real.py), the Godot
# import and track.json, then the hidden shortcuts' data (shortcuts.py json,
# design in SHORTCUTS.md). Captures of the six chase height spots on every
# tier: sh capture_spots.sh <dir>
#   sh rebuild.sh            everything (about two minutes; the cards render in Cycles)
#   sh rebuild.sh quick      skip the textures
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$(cd "$HERE/../../.." && pwd)"
if [ -z "$BLENDER" ]; then
  if [ -x /Applications/Blender.app/Contents/MacOS/Blender ]; then BLENDER=/Applications/Blender.app/Contents/MacOS/Blender
  else BLENDER=/opt/homebrew/bin/blender; fi
fi
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
if [ "$1" != "quick" ]; then
  "$BLENDER" -b --factory-startup --python "$HERE/make_textures.py" -- all | grep -E "wrote|SKY|Error"
fi
"$BLENDER" -b --factory-startup --python "$HERE/build_saltline.py" -- both | grep -E "VARIANT|wrote|no turbine|ponds|shortcuts|place.json|WARNING|Error|Traceback|line [0-9]"
# the photoreal layer: 4k road scans, the ground scan, the lap map (ffmpeg)
if [ "$1" != "quick" ]; then python3 "$HERE/make_real.py" all | grep -E "wrote|Error|Traceback"; else python3 "$HERE/make_real.py" lap | grep -E "wrote|Error"; fi
python3 "$HERE/write_materials.py"
"$GODOT" --headless --path "$PROJECT" --import 2>&1 | grep -E "ERROR|track import" || true
"$GODOT" --headless --path "$PROJECT" --script res://games/unleashed/tools/track_import/setup_imports.gd -- saltline 2>&1 | grep -E "ERROR|setup_imports"
# the lap map is data (road width, rubber, grid), not a picture: setup_imports
# makes it block compressed with its alpha border "fixed", which smears the
# grid texels' road width over the lap and turns the road edge dust inwards.
# Keep it lossless, unmipped and untouched.
python3 - "$PROJECT/games/unleashed/tracks/saltline/textures/road_lap.png.import" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
for k, v in (("compress/mode", "0"), ("mipmaps/generate", "false"), ("process/fix_alpha_border", "false"),
             ("detect_3d/compress_to", "0")):
    s = re.sub(r"(?m)^%s=.*$" % re.escape(k), "%s=%s" % (k, v), s)
open(p, "w").write(s)
print("road_lap.png kept lossless")
PY
"$GODOT" --headless --path "$PROJECT" --import 2>&1 | grep -E "ERROR|track import" || true
"$GODOT" --headless --path "$PROJECT" --script res://games/unleashed/tools/track_import/import_track.gd -- saltline 2>&1 | grep -E "ERROR|import_track"
# the hidden shortcuts: their lines, floors, speed profiles and put back
# points into track.json (the import above writes it fresh)
python3 "$HERE/shortcuts.py" json
