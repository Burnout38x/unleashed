#!/bin/sh
# Runs the named game tests one at a time and prints one verdict line for each, nothing else.
# Use:  tools/verify.sh race_test wiring_test        headless
#       tools/verify.sh -w menu_test join_test       with a small window (tests marked needs-window)
#       tools/verify.sh car_gen_test:gen_wedge       text after the colon is passed as "-- --car <text>"
# Exit code 0 when every test passed.
# Queue: at most VERIFY_SLOTS engines (default 4) run through this script on the whole Mac at once, so
# several builders can call it together; a waiting test starts its time limit only when it gets a slot.
U="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
SLOTS="${VERIFY_SLOTS:-4}"
Q="${TMPDIR:-/tmp}/unleashed-verify-slots"
mkdir -p "$Q"
SLOT=""
release() { if [ -n "$SLOT" ]; then rm -f "$SLOT"; SLOT=""; fi; }
take() {
  while :; do
    i=1
    while [ "$i" -le "$SLOTS" ]; do
      f="$Q/$i"
      if (set -C; echo $$ > "$f") 2>/dev/null; then SLOT="$f"; return; fi
      p="$(cat "$f" 2>/dev/null)"
      if [ -n "$p" ] && ! kill -0 "$p" 2>/dev/null; then rm -f "$f"; fi
      i=$((i+1))
    done
    sleep 2
  done
}
trap release EXIT
trap 'exit 130' INT TERM
MODE="--headless"
if [ "$1" = "-w" ]; then MODE="--resolution 640x360 --position 40,40"; shift; fi
fail=0
for item in "$@"; do
  t="${item%%:*}"; arg=""
  case "$item" in *:*) arg="${item#*:}";; esac
  take
  if [ -n "$arg" ]; then
    out="$(nice -n 5 timeout 560 "$GODOT" $MODE --path "$U" --script "res://games/unleashed/tests/$t.gd" -- --car "$arg" 2>&1)"
  else
    out="$(nice -n 5 timeout 560 "$GODOT" $MODE --path "$U" --script "res://games/unleashed/tests/$t.gd" 2>&1)"
  fi
  release
  line="$(printf '%s\n' "$out" | grep -E '^[A-Z]+ (PASS|FAIL)' | tail -1 | cut -c1-160)"
  bad="$(printf '%s\n' "$out" | grep -E 'SCRIPT ERROR|Parse Error' | head -1 | cut -c1-160)"
  if [ -z "$line" ]; then echo "$item: NO VERDICT LINE"; fail=1
  elif [ -n "$bad" ]; then echo "$item: $line  BUT $bad"; fail=1
  else echo "$item: $line"; case "$line" in *FAIL*) fail=1;; esac
  fi
done
exit $fail
