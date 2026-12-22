"""Shared tools of the second sound pass: read a downloaded recording, cut a
steady stretch, flatten what pitch drift is left, and make a seamless loop.

A loop is made from a stretch L + X long: the last X samples are crossfaded
(equal power) into the first X, so the end runs into the start with no jump.
Engine stretches are first flattened: the pitch track (track.py) gives the
firing frequency every 10 ms, and the stretch is resampled along its own
phase so the pitch holds at the stretch's median. The change is small (the
stretches are chosen where the revs barely move), so the timbre is kept.
"""
import json
import os
import subprocess
import sys

import numpy as np
import soundfile as sf
from scipy import signal

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from track import track  # noqa: E402

AUDIO = os.path.normpath(os.path.join(HERE, ".."))
REC = os.path.join(AUDIO, "recorded")
TMP = os.path.join(HERE, "_tmp")
SR = 44100


def load(rel, t0=0.0, t1=None, sr=SR):
    """Mono float samples of recorded/<rel> between t0 and t1 seconds, at sr."""
    src = os.path.join(REC, rel)
    os.makedirs(TMP, exist_ok=True)
    out = os.path.join(TMP, "dec_%d.wav" % os.getpid())
    args = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", src, "-ac", "1", "-ar", str(sr)]
    if t0:
        args += ["-ss", "%.3f" % t0]
    if t1 is not None:
        args += ["-t", "%.3f" % (t1 - t0)]
    args += ["-c:a", "pcm_f32le", out]
    subprocess.run(args, check=True)
    x, _ = sf.read(out, dtype="float64")
    os.remove(out)
    return x


def licence(rel):
    with open(os.path.join(REC, rel + ".licence.json")) as f:
        return json.load(f)


def highpass(x, hz, sr=SR, order=2):
    sos = signal.butter(order, hz, "highpass", fs=sr, output="sos")
    return signal.sosfiltfilt(sos, x, axis=0)


def lowpass(x, hz, sr=SR, order=2):
    sos = signal.butter(order, hz, "lowpass", fs=sr, output="sos")
    return signal.sosfiltfilt(sos, x, axis=0)


def pitch_curve(x, lo, hi, sr=SR):
    """Firing frequency every 10 ms (smoothed), its times, and the median."""
    t = track(x, sr, hop=0.01, win=0.12, lo=lo, hi=hi, jump=3.0)
    ts = np.array([a for a, _, _ in t])
    hz = np.array([b for _, b, _ in t])
    hz = signal.medfilt(hz, 9)
    k = max(3, int(len(hz) / 8) | 1)
    hz = np.convolve(np.pad(hz, k, mode="edge"), np.ones(k) / k, "same")[k:-k]
    return ts, hz, float(np.median(hz))


def flatten(x, lo, hi, sr=SR):
    """Resample x along its own phase so its pitch holds at its median.
    Returns (flat signal, median hz, spread in percent before flattening)."""
    ts, hz, med = pitch_curve(x, lo, hi, sr)
    n = len(x)
    t_all = np.arange(n) / sr
    f = np.interp(t_all, ts, hz)
    rate = f / med  # source seconds per output second, divided out
    phase = np.cumsum(rate) / sr  # output time reached at each source sample
    m = int(phase[-1] * sr)
    src_pos = np.interp(np.arange(m) / sr, phase, np.arange(n))
    y = np.interp(src_pos, np.arange(n), x)
    spread = 100.0 * (np.percentile(hz, 95) / np.percentile(hz, 5) - 1.0)
    return y, med, spread


def make_loop(x, seconds=None, xfade=0.12, cycle_hz=None, sr=SR):
    """Seamless loop from x: length L (whole cycles of cycle_hz when given),
    the X samples after L crossfaded into the first X."""
    xn = int(xfade * sr)
    L = len(x) - xn if seconds is None else min(int(seconds * sr), len(x) - xn)
    if cycle_hz:
        per = sr / cycle_hz
        L = int(round(int(L / per) * per))
    head = x[:xn]
    tail = x[L:L + xn]
    a = np.linspace(0.0, 1.0, xn)
    fade_in = np.sin(a * np.pi / 2)
    fade_out = np.cos(a * np.pi / 2)
    y = x[:L].copy()
    y[:xn] = head * fade_in + tail * fade_out
    return y


def seam(y):
    """Same measure as encode.py: jump across the seam over the 99th percentile step."""
    y = np.atleast_2d(y.T).T if y.ndim == 1 else y
    worst = 0.0
    for c in range(y.shape[1]):
        s = y[:, c]
        steps = np.abs(np.diff(s))
        p99 = float(np.percentile(steps, 99)) or 1e-9
        worst = max(worst, abs(float(s[0] - s[-1])) / p99)
    return worst


def fade_edges(x, ms=8, sr=SR):
    n = int(ms * sr / 1000)
    y = x.copy()
    r = np.linspace(0, 1, n)
    y[:n] *= r
    y[-n:] *= r[::-1]
    return y


def write_raw(name, x, sr=SR):
    os.makedirs(os.path.join(HERE, "raw"), exist_ok=True)
    p = os.path.join(HERE, "raw", name + ".wav")
    x = np.asarray(x, dtype="float64")
    pk = float(np.max(np.abs(x))) or 1.0
    sf.write(p, x / pk * 0.5, sr, subtype="FLOAT")
    return p
