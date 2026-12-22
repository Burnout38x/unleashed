#!/bin/zsh
# Isolates the cost of one ray traced reflection pass: runs the pass 10 and 20 times per
# frame (keeps the GPU at full clock); cost of one pass = (T20 - T10) / 10.
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
PROJ="$(cd ../../../.. && pwd)"
OUT="$(pwd)/bench_pass_results.txt"
echo "# $(date -u +%Y-%m-%dT%H:%M:%SZ) $($GODOT --version)" >> "$OUT"
for rep in 1 2 3; do
  for res in 1080 2160; do
    for n in 10 20; do
      "$GODOT" --path "$PROJ" --disable-vsync res://games/unleashed/spikes/raytrace/rt_scene.tscn -- res=$res look=base rt=sw repeat=$n warmup=120 frames=200 out=_repeat_tmp.png 2>&1 | grep -E 'RT_RESULT|ERROR' | sed "s/^/rep=$rep /" >> "$OUT"
    done
  done
done
rm -f shots/_repeat_tmp.png
