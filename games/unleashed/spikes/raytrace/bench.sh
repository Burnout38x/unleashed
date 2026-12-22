#!/bin/zsh
# Runs every configuration of the spike scene twice and appends RT_RESULT lines to bench_results.txt.
# Usage: zsh bench.sh   (from this folder). Keep the Godot window visible and the Mac on power.
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
PROJ="$(cd ../../../.. && pwd)"
OUT="$(pwd)/bench_results.txt"
echo "# $(date -u +%Y-%m-%dT%H:%M:%SZ) $($GODOT --version)" >> "$OUT"
for rep in 1 2 3; do
  for res in 1080 2160; do
    for look in base high; do
      for rt in off sw; do
        "$GODOT" --path "$PROJ" --disable-vsync res://games/unleashed/spikes/raytrace/rt_scene.tscn -- res=$res look=$look rt=$rt warmup=240 frames=300 2>&1 | grep -E 'RT_RESULT|ERROR' | sed "s/^/rep=$rep /" >> "$OUT"
      done
    done
  done
done
