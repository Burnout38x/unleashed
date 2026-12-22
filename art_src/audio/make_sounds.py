"""Makes every effect, loop and interface sound of Unleashed from code.

Run:  python3 art_src/audio/make_sounds.py [name ...]
Writes 16 bit WAV renders to art_src/audio/raw/. encode.py then turns them into
the shipped files and the manifest. Every sound is original: synthesis only,
no samples, no downloads. The seed of every random part is fixed, so a run
makes the same files again.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from synth import *  # noqa: E402,F401,F403

RAW = os.path.join(os.path.dirname(os.path.abspath(__file__)), "raw")

SOUNDS = {}
ES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "earshot", "m")


def es(name, start=0.0, end=None, fin=0.004, fout=0.05):
    """A piece of an earshot render (made by make_earshot.sh, 44.1 kHz mono copies in earshot/m)."""
    import struct
    import wave
    w = wave.open(os.path.join(ES, name + ".wav"))
    n = w.getnframes()
    x = struct.unpack("<%dh" % n, w.readframes(n))
    a = secs(start)
    b = n if end is None else min(n, secs(end))
    return fade_edges([v / 32768.0 for v in x[a:b]], fin, fout)


def loop_from(x, start, length, xfade):
    """A seamless loop cut from x: the tail past the loop end is crossfaded into its start."""
    a, L, F = secs(start), secs(length), secs(xfade)
    out = x[a:a + L]
    for i in range(F):
        t = i / F
        out[i] = x[a + i] * math.sqrt(t) + x[a + L + i] * math.sqrt(1.0 - t)
    return out


def sound(name, kind="oneshot", ch=1, target=-14.0, desc=""):
    def reg(fn):
        SOUNDS[name] = {"fn": fn, "kind": kind, "ch": ch, "target": target, "desc": desc}
        return fn
    return reg


def bell(freq, dur, bright=1.0, tau=0.5):
    n = secs(dur)
    p = [(1.0, 1.0), (2.0, 0.45 * bright), (2.76, 0.25 * bright), (4.07, 0.12 * bright), (5.4, 0.06 * bright)]
    d = [tau, tau * 0.6, tau * 0.4, tau * 0.25, tau * 0.18]
    return mul(partials(n, freq, p, d), env_exp(n, 10.0, 0.003))


def thump(freq, dur, tau=0.06, drop=0.5):
    n = secs(dur)
    f0 = freq
    return mul(osc(n, 0, "sine", freq_fn=lambda i: f0 * (1.0 + drop * math.exp(-i / (0.02 * SR)))), env_exp(n, tau, 0.001))


def noise_burst(dur, fc, q, tau, seed, kind="bp"):
    n = secs(dur)
    return mul(biquad(noise(n, seed), kind, fc, q), env_exp(n, tau, 0.001))


def sweep_noise(dur, f_from, f_to, q, pts, seed, kind="bp"):
    n = secs(dur)
    fn = lambda i: f_from * (f_to / f_from) ** (i / n)
    return mul(biquad(noise(n, seed), kind, f_from, q, fc_fn=fn), env_points(n, pts))


def metal(base, dur, seed, tau=0.25):
    r = random.Random(seed)
    n = secs(dur)
    ratios = [1.0, 2.41, 3.93, 5.37, 6.9, 8.6]
    pa = [(x * r.uniform(0.97, 1.03), 1.0 / (k + 1) ** 0.7) for k, x in enumerate(ratios)]
    d = [tau / (1 + 0.4 * k) for k in range(len(ratios))]
    return partials(n, base, pa, d)


def crackle(dur, density, seed, fc=2500):
    r = random.Random(seed)
    n = secs(dur)
    x = [0.0] * n
    for i in range(n):
        if r.random() < density:
            x[i] = r.uniform(-1, 1)
    return biquad(x, "bp", fc, 0.8)


# ======================= Charge, boost, Unleash =======================
# A minor key, to sit with the music. Cells climb E5, G#5 (tension), A5 (resolves).

@sound("chime_1", desc="Charge cell 1: bell on E5")
def _():
    return [comb_reverb(bell(note_hz(76), 0.55, 0.8, 0.35), wet=0.2, tail=0.3)]


@sound("chime_2", desc="Charge cell 2: bell on G sharp 5, the leading tone")
def _():
    return [comb_reverb(bell(note_hz(80), 0.55, 0.9, 0.35), wet=0.2, tail=0.3)]


@sound("chime_3", desc="Charge cell 3: A5 with E6 and A6 above, the resolve")
def _():
    a = bell(note_hz(81), 1.0, 1.0, 0.6)
    b = place(zeros(secs(1.0)), bell(note_hz(88), 0.9, 0.6, 0.45), secs(0.04), 0.5)
    c = place(zeros(secs(1.0)), bell(note_hz(93), 0.85, 0.5, 0.4), secs(0.08), 0.35)
    return [comb_reverb(mix(a, b, c), wet=0.25, tail=0.4)]


@sound("boost_on", desc="Boost: low thump and rising jet hiss")
def _():
    n = secs(0.8)
    jet = sweep_noise(0.8, 500, 4000, 1.2, [(0, 0), (0.1, 1), (0.5, 0.8), (1, 0)], 11)
    tone = mul(osc(n, 0, "saw", freq_fn=lambda i: 90 + 140 * i / n), env_points(n, [(0, 0), (0.08, 0.5), (0.6, 0.3), (1, 0)]))
    tone = lp1(tone, 900)
    return [mix(gain(thump(70, 0.4, 0.12), 0.9), jet, gain(tone, 0.6))]


@sound("unleash_drop", desc="Unleash: short synthesized riser into earshot's deep sub boom (fall/sub) with a synthesized sub tail")
def _():
    rise = sweep_noise(0.35, 800, 6000, 2.0, [(0, 0), (0.9, 1), (1, 0)], 21)
    boom = es("es_drop", 0.0, None, 0.002, 0.1)
    n = secs(0.3) + len(boom)
    sub_fn = lambda i: 30 + 60 * math.exp(-i / (0.25 * SR))
    sub = mul(osc(len(boom), 0, "sine", freq_fn=sub_fn), env_exp(len(boom), 0.5, 0.01))
    out = place(zeros(n), rise, 0, 0.5)
    place(out, boom, secs(0.3), 1.0)
    place(out, sub, secs(0.3), 0.35)
    return [out]


@sound("unleash_end", desc="Unleash ends: falling power down")
def _():
    n = secs(0.7)
    t = mul(osc(n, 0, "saw", freq_fn=lambda i: 320 * (0.3 ** (i / n))), env_exp(n, 0.25))
    return [mix(lp1(t, 1200), sweep_noise(0.7, 3000, 300, 1.0, [(0, 0.6), (1, 0)], 23))]


# ======================= racing events =======================

@sound("near_miss", desc="Near miss: fast pass by whoosh")
def _():
    n = secs(0.5)
    fn = lambda i: 700 + 2600 * math.sin(math.pi * i / n) ** 2 if i < n * 0.55 else 600 + 2700 * math.sin(math.pi * i / n) ** 2
    return [mul(biquad(noise(n, 31), "bp", 800, 1.4, fc_fn=fn), env_points(n, [(0, 0), (0.45, 1), (0.55, 0.9), (1, 0)]))]


@sound("slipstream_on", desc="Slipstream catches: soft airy swell")
def _():
    n = secs(0.9)
    a = sweep_noise(0.9, 1500, 5000, 0.8, [(0, 0), (0.6, 1), (1, 0)], 33)
    flutter = [0.75 + 0.25 * math.sin(TAU * 14 * i / SR) for i in range(n)]
    return [mul(a, flutter)]


@sound("contact_light", desc="Light contact: earshot car door thud (boom/door), quieter and brighter")
def _():
    return [hp1(es("es_contact_light"), 120)]


@sound("contact_mid", desc="Medium contact: earshot car impact (impact/car) with a short synthesized panel ring")
def _():
    x = es("es_contact_mid", 0.15)
    return [mix(x, place(zeros(len(x)), gain(metal(310, 0.4, 44, 0.1), 0.12), secs(0.1)))]


@sound("contact_heavy", desc="Heavy contact: earshot car impact layered with the impact of earshot's car_crash recipe and a low synthesized thump")
def _():
    a = es("es_contact_mid", 0.15)
    b = es("es_crash_a", 1.48, 2.2, 0.003, 0.25)
    n = max(len(a), len(b))
    return [mix(pad_to(a, n), gain(pad_to(b, n), 0.8), gain(pad_to(thump(70, 0.5, 0.1), n), 0.5))]


@sound("takedown_crunch", desc="Takedown: the impact and crumple of earshot's car_crash recipe with a synthesized low hit")
def _():
    x = es("es_crash_a", 1.48, 2.9, 0.003, 0.2)
    return [mix(x, gain(pad_to(thump(55, 0.8, 0.18, 0.8), len(x)), 0.6))]


@sound("takedown_sting", ch=2, target=-15.0, desc="Takedown sting: two brass like stabs, E then A minor, in the music's key")
def _():
    n = secs(1.4)
    out_l, out_r = zeros(n), zeros(n)
    for at, notes, dur in ((0.0, (64, 68, 71), 0.18), (0.22, (57, 60, 64, 69), 1.0)):
        for k, m in enumerate(notes):
            ln = secs(dur + 0.2)
            env = env_adsr(ln, 0.01, 0.15, 0.6, 0.2)
            for det, dst in ((0.997, out_l), (1.003, out_r)):
                v = mul(osc(ln, note_hz(m) * det, "saw"), env)
                v = biquad(v, "lp", 2200, 0.9)
                place(dst, v, secs(at), 0.22)
    sub = place(zeros(n), thump(55, 0.8, 0.25, 0.2), secs(0.22))
    l = comb_reverb(mix(out_l, sub), wet=0.3, tail=0.5)
    r = comb_reverb(mix(out_r, sub), size=1.07, wet=0.3, tail=0.5)
    return [l, r]


@sound("wreck", desc="Wreck: earshot car_crash impact (another take) then synthesized tumbling hits, glass and rumble")
def _():
    first = es("es_crash_b", 1.45, None, 0.003, 0.3)
    n = secs(2.4)
    out = place(zeros(n), first, 0)
    for k, (t, f, g) in enumerate(((0.55, 80, 0.5), (0.95, 95, 0.35))):
        place(out, thump(f, 0.6, 0.15, 0.6), secs(t), g)
        place(out, noise_burst(0.6, 800 + 300 * k, 0.6, 0.12, 60 + k), secs(t), g * 0.7)
        place(out, metal(200 + 70 * k, 0.6, 63 + k, 0.2), secs(t), g * 0.25)
    rumble = mul(biquad(noise(n, 67), "lp", 250, 0.8), env_points(n, [(0, 0.5), (0.6, 0.3), (1, 0)]))
    return [mix(out, gain(rumble, 0.4))]


@sound("respawn", desc="Respawn: shimmering rising arpeggio, A major")
def _():
    n = secs(0.9)
    out = zeros(n)
    for k, m in enumerate((69, 73, 76, 81)):
        place(out, bell(note_hz(m), 0.6, 0.5, 0.25), secs(0.07 * k), 0.4)
    trem = [0.8 + 0.2 * math.sin(TAU * 18 * i / SR) for i in range(n)]
    swell = sweep_noise(0.9, 2000, 8000, 2.0, [(0, 0), (0.4, 0.3), (1, 0)], 71)
    return [comb_reverb(mix(mul(out, trem), swell), wet=0.25)]


@sound("gadget_pick", desc="Gadget picked: two quick rising blips")
def _():
    out = zeros(secs(0.28))
    for k, f in enumerate((880, 1320)):
        ln = secs(0.1)
        place(out, lp1(mul(osc(ln, f, "square"), env_exp(ln, 0.04)), 3500), secs(0.09 * k), 0.5)
    return [out]


@sound("gadget_used", desc="Gadget used: launch thwip, falling tone and air")
def _():
    n = secs(0.4)
    t = mul(osc(n, 0, "tri", freq_fn=lambda i: 1500 * (0.25 ** (i / n))), env_exp(n, 0.12))
    return [mix(t, gain(sweep_noise(0.4, 4000, 900, 1.5, [(0, 1), (1, 0)], 81), 0.6))]


@sound("gadget_hit", desc="Gadget hit: electric zap and buzz")
def _():
    n = secs(0.55)
    buzz = mul(osc(n, 95, "square"), osc(n, 0, "sine", freq_fn=lambda i: 1100 + 600 * math.sin(TAU * 30 * i / SR)))
    z = mul(drive(mix(buzz, gain(crackle(0.55, 0.3, 82, 4000), 1.2)), 2.0), env_exp(n, 0.2))
    return [biquad(z, "hp", 150)]


@sound("knockout_warn", ch=2, target=-16.0, desc="Knockout warning: two two tone alarm pulses")
def _():
    out = zeros(secs(0.8))
    for k in range(2):
        for j, f in enumerate((988, 740)):
            ln = secs(0.16)
            v = mul(osc(ln, f, "square"), env_adsr(ln, 0.005, 0.05, 0.8, 0.03))
            place(out, lp1(v, 3000), secs(0.38 * k + 0.17 * j), 0.4)
    return [out, out]


@sound("eliminated", ch=2, target=-15.0, desc="Eliminated: falling three notes with a power down")
def _():
    n = secs(1.3)
    out = zeros(n)
    for k, m in enumerate((69, 65, 62)):
        ln = secs(0.5)
        v = lp1(mul(osc(ln, note_hz(m), "saw"), env_adsr(ln, 0.01, 0.1, 0.6, 0.15)), 1500)
        place(out, v, secs(0.25 * k), 0.4)
    pd = mul(osc(n, 0, "sine", freq_fn=lambda i: 200 * (0.2 ** (i / n))), env_points(n, [(0, 0), (0.5, 0.5), (1, 0)]))
    o = comb_reverb(mix(out, pd), wet=0.2, tail=0.3)
    return [o, o]


@sound("count_tick", ch=2, target=-16.0, desc="Countdown tick: short pure beep, A5")
def _():
    n = secs(0.2)
    v = mul(partials(n, 880, [(1, 1), (2, 0.2)]), env_adsr(n, 0.002, 0.05, 0.6, 0.08))
    return [v, v]


@sound("count_go", ch=2, target=-14.0, desc="Countdown go: bright A6 with octave and fifth")
def _():
    n = secs(0.6)
    v = mul(partials(n, 1760, [(1, 1), (0.5, 0.6), (0.75, 0.4), (2, 0.2)]), env_adsr(n, 0.002, 0.1, 0.6, 0.3))
    return [v, v]


@sound("lap", ch=2, target=-15.0, desc="Lap: two bells rising a fifth")
def _():
    n = secs(0.8)
    o = mix(bell(note_hz(81), 0.8, 0.7, 0.3), place(zeros(n), bell(note_hz(88), 0.7, 0.7, 0.35), secs(0.12)))
    o = comb_reverb(o, wet=0.2, tail=0.3)
    return [o, o]


@sound("finish", ch=2, target=-14.0, desc="Finish: rising A major arpeggio into a held chord")
def _():
    n = secs(2.0)
    l, r = zeros(n), zeros(n)
    for k, m in enumerate((57, 61, 64, 69)):
        ln = secs(0.25 if k < 3 else 1.6)
        for det, dst in ((0.996, l), (1.004, r)):
            v = biquad(mul(osc(ln, note_hz(m) * det, "saw"), env_adsr(ln, 0.01, 0.1, 0.7, 0.3)), "lp", 2500, 0.8)
            place(dst, v, secs(0.12 * k), 0.3)
    for m in (64, 69, 73):
        ln = secs(1.5)
        for det, dst in ((0.996, l), (1.004, r)):
            place(dst, biquad(mul(osc(ln, note_hz(m) * det, "saw"), env_adsr(ln, 0.05, 0.2, 0.6, 0.6)), "lp", 2000, 0.8), secs(0.36), 0.15)
    return [comb_reverb(l, wet=0.3), comb_reverb(r, 1.07, wet=0.3)]


@sound("drift_clean", desc="Clean drift exit: quick bright upward sparkle")
def _():
    n = secs(0.4)
    out = zeros(n)
    for k, m in enumerate((81, 85, 88, 93)):
        place(out, bell(note_hz(m), 0.25, 0.4, 0.08), secs(0.035 * k), 0.4)
    return [out]


@sound("place_gain", ch=2, target=-20.0, desc="Gained a place: tiny rising blip")
def _():
    n = secs(0.14)
    v = mul(osc(n, 0, "sine", freq_fn=lambda i: 1200 + 800 * i / n), env_exp(n, 0.05))
    return [v, v]


@sound("rival", ch=2, target=-15.0, desc="Rival named: low ominous half step pulse")
def _():
    n = secs(1.1)
    out = zeros(n)
    for k, m in enumerate((45, 46)):
        ln = secs(0.5)
        v = lp1(drive(mul(osc(ln, note_hz(m), "saw"), env_adsr(ln, 0.01, 0.2, 0.5, 0.2)), 2.0), 700)
        place(out, v, secs(0.45 * k), 0.6)
    o = comb_reverb(out, wet=0.25, tail=0.4)
    return [o, o]


@sound("coin", ch=2, target=-18.0, desc="Coins: one metallic ping with a short shimmer")
def _():
    n = secs(0.35)
    v = mix(bell(2093, 0.35, 0.8, 0.12), gain(bell(3136, 0.3, 0.3, 0.08), 0.3))
    return [v, v]


@sound("skill_ready", desc="Skill ready: soft ping rising a fifth")
def _():
    n = secs(0.35)
    return [mix(bell(note_hz(76), 0.35, 0.3, 0.1), place(zeros(n), bell(note_hz(83), 0.3, 0.3, 0.12), secs(0.06)))]


@sound("lance_warn", ch=2, target=-16.0, desc="Marked by Ion Lance: three tense high pulses")
def _():
    n = secs(0.6)
    out = zeros(n)
    for k in range(3):
        ln = secs(0.12)
        v = mul(osc(ln, 0, "sine", freq_fn=lambda i: 1250 + 60 * math.sin(TAU * 40 * i / SR)), env_adsr(ln, 0.003, 0.03, 0.7, 0.03))
        place(out, v, secs(0.17 * k), 0.6)
    return [out, out]


@sound("level_up", ch=2, target=-15.0, desc="Mastery level: five note rising arpeggio")
def _():
    n = secs(1.1)
    out = zeros(n)
    for k, m in enumerate((69, 72, 76, 79, 81)):
        place(out, bell(note_hz(m), 0.5, 0.6, 0.2), secs(0.08 * k), 0.4)
    o = comb_reverb(out, wet=0.25)
    return [o, o]


@sound("odyssey", ch=2, target=-17.0, desc="Odyssey window opens: chorused pad swell")
def _():
    n = secs(1.6)
    l, r = zeros(n), zeros(n)
    for m in (57, 64, 71, 76):
        for det, dst in ((0.995, l), (1.005, r)):
            place(dst, mul(osc(n, note_hz(m) * det, "saw"), env_points(n, [(0, 0), (0.5, 1), (1, 0)])), 0, 0.15)
    return [biquad(l, "lp", 1800, 0.7), biquad(r, "lp", 1800, 0.7)]


@sound("objective", ch=2, target=-18.0, desc="Objective progress: tick and ping")
def _():
    n = secs(0.3)
    v = mix(gain(noise_burst(0.02, 3000, 1.0, 0.004, 91), 0.5), place(zeros(n), bell(1568, 0.25, 0.4, 0.08), secs(0.02)))
    return [v, v]


@sound("result", ch=2, target=-15.0, desc="Event result: warm chord swell, A major")
def _():
    n = secs(1.4)
    l, r = zeros(n), zeros(n)
    for m in (57, 64, 69, 73, 76):
        for det, dst in ((0.996, l), (1.004, r)):
            place(dst, biquad(mul(osc(n, note_hz(m) * det, "saw"), env_adsr(n, 0.05, 0.3, 0.6, 0.6)), "lp", 2200, 0.7), 0, 0.12)
    return [comb_reverb(l, wet=0.3), comb_reverb(r, 1.07, wet=0.3)]


# ======================= interface (stereo) =======================

@sound("ui_move", ch=2, target=-22.0, desc="Interface move: soft short tick")
def _():
    v = mix(noise_burst(0.04, 2500, 1.5, 0.006, 101), gain(mul(osc(secs(0.04), 1800, "sine"), env_exp(secs(0.04), 0.01)), 0.4))
    return [v, v]


@sound("ui_select", ch=2, target=-19.0, desc="Interface select: two quick rising tones")
def _():
    out = zeros(secs(0.14))
    for k, f in enumerate((1047, 1568)):
        ln = secs(0.07)
        place(out, mul(partials(ln, f, [(1, 1), (2, 0.25)]), env_exp(ln, 0.03)), secs(0.05 * k), 0.6)
    return [out, out]


@sound("ui_back", ch=2, target=-20.0, desc="Interface back: two quick falling tones")
def _():
    out = zeros(secs(0.14))
    for k, f in enumerate((1175, 784)):
        ln = secs(0.07)
        place(out, mul(partials(ln, f, [(1, 1), (2, 0.2)]), env_exp(ln, 0.03)), secs(0.05 * k), 0.6)
    return [out, out]


@sound("ui_error", ch=2, target=-19.0, desc="Interface error: low double buzz")
def _():
    out = zeros(secs(0.26))
    for k in range(2):
        ln = secs(0.09)
        place(out, lp1(mul(osc(ln, 180, "square"), env_adsr(ln, 0.003, 0.02, 0.8, 0.02)), 1200), secs(0.13 * k), 0.5)
    return [out, out]


@sound("ui_purchase", ch=2, target=-17.0, desc="Interface purchase: quick shaker and two bright pings")
def _():
    n = secs(0.5)
    shk = noise_burst(0.12, 6000, 0.9, 0.03, 102)
    p = mix(place(zeros(n), bell(1760, 0.4, 0.6, 0.12), secs(0.06)), place(zeros(n), bell(2637, 0.35, 0.5, 0.12), secs(0.12)))
    v = mix(gain(shk, 0.4), p)
    return [v, v]


@sound("ui_reward", ch=2, target=-16.0, desc="Interface reward: bright arpeggio and sparkle")
def _():
    n = secs(0.9)
    out = zeros(n)
    for k, m in enumerate((76, 81, 85, 88)):
        place(out, bell(note_hz(m), 0.5, 0.5, 0.18), secs(0.06 * k), 0.4)
    o = comb_reverb(mix(out, gain(sweep_noise(0.9, 4000, 9000, 2.0, [(0, 0), (0.3, 0.25), (1, 0)], 103), 1.0)), wet=0.2)
    return [o, o]


# ======================= skills: tell (0.2 s) and effect =======================

def tell(v):
    v = pad_to(v, secs(0.2))
    return [fade_edges(v, 0.001, 0.02)]


@sound("tell_afterglow", desc="Afterglow tell: warm glide up")
def _():
    n = secs(0.2)
    return tell(mul(partials(n, 1, [(1, 1), (2, 0.3)], freq_fn_mul=lambda i: 600 + 400 * i / n), env_points(n, [(0, 0), (0.3, 1), (1, 0.6)])))


@sound("fx_afterglow", desc="Afterglow effect: white flare, detuned shimmer chord")
def _():
    n = secs(0.7)
    out = zeros(n)
    for m in (76, 81, 88):
        for det in (0.994, 1.006):
            place(out, mul(osc(n, note_hz(m) * det, "tri"), env_exp(n, 0.25, 0.01)), 0, 0.2)
    return [mix(out, gain(sweep_noise(0.7, 6000, 2000, 1.0, [(0, 1), (1, 0)], 111), 0.3))]


@sound("tell_late_apex", desc="Late Apex tell: two low clicks")
def _():
    out = zeros(secs(0.2))
    for k in range(2):
        place(out, mix(thump(180, 0.06, 0.012), gain(noise_burst(0.03, 1200, 1.0, 0.005, 112 + k), 0.6)), secs(0.08 * k))
    return tell(out)


@sound("fx_late_apex", desc="Late Apex effect: hard brake chuff and pad grind")
def _():
    n = secs(0.55)
    chuff = noise_burst(0.55, 400, 0.7, 0.12, 114)
    grind = mul(biquad(mul(noise(n, 115), osc(n, 70, "square")), "bp", 900, 2.0), env_points(n, [(0, 0), (0.1, 1), (0.7, 0.6), (1, 0)]))
    return [mix(chuff, gain(grind, 0.8))]


@sound("tell_phase_step", desc="Phase Step tell: reverse swell of bright noise")
def _():
    n = secs(0.2)
    return tell(mul(biquad(noise(n, 116), "bp", 5000, 1.0), env_points(n, [(0, 0), (0.85, 1), (1, 0)])))


@sound("fx_phase_step", desc="Phase Step effect: phasey sideways zhoop")
def _():
    n = secs(0.45)
    src = noise(n, 117)
    d = [0.0] * n
    for i in range(n):
        lag = int(20 + 60 * i / n)
        d[i] = src[i] + (src[i - lag] if i >= lag else 0.0)
    v = biquad(d, "bp", 1500, 1.0, fc_fn=lambda i: 3500 - 2500 * i / n)
    return [mul(v, env_points(n, [(0, 0), (0.15, 1), (1, 0)]))]


@sound("tell_bulwark", desc="Bulwark tell: hard metallic tink")
def _():
    return tell(gain(metal(2300, 0.2, 118, 0.06), 1.0))


@sound("fx_bulwark", desc="Bulwark effect: heavy thud and plate shing")
def _():
    n = secs(0.8)
    shing = mul(biquad(noise(n, 119), "bp", 3200, 6.0), env_exp(n, 0.3))
    return [mix(thump(55, 0.8, 0.2, 0.3), gain(metal(520, 0.8, 120, 0.35), 0.35), gain(shing, 2.0))]


@sound("tell_overdrive", desc="Overdrive tell: rapid buzzing pulse")
def _():
    n = secs(0.2)
    am = [1.0 if (i * 40 // SR) % 2 == 0 else 0.2 for i in range(n)]
    return tell(mul(lp1(osc(n, 220, "saw"), 2500), am))


@sound("fx_overdrive", desc="Overdrive effect: roaring flame boost")
def _():
    n = secs(0.9)
    saw = osc(n, 0, "saw", freq_fn=lambda i: 80 + 120 * i / n)
    roar = drive(mix(saw, gain(biquad(noise(n, 121), "lp", 1500), 1.5)), 3.0)
    return [mul(lp1(roar, 3000), env_points(n, [(0, 0), (0.1, 1), (0.7, 0.8), (1, 0)]))]


@sound("tell_updraft", desc="Updraft tell: short upward whoosh")
def _():
    return tell(sweep_noise(0.2, 600, 3000, 1.5, [(0, 0), (0.7, 1), (1, 0.3)], 122))


@sound("fx_updraft", desc="Updraft effect: pad air blast and rising tone")
def _():
    n = secs(1.0)
    blast = mul(biquad(noise(n, 123), "lp", 900), env_points(n, [(0, 0), (0.05, 1), (0.6, 0.5), (1, 0)]))
    tone = mul(osc(n, 0, "sine", freq_fn=lambda i: 220 * 2 ** (i / n)), env_points(n, [(0, 0), (0.2, 0.5), (1, 0)]))
    return [mix(blast, tone)]


@sound("tell_echo_charge", desc="Echo Charge tell: blip with a quick echo")
def _():
    ln = secs(0.05)
    b = mul(osc(ln, 1400, "tri"), env_exp(ln, 0.02))
    out = place(place(zeros(secs(0.2)), b, 0), b, secs(0.08), 0.5)
    return tell(place(out, b, secs(0.16), 0.25))


@sound("fx_echo_charge", desc="Echo Charge effect: echoing ember chime refill")
def _():
    v = mix(bell(note_hz(74), 0.3, 0.6, 0.12), gain(crackle(0.3, 0.05, 124, 5000), 0.3))
    return [delay_echo(v, 0.14, 0.5, 0.6, extra=0.6)]


@sound("tell_ion_lance", desc="Ion Lance tell: electric charge up whine")
def _():
    n = secs(0.2)
    w = osc(n, 0, "saw", freq_fn=lambda i: 900 + 2500 * (i / n) ** 2)
    return tell(mul(lp1(w, 5000), env_points(n, [(0, 0.2), (1, 1)])))


@sound("fx_ion_lance", desc="Ion Lance effect: laser scan sweep with buzz")
def _():
    n = secs(0.45)
    s = osc(n, 0, "sine", freq_fn=lambda i: 3200 * (0.15 ** (i / n)))
    b = osc(n, 60, "square")
    return [mul(mix(s, gain(mul(s, b), 0.5)), env_points(n, [(0, 1), (0.6, 0.7), (1, 0)]))]


@sound("tell_ghostline", desc="Ghostline tell: breathy flutter")
def _():
    n = secs(0.2)
    fl = [0.5 + 0.5 * math.sin(TAU * 35 * i / SR) for i in range(n)]
    return tell(mul(mul(biquad(noise(n, 125), "hp", 3000), fl), env_points(n, [(0, 0), (0.3, 1), (1, 0.4)])))


@sound("fx_ghostline", desc="Ghostline effect: long airy draft streak")
def _():
    n = secs(0.8)
    v = biquad(noise(n, 126), "bp", 2500, 0.7, fc_fn=lambda i: 2500 + 3000 * i / n)
    fl = [0.7 + 0.3 * math.sin(TAU * 9 * i / SR) for i in range(n)]
    return [mul(mul(v, fl), env_points(n, [(0, 0), (0.3, 1), (1, 0)]))]


@sound("tell_slingshot", desc="Slingshot tell: elastic stretch, tone bending down")
def _():
    n = secs(0.2)
    return tell(mul(osc(n, 0, "tri", freq_fn=lambda i: 700 - 350 * i / n + 40 * math.sin(TAU * 25 * i / SR)), env_points(n, [(0, 0.3), (1, 1)])))


@sound("fx_slingshot", desc="Slingshot effect: snap and rising release whoosh")
def _():
    n = secs(0.55)
    snap = noise_burst(0.05, 3000, 0.8, 0.008, 127)
    wh = sweep_noise(0.55, 500, 5000, 1.5, [(0, 0), (0.2, 1), (1, 0)], 128)
    tone = mul(osc(n, 0, "tri", freq_fn=lambda i: 350 + 900 * i / n), env_points(n, [(0, 0.6), (1, 0)]))
    return [mix(snap, wh, gain(tone, 0.4))]


# ======================= loops (one second, whole cycles) =======================

def engine_loop(f0, seed, drive_amt, bright, noise_amt):
    """Firing pulses at f0 (whole number Hz) through exhaust resonances, around the loop."""
    n = SR
    r = random.Random(seed)
    pulses = [0.0] * n
    pattern = [1.0, 0.82, 0.93, 0.76]
    count = f0  # pulses in one second
    for k in range(count):
        at = int(k * SR / f0)
        a = pattern[k % 4] * r.uniform(0.9, 1.1)
        width = max(4, int(SR / f0 * 0.35))
        for j in range(width):
            pulses[(at + j) % n] += a * math.sin(math.pi * j / width) * (1.0 - j / width)
    body = mix(gain(biquad(pulses, "bp", 140, 1.2, circular=True), 1.5), biquad(pulses, "bp", 420 * bright, 1.6, circular=True),
               gain(biquad(pulses, "bp", 1100 * bright, 2.5, circular=True), 0.5))
    env = lp1_circ(pulses, 60)
    intake = mul(biquad(noise(n, seed + 1), "bp", 1600 * bright, 0.8, circular=True), [0.3 + e for e in env])
    v = mix(body, gain(intake, noise_amt))
    v = hp1_circ(v, 30)
    return drive(gain(v, 1.0 / (max(abs(x) for x in v) or 1)), drive_amt)


@sound("eng_idle", kind="loop", target=-18.0, desc="Engine idle layer, firing at 32 Hz (base pitch for 960 rpm)")
def _():
    return [engine_loop(32, 201, 1.5, 0.8, 0.15)]


@sound("eng_low", kind="loop", target=-18.0, desc="Engine low layer, firing at 64 Hz")
def _():
    return [engine_loop(64, 202, 1.8, 0.9, 0.2)]


@sound("eng_mid", kind="loop", target=-18.0, desc="Engine mid layer, firing at 120 Hz")
def _():
    return [engine_loop(120, 203, 2.2, 1.0, 0.25)]


@sound("eng_high", kind="loop", target=-18.0, desc="Engine high layer, firing at 200 Hz")
def _():
    return [engine_loop(200, 204, 2.6, 1.2, 0.3)]


@sound("eng_overrun", kind="loop", target=-20.0, desc="Engine off throttle overrun: soft burble with pops")
def _():
    v = gain(engine_loop(110, 205, 1.2, 0.8, 0.1), 0.5)
    r = random.Random(206)
    pops = [0.0] * SR
    for _ in range(9):
        at = r.randrange(SR)
        for j in range(400):
            pops[(at + j) % SR] += r.uniform(-1, 1) * math.exp(-j / 80.0)
    pops = biquad(pops, "bp", 900, 0.7, circular=True)
    return [mix(v, gain(pops, 1.2))]


@sound("hover_turbine", kind="loop", target=-19.0, desc="Hover turbine whine: partials on 440 Hz and blade noise")
def _():
    n = SR
    tone = partials(n, 440, [(1, 0.6), (2, 0.35), (3, 0.2), (4, 0.25), (4.0 + 3 / 440, 0.2)])
    bl = biquad(noise(n, 211), "bp", 3000, 1.5, circular=True)
    am = [0.8 + 0.2 * math.sin(TAU * 20 * i / n) for i in range(n)]
    return [mix(tone, gain(mul(bl, am), 0.6))]


@sound("hover_hum", kind="loop", target=-18.0, desc="Hover pad hum: 55 Hz with a slow beat")
def _():
    n = SR
    t = partials(n, 55, [(1, 1), (57 / 55, 0.6), (2, 0.4), (3, 0.2), (4, 0.1)])
    nz = biquad(noise(n, 212), "lp", 200, 0.7, circular=True)
    return [drive(mix(t, gain(nz, 0.8)), 1.3)]


@sound("tyre_squeal", kind="loop", target=-19.0, desc="Tyre squeal: a one second loop cut from earshot's tyres/screech, crossfaded at the seam")
def _():
    return [loop_from(es("es_screech", 0.0, None, 0.0, 0.0), 0.45, 1.0, 0.2)]


@sound("air_shear", kind="loop", target=-21.0, desc="Hover slide air shear: high hiss with flutter")
def _():
    n = SR
    v = biquad(noise(n, 214), "bp", 5000, 0.8, circular=True)
    am = [0.7 + 0.3 * math.sin(TAU * 8 * i / n) for i in range(n)]
    return [mul(v, am)]


def render(name):
    s = SOUNDS[name]
    chans = s["fn"]()
    if s["ch"] == 2 and len(chans) == 1:
        chans = [chans[0], list(chans[0])]
    n = max(len(c) for c in chans)
    chans = [pad_to(c, n) for c in chans]
    if s["kind"] == "oneshot":
        chans = [fade_edges(list(c), 0.0005, 0.01) for c in chans]
    joined = [v for c in chans for v in c]
    cur = short_rms_db(joined) if s["kind"] == "oneshot" else rms_db(joined)
    g = 10 ** ((s["target"] - cur) / 20.0)
    # normalise on the joined signal, then soft limit each channel the same way
    out = []
    for c in chans:
        scaled = [v * g for v in c]
        out.append(normalise(scaled, 20 * math.log10(max(1e-9, (sum(v * v for v in scaled) / len(scaled)) ** 0.5)), "whole"))
    path = os.path.join(RAW, name + ".wav")
    write_wav(path, out)
    return path


if __name__ == "__main__":
    os.makedirs(RAW, exist_ok=True)
    names = sys.argv[1:] or list(SOUNDS)
    for nm in names:
        print("made", render(nm), flush=True)
