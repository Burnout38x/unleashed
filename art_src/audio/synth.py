"""Small synthesis kit for Unleashed's sounds. Python standard library only.

Everything works on plain lists of floats at SR samples a second. Loops are
made seamless by rendering every looping part with whole cycles inside the loop
and by running filters around the loop twice (circular filtering).
"""
import math
import random
import struct
import wave

SR = 44100
TAU = 2.0 * math.pi


def zeros(n):
    return [0.0] * n


def secs(t):
    return int(round(t * SR))


def note_hz(midi):
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


# ---------- oscillators ----------

def osc(n, freq, shape="sine", phase=0.0, freq_fn=None):
    """freq_fn(i) -> Hz overrides freq. shape: sine, saw, square, tri."""
    out = [0.0] * n
    ph = phase
    sin = math.sin
    for i in range(n):
        f = freq_fn(i) if freq_fn else freq
        if shape == "sine":
            out[i] = sin(TAU * ph)
        elif shape == "saw":
            out[i] = 2.0 * ph - 1.0
        elif shape == "square":
            out[i] = 1.0 if ph < 0.5 else -1.0
        else:
            out[i] = 4.0 * abs(ph - 0.5) - 1.0
        ph += f / SR
        ph -= int(ph)
    return out


def partials(n, base, ratios_amps, decays=None, freq_fn_mul=None):
    """Additive tone: list of (ratio, amp); decays: list of tau seconds or None."""
    out = [0.0] * n
    sin, exp = math.sin, math.exp
    for k, (r, a) in enumerate(ratios_amps):
        tau = decays[k] if decays else None
        ph = 0.0
        f = base * r
        for i in range(n):
            mul = freq_fn_mul(i) if freq_fn_mul else 1.0
            e = exp(-i / (tau * SR)) if tau else 1.0
            out[i] += a * e * sin(TAU * ph)
            ph += f * mul / SR
            if ph > 1.0:
                ph -= 1.0
    return out


def noise(n, seed=1):
    r = random.Random(seed)
    return [r.uniform(-1.0, 1.0) for _ in range(n)]


# ---------- envelopes ----------

def env_exp(n, tau, attack=0.002):
    a = max(1, secs(attack))
    out = [0.0] * n
    exp = math.exp
    for i in range(n):
        g = min(1.0, i / a)
        out[i] = g * exp(-max(0, i - a) / (tau * SR))
    return out


def env_adsr(n, a, d, s, r):
    na, nd, nr = max(1, secs(a)), max(1, secs(d)), max(1, secs(r))
    out = [0.0] * n
    for i in range(n):
        if i < na:
            g = i / na
        elif i < na + nd:
            g = 1.0 - (1.0 - s) * (i - na) / nd
        else:
            g = s
        left = n - i
        if left < nr:
            g *= left / nr
        out[i] = g
    return out


def env_points(n, pts):
    """pts: list of (time_fraction 0..1, gain), linear between them."""
    out = [0.0] * n
    j = 0
    for i in range(n):
        x = i / max(1, n - 1)
        while j < len(pts) - 2 and x > pts[j + 1][0]:
            j += 1
        (x0, g0), (x1, g1) = pts[j], pts[j + 1]
        t = 0.0 if x1 == x0 else min(1.0, max(0.0, (x - x0) / (x1 - x0)))
        out[i] = g0 + (g1 - g0) * t
    return out


def mul(a, b):
    return [x * y for x, y in zip(a, b)]


def gain(a, g):
    return [x * g for x in a]


def mix(*parts):
    n = max(len(p) for p in parts)
    out = [0.0] * n
    for p in parts:
        for i, x in enumerate(p):
            out[i] += x
    return out


def place(dst, src, at, g=1.0, wrap=False):
    n = len(dst)
    for i, x in enumerate(src):
        j = at + i
        if j >= n:
            if not wrap:
                break
            j %= n
        dst[j] += x * g
    return dst


def pad_to(a, n):
    return a + [0.0] * (n - len(a)) if len(a) < n else a[:n]


# ---------- filters ----------

def lp1(x, fc, state=0.0):
    a = 1.0 - math.exp(-TAU * fc / SR)
    out = [0.0] * len(x)
    y = state
    for i, v in enumerate(x):
        y += a * (v - y)
        out[i] = y
    return out


def hp1(x, fc):
    l = lp1(x, fc)
    return [a - b for a, b in zip(x, l)]


def _biquad_coefs(kind, fc, q):
    fc = min(max(fc, 10.0), SR * 0.45)
    w = TAU * fc / SR
    cw, sw = math.cos(w), math.sin(w)
    al = sw / (2.0 * q)
    if kind == "lp":
        b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
    elif kind == "hp":
        b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
    else:  # band pass, constant peak gain
        b0, b1, b2 = al, 0.0, -al
    a0, a1, a2 = 1 + al, -2 * cw, 1 - al
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def biquad(x, kind, fc, q=0.707, fc_fn=None, circular=False):
    """fc_fn(i) -> Hz for sweeps (coefficients refreshed every 32 samples)."""
    n = len(x)
    out = [0.0] * n
    x1 = x2 = y1 = y2 = 0.0
    passes = 2 if circular else 1
    c = _biquad_coefs(kind, fc, q)
    for p in range(passes):
        for i in range(n):
            if fc_fn and (i & 31) == 0:
                c = _biquad_coefs(kind, fc_fn(i), q)
            b0, b1, b2, a1, a2 = c
            v = x[i]
            y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2, x1, y2, y1 = x1, v, y1, y
            out[i] = y
    return out


def lp1_circ(x, fc):
    a = 1.0 - math.exp(-TAU * fc / SR)
    y = 0.0
    for _ in range(2):
        out = [0.0] * len(x)
        for i, v in enumerate(x):
            y += a * (v - y)
            out[i] = y
    return out


def hp1_circ(x, fc):
    l = lp1_circ(x, fc)
    return [a - b for a, b in zip(x, l)]


def drive(x, amount):
    t = math.tanh
    k = t(amount)
    return [t(amount * v) / k for v in x]


def delay_echo(x, t, fb, mixg, extra=0.0):
    d = secs(t)
    n = len(x) + secs(extra)
    out = pad_to(list(x), n)
    buf = pad_to(list(x), n)
    for i in range(d, n):
        buf[i] += buf[i - d] * fb
        out[i] += buf[i - d] * fb * mixg / max(fb, 1e-6)
    return out


def comb_reverb(x, size=1.0, wet=0.25, tail=0.6):
    """A tiny Schroeder style room so tails are not bone dry."""
    n = len(x) + secs(tail)
    dry = pad_to(list(x), n)
    acc = [0.0] * n
    for dt, fb in ((0.0297, 0.77), (0.0371, 0.75), (0.0411, 0.73), (0.0437, 0.71)):
        d = secs(dt * size)
        buf = [0.0] * n
        for i in range(n):
            v = dry[i] + (buf[i - d] * fb if i >= d else 0.0)
            buf[i] = v
            acc[i] += v * 0.25
    for dt in (0.005, 0.0017):
        d = secs(dt)
        g = 0.7
        out = [0.0] * n
        for i in range(n):
            xd = acc[i - d] if i >= d else 0.0
            yd = out[i - d] if i >= d else 0.0
            out[i] = -g * acc[i] + xd + g * yd
        acc = out
    return [a + wet * b for a, b in zip(dry, acc)]


# ---------- measurement and output ----------

def peak_db(x):
    p = max(abs(v) for v in x) or 1e-9
    return 20 * math.log10(p)


def short_rms_db(x, win=0.1):
    w = secs(win)
    if len(x) <= w:
        s = sum(v * v for v in x) / max(1, len(x))
        return 10 * math.log10(max(s, 1e-12))
    acc = sum(v * v for v in x[:w])
    best = acc
    for i in range(w, len(x)):
        acc += x[i] * x[i] - x[i - w] * x[i - w]
        if acc > best:
            best = acc
    return 10 * math.log10(max(best / w, 1e-12))


def rms_db(x):
    s = sum(v * v for v in x) / max(1, len(x))
    return 10 * math.log10(max(s, 1e-12))


def fade_edges(x, fin=0.002, fout=0.01):
    n = len(x)
    a, b = secs(fin), secs(fout)
    for i in range(min(a, n)):
        x[i] *= i / a
    for i in range(min(b, n)):
        x[n - 1 - i] *= i / b
    return x


def normalise(x, target_db, measure="short", ceiling_db=-1.0):
    """Scales to target (short window RMS or whole RMS), then keeps peaks
    under the ceiling with a soft knee so nothing clips."""
    cur = short_rms_db(x) if measure == "short" else rms_db(x)
    g = 10 ** ((target_db - cur) / 20.0)
    y = [v * g for v in x]
    c = 10 ** (ceiling_db / 20.0)
    knee = c * 0.7
    t = math.tanh
    out = []
    for v in y:
        a = abs(v)
        if a > knee:
            a = knee + (c - knee) * t((a - knee) / (c - knee))
            v = a if v > 0 else -a
        out.append(v)
    return out


def write_wav(path, chans):
    """chans: list of 1 or 2 float lists."""
    n = len(chans[0])
    with wave.open(path, "wb") as w:
        w.setnchannels(len(chans))
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        pack = struct.pack
        for i in range(n):
            for c in chans:
                v = max(-1.0, min(1.0, c[i]))
                frames += pack("<h", int(round(v * 32767)))
        w.writeframes(bytes(frames))


def seam_ratio(x):
    """Jump across the loop seam divided by the mean step inside the loop.
    About 1 means the seam is as smooth as any other sample pair."""
    steps = [abs(x[i + 1] - x[i]) for i in range(len(x) - 1)]
    mean = sum(steps) / len(steps) or 1e-9
    return abs(x[0] - x[-1]) / mean
