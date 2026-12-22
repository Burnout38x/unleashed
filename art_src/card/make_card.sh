#!/bin/sh
# Rebuilds the launcher card's hero model and sky from the game's current files, then
# checks every card file against the launcher's limits (launcher/core/catalog.gd).
# Usage: art_src/card/make_card.sh [--cover]
#   --cover also renders the cover again in the game (needs a window and Godot; the
#   machine runs one heavy process at a time, so nothing else heavy should be running).
# The old card is kept in art_src/card/old/ (copy it back to card/ to undo).
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
U="$(cd "$HERE/../.." && pwd)"
CARD="$U/card"
PY="$(ls /Applications/Blender.app/Contents/Resources/*/python/bin/python3.* | head -n 1)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"

"$PY" "$HERE/make_card_hero.py"
# 1.0: the game's own sky values (brighter ones made the launcher's cut onto the Vault jump
# in brightness past tests/test_hero_motion.gd's limit: 12.3 at 1.5, 11.3 at 1.0, limit 12)
"$PY" "$HERE/make_card_sky.py" --scale=1.0

if [ "${1:-}" = "--cover" ]; then
	tmp="$(mktemp -d)"
	"$GODOT" --resolution 2880x1620 --path "$U" --script res://art_src/card/cover_shot.gd -- \
		--tier ultra --out "$tmp" >"$tmp/log.txt" 2>&1
	grep -q "COVER SAVED" "$tmp/log.txt" || { tail -n 20 "$tmp/log.txt"; echo "CARD FAIL cover not rendered"; exit 1; }
	cp "$tmp/cover_cover.png" "$HERE/cover_render_2880.png"
	ffmpeg -v error -y -i "$tmp/cover_cover.png" -vf "scale=1920:1080:flags=lanczos" \
		-pix_fmt yuvj420p -q:v 2 "$CARD/cover.jpg"
	rm -rf "$tmp"
fi

# The launcher's limits: every file of the card together, the cover, the sky's picture size.
total=0
for f in "$CARD"/*; do total=$((total + $(wc -c < "$f"))); done
cover=$(wc -c < "$CARD/cover.jpg")
sky_size="$(head -c 512 "$CARD/sky.hdr" | grep -a -o -E '^-Y [0-9]+ \+X [0-9]+')"
echo "CARD total $total of 8388608 bytes; hero $(wc -c < "$CARD/hero.glb"), sky $(wc -c < "$CARD/sky.hdr") ($sky_size), cover $cover of 524288, props $(wc -c < "$CARD/props.glb")"
[ "$total" -le 8388608 ] || { echo "CARD FAIL over the 8 MiB card limit"; exit 1; }
[ "$cover" -le 524288 ] || { echo "CARD FAIL cover over 512 KiB"; exit 1; }
echo "CARD PASS"
