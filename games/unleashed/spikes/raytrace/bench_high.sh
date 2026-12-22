#!/bin/zsh
# Prices each feature of the "high" non ray traced look at 4K by switching it off alone.
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
PROJ="$(cd ../../../.. && pwd)"
OUT="$(pwd)/bench_high_results.txt"
echo "# $(date -u +%Y-%m-%dT%H:%M:%SZ) $($GODOT --version)" >> "$OUT"
for rep in 1 2; do
  for drop in none sdfgi ssr ssao,ssil fog soft probe; do
    "$GODOT" --path "$PROJ" --disable-vsync res://games/unleashed/spikes/raytrace/rt_scene.tscn -- res=2160 look=high rt=off drop=$drop warmup=200 frames=200 out=_drop_tmp.png 2>&1 | grep -E 'RT_RESULT|ERROR' | sed "s/^/rep=$rep /" >> "$OUT"
  done
done
rm -f shots/_drop_tmp.png
