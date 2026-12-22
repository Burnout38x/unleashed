#!/bin/zsh
# make_some.sh <src:look> ... : rebuilds the named generated cars in turn (run through tools/one_at_a_time.sh).
TOOLS=${0:A:h}
for c in "$@"; do
  s=${c%%:*}; id=${c##*:}
  "$TOOLS/make_gen_car.sh" $s $id > "$TOOLS/../work/make_$id.txt" 2>&1
  echo "$id: $(grep -E 'CARGEN' "$TOOLS/../work/make_$id.txt")"
done
