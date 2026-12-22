"""Makes Unleashed's music from code: a race loop in two layers and a menu bed.

Run:  python3 art_src/audio/make_music.py
Race: 140 bpm, A minor, 8 bars (Am F C G Am F G E), 604800 samples at 44.1 kHz,
so the base and intensity layers are exactly the same length and can be mixed
live. Menu: 105 bpm, 8 bars (Am7 Fmaj7 Cmaj7 G6, twice). Every note's tail that
runs past the loop end is wrapped to the start, so the seams are clean.
Original material: a common chord progression and simple patterns, no known tune.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from synth import *  # noqa: E402,F401,F403

RAW = os.path.join(os.path.dirname(os.path.abspath(__file__)), "raw")


def kick(level=1.0):
    n = secs(0.35)
    f = lambda i: 48 + 110 * math.exp(-i / (0.03 * SR))
    v = mul(osc(n, 0, "sine", freq_fn=f), env_exp(n, 0.12, 0.001))
    click = mul(biquad(noise(secs(0.01), 5), "hp", 2000), env_exp(secs(0.01), 0.002))
    return gain(mix(v, gain(click, 0.3)), level)


def hat(dur, seed, tau):
    n = secs(dur)
    return mul(biquad(noise(n, seed), "hp", 7000, 0.7), env_exp(n, tau, 0.0005))


def snare(seed=9):
    n = secs(0.25)
    body = mul(osc(n, 0, "sine", freq_fn=lambda i: 190 + 60 * math.exp(-i / 300.0)), env_exp(n, 0.05))
    nz = mul(biquad(noise(n, seed), "bp", 3500, 0.6), env_exp(n, 0.08))
    return mix(gain(body, 0.7), nz)


def saw_note(freq, dur, fc, a=0.01, d=0.1, s=0.7, r=0.08, det=1.0):
    n = secs(dur)
    v = mul(osc(n, freq * det, "saw"), env_adsr(n, a, d, s, r))
    return biquad(v, "lp", fc, 0.9)


def pluck(freq, dur, tau=0.18):
    n = secs(dur)
    return mul(partials(n, freq, [(1, 1), (2, 0.35), (3, 0.12)], [tau, tau * 0.6, tau * 0.4]), env_exp(n, 10, 0.002))


def put(l, r, src, at, gl, gr=None):
    place(l, src, at, gl, wrap=True)
    place(r, src, at, gl if gr is None else gr, wrap=True)


# chord tones as MIDI numbers (root position triads around middle C)
RACE_CHORDS = [(57, 60, 64), (53, 57, 60), (48, 52, 55), (55, 59, 62), (57, 60, 64), (53, 57, 60), (55, 59, 62), (52, 56, 59)]


def race_layers():
    spb = 18900  # 140 bpm
    n = spb * 32
    bl, br, il, ir = zeros(n), zeros(n), zeros(n), zeros(n)
    k = kick()
    h_closed = hat(0.05, 3, 0.012)
    h_open = hat(0.2, 4, 0.07)
    sn = snare()
    cache = {}
    for bar, chord in enumerate(RACE_CHORDS):
        b0 = bar * 4 * spb
        root = chord[0] - 24 if chord[0] >= 52 else chord[0] - 12
        # --- base: kick, offbeat hat, bass 8ths, pad
        for beat in range(4):
            put(bl, br, k, b0 + beat * spb, 0.9)
            put(bl, br, h_closed, b0 + beat * spb + spb // 2, 0.18, 0.26)
        for e in range(8):
            m = root + (12 if e in (2, 6) else 0)
            key = ("bass", m)
            if key not in cache:
                cache[key] = saw_note(note_hz(m), 60.0 / 140 / 2 * 0.9, 700, 0.003, 0.08, 0.6, 0.03)
            put(bl, br, cache[key], b0 + e * spb // 2, 0.35)
        for m in chord:
            for det, dst in ((0.996, bl), (1.004, br)):
                key = ("pad", m, det)
                if key not in cache:
                    cache[key] = saw_note(note_hz(m), 4 * 60.0 / 140, 1100, 0.15, 0.4, 0.7, 0.3, det)
                place(dst, cache[key], b0, 0.09, wrap=True)
        # --- intensity: snare 2 and 4, 16th hats, open hat, 16th arp
        for beat in (1, 3):
            put(il, ir, sn, b0 + beat * spb, 0.45)
        for s16 in range(16):
            at = b0 + s16 * spb // 4
            put(il, ir, h_closed, at, 0.1 if s16 % 2 else 0.14, 0.16 if s16 % 2 else 0.2)
            seq = [0, 1, 2, 1, 2, 0, 2, 1]
            m = chord[seq[s16 % 8]] + 12 + (12 if s16 in (6, 14) else 0)
            key = ("arp", m)
            if key not in cache:
                v = mul(osc(secs(0.12), note_hz(m), "square"), env_exp(secs(0.12), 0.05, 0.002))
                cache[key] = biquad(v, "lp", 2600, 0.8)
            pan = 0.7 if s16 % 2 else 1.0
            put(il, ir, cache[key], at, 0.12 * pan, 0.12 * (1.7 - pan))
        put(il, ir, h_open, b0 + 3 * spb + spb // 2, 0.12, 0.16)
        # a riser in the last bar of each half
        if bar in (3, 7):
            rs = sweep_noise_loop(4 * spb, 7 + bar)
            put(il, ir, rs, b0, 0.12)
    return (bl, br), (il, ir)


def sweep_noise_loop(n, seed):
    v = biquad(noise(n, seed), "bp", 500, 1.2, fc_fn=lambda i: 500 * (12 ** (i / n)))
    return mul(v, env_points(n, [(0, 0), (0.9, 1), (1, 0)]))


MENU_CHORDS = [(57, 60, 64, 67), (53, 57, 60, 64), (48, 52, 55, 59), (55, 59, 62, 64)] * 2


def menu_bed():
    spb = 25200  # 105 bpm
    n = spb * 32
    l, r = zeros(n), zeros(n)
    k = kick(0.6)
    sh = hat(0.08, 13, 0.025)
    cache = {}
    for bar, chord in enumerate(MENU_CHORDS):
        b0 = bar * 4 * spb
        put(l, r, k, b0, 0.6)
        put(l, r, k, b0 + 2 * spb, 0.5)
        for e in range(8):
            put(l, r, sh, b0 + e * spb // 2, 0.06 if e % 2 == 0 else 0.1, 0.1 if e % 2 == 0 else 0.06)
        for m in chord:
            for det, dst in ((0.995, l), (1.005, r)):
                key = ("pad", m, det)
                if key not in cache:
                    cache[key] = saw_note(note_hz(m), 4 * 60.0 / 105 + 0.3, 900, 0.6, 0.6, 0.8, 0.8, det)
                place(dst, cache[key], b0, 0.07, wrap=True)
        bass = chord[0] - 24 if chord[0] >= 52 else chord[0] - 12
        key = ("bass", bass)
        if key not in cache:
            cache[key] = saw_note(note_hz(bass), 2 * 60.0 / 105, 400, 0.02, 0.2, 0.7, 0.2)
        put(l, r, cache[key], b0, 0.3)
        put(l, r, cache[key], b0 + 2 * spb, 0.25)
        order = [0, 2, 1, 3, 2, 1, 3, 2]
        for e in range(8):
            m = chord[order[e]] + 12
            key = ("pluck", m)
            if key not in cache:
                cache[key] = pluck(note_hz(m), 0.6)
            put(l, r, cache[key], b0 + e * spb // 2, 0.16 if e % 2 else 0.1, 0.1 if e % 2 else 0.16)
    return l, r


def scale_and_write(name, chans, g):
    out = []
    for c in chans:
        out.append(normalise([v * g for v in c], 20 * math.log10(max(1e-9, (sum((v * g) ** 2 for v in c) / len(c)) ** 0.5)), "whole"))
    p = os.path.join(RAW, name + ".wav")
    write_wav(p, out)
    print("made", p, flush=True)


if __name__ == "__main__":
    os.makedirs(RAW, exist_ok=True)
    base, inten = race_layers()
    both = [a + b for a, b in zip(base[0], inten[0])] + [a + b for a, b in zip(base[1], inten[1])]
    g = 10 ** ((-17.0 - rms_db(both)) / 20.0)
    scale_and_write("music_race_base", base, g)
    scale_and_write("music_race_intensity", inten, g)
    menu = menu_bed()
    gm = 10 ** ((-20.0 - rms_db(menu[0] + menu[1])) / 20.0)
    scale_and_write("music_menu", menu, gm)
