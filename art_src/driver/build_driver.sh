#!/bin/sh
# Rebuilds the driver model and imports it:  sh art_src/driver/build_driver.sh   (from U)
# Blender writes games/unleashed/models/driver/driver.glb and driver_rig.json; Godot imports them.
# Both heavy steps go through tools/one_at_a_time.sh.
set -e
U="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$U"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
tools/one_at_a_time.sh "$BLENDER" -b --factory-startup --python-exit-code 1 -P art_src/driver/make_driver.py -- games/unleashed/models/driver 2>&1 | grep -E "\[driver\]|Error|Traceback" || true
for f in games/unleashed/models/driver/*.import; do [ -f "$f" ] && grep -q "valid=false" "$f" && rm "$f"; done
tools/one_at_a_time.sh "$GODOT" --headless --path . --import > /dev/null 2>&1 || true
ls -la games/unleashed/models/driver
