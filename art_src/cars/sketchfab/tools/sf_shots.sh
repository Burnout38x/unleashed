#!/bin/zsh
# sf_shots.sh <car_id> <tag> [shots]: showroom pictures of a car and one sheet, build-sf/<car>/<tag>.png
CAR=$1; TAG=$2; SH=${3:-front34,rear34,side,wheel}; U=${0:A:h:h:h:h:h}; O="$U/build-sf/$CAR"; mkdir -p "$O"; cd "$U"
timeout 300 /Applications/Godot.app/Contents/MacOS/Godot --path . --resolution 1280x720 ${REN:+--rendering-method} ${REN:-} --script res://games/unleashed/cars/showroom_check.gd -- --car $CAR --tag $TAG --out "$O" --shots $SH ${=EXTRA:-} 2>&1 | grep -E "SHOWROOM DONE|SCRIPT ERROR" | sort | uniq -c
L=(); n=0; for s in ${(s:,:)SH}; do L+=(-i "$O/${CAR}_${TAG}_$s.png"); n=$((n+1)); done
C=""; for i in $(seq 0 $((n-1))); do C+="[$i]crop=iw*0.62:ih*0.62:iw*0.19:ih*0.22,scale=960:-2[v$i];"; done
[[ $n == 4 ]] && ffmpeg -v error -y "${L[@]}" -filter_complex "${C}[v0][v1]hstack[a];[v2][v3]hstack[b];[a][b]vstack" -frames:v 1 "$O/$TAG.png"; ls "$O/$TAG.png"
