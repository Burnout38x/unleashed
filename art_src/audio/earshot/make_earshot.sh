#!/bin/sh
# The earshot renders some Unleashed sounds are built from (earshot is free for any
# use, no credit needed). Run from art_src/audio/earshot. earshot's own cookbook
# recipes are deterministic per call; the takes kept are the files in this folder.
E=~/.creator-tools/earshot/venv/bin/earshot
$E make --sound boom/door -o es_contact_light.wav
$E make --sound impact/car -o es_contact_mid.wav
$E make --sound tyres/screech -o es_screech.wav
$E make "a short violent car crash crunch, crumpling metal" -o es_crash_a.wav
$E make "a car crash, metal crunching and crumpling with a heavy impact" --n 3 -o es_crunch.wav   # take 3 kept as es_crash_b.wav
$E make "a deep cinematic bass drop boom" --n 2 -o es_dropx.wav                                  # take 1 (fall/sub) kept as es_drop.wav
mkdir -p m
for f in es_*.wav; do ffmpeg -v error -y -i "$f" -ac 1 -ar 44100 "m/$f"; done
