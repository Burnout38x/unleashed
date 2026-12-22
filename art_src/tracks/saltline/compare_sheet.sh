#!/bin/sh
# Before next to after, one picture per tier and spot (ffmpeg):
#   sh compare_sheet.sh <before dir> <after dir> <out dir>
set -e
mkdir -p "$3"
for a in "$2"/*.png; do
  n=$(basename "$a")
  b="$1/$n"
  [ -f "$b" ] || continue
  ffmpeg -loglevel error -y -i "$b" -i "$a" -filter_complex "[0]scale=960:-2[x];[1]scale=960:-2[y];[x][y]hstack" "$3/$n"
done
