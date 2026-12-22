#!/bin/zsh
# Rebuilds the five generated cars in turn (one heavy job: run it through tools/one_at_a_time.sh).
TOOLS=${0:A:h}
for c in blade_trial_01:blade_gt wedge_01:gen_wedge rosso_01:gen_rosso coupe_01:gen_coupe volt_01:gen_volt; do
  s=${c%%:*}; id=${c##*:}
  "$TOOLS/make_gen_car.sh" $s $id > "$TOOLS/../work/make_$id.txt" 2>&1
  echo "$id: $(grep -E 'CARGEN' "$TOOLS/../work/make_$id.txt")"
done
