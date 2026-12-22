"""Turns the raw renders into shipped files, measures them and writes the manifest.

Run with a Python that has soundfile (libsndfile with Vorbis), for example the
earshot environment on this Mac:
    ~/.creator-tools/earshot/venv/bin/python art_src/audio/encode.py
Loops and music become OGG Vorbis; short effects stay 16 bit WAV.
Loudness comes from ffmpeg's ebur128 filter (integrated and momentary maximum,
LUFS; true peak, dBTP). Loop seams are checked on the decoded shipped file:
the jump from the last sample to the first, divided by the mean step between
neighbouring samples (about 1 is as smooth as anywhere else in the loop).
"""
import json
import os
import re
import subprocess
import sys

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
U = os.path.normpath(os.path.join(HERE, "..", ".."))
G = os.path.join(U, "games", "unleashed")
RAW = os.path.join(HERE, "raw")
sys.path.insert(0, HERE)
import make_sounds  # noqa: E402

MUSIC = {
    "music_race_base": "Race music, base layer: kick, bass, pad, offbeat hats. 140 bpm, A minor, 8 bars",
    "music_race_intensity": "Race music, intensity layer: snare, 16th hats, square arpeggio, risers. Same length, tempo and key as the base",
    "music_menu": "Menu bed: soft pads, plucked arpeggio, light kick. 105 bpm, A minor, 8 bars",
}


# Loudness targets, LUFS. Short sounds are set by their momentary maximum
# (400 ms window, the sound padded with silence), loops and music by integrated.
GROUP_TARGET = {"effect": -16.0, "tell": -17.0, "interface": -20.0, "soft": -20.0, "engine": -20.0, "music": -18.0,
                "music_layer": -22.0}  # the intensity layer, made to sit about 4 LU under the base it plays over
BOTH_TARGET = -16.0  # race base and intensity layer together, the phone mix reference
SOFT = {"place_gain", "coin", "objective", "skill_ready", "ui_move"}
INTENSITY_LIFT = 10 ** (4.0 / 20.0)  # intensity layer sits 4 dB above its rendered balance
CEILING_DB = -2.0  # sample peak ceiling before encoding
TRUE_PEAK_MAX = -1.2  # dBTP; a file over it is turned down and written again


def group_of(name):
    if name == "music_race_intensity":
        return "music_layer"
    if name.startswith("music_"):
        return "music"
    if name.startswith("ui_"):
        return "soft" if name in SOFT else "interface"
    if name in SOFT:
        return "soft"
    if name.startswith("tell_"):
        return "tell"
    if make_sounds.SOUNDS[name]["kind"] == "loop":
        return "engine"
    return "effect"


def loudness_of(data, sr, loop):
    tmp = os.path.join(RAW, "_measure.wav")
    if not loop:
        pad = np.zeros((int(sr * 0.5), data.shape[1]))
        data = np.concatenate([data, pad])
    sf.write(tmp, data, sr, subtype="FLOAT")
    m = ebur(tmp)
    os.remove(tmp)
    return m["integrated_lufs"] if loop else m["momentary_max_lufs"]


def soft_limit(data):
    c = 10 ** (CEILING_DB / 20.0)
    knee = c * 0.7
    a = np.abs(data)
    over = a > knee
    a2 = np.where(over, knee + (c - knee) * np.tanh((a - knee) / (c - knee)), a)
    return np.sign(data) * a2


def ebur(path, pad=False):
    src = path
    if pad:
        data, sr = sf.read(path, always_2d=True)
        src = os.path.join(RAW, "_measure.wav")
        sf.write(src, np.concatenate([data, np.zeros((int(sr * 0.5), data.shape[1]))]), sr, subtype="FLOAT")
    p = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", src, "-af", "ebur128=peak=true", "-f", "null", "-"],
                       capture_output=True, text=True)
    err = p.stderr
    if pad:
        os.remove(src)
    m_vals = [float(x) for x in re.findall(r" M:\s*(-?[\d.]+)", err)]
    i_val = re.findall(r"I:\s*(-?[\d.]+) LUFS", err)
    pk = re.findall(r"Peak:\s*(-?[\d.inf]+) dBFS", err)
    return {
        "integrated_lufs": float(i_val[-1]) if i_val else None,
        "momentary_max_lufs": max(m_vals) if m_vals else None,
        "true_peak_dbtp": float(pk[-1]) if pk and pk[-1] != "-inf" else None,
    }


def seam(path):
    """Jump across the seam over the 99th percentile of ordinary steps (1 or less: no click)."""
    data, sr = sf.read(path, always_2d=True)
    worst = 0.0
    for c in range(data.shape[1]):
        x = data[:, c]
        steps = np.abs(x[1:] - x[:-1])
        p99 = float(np.percentile(steps, 99)) or 1e-9
        worst = max(worst, float(abs(x[0] - x[-1])) / p99)
    return round(worst, 3), int(data.shape[0])


def main():
    sounds_dir = os.path.join(G, "audio", "sounds")
    music_dir = os.path.join(G, "audio", "music")
    os.makedirs(sounds_dir, exist_ok=True)
    os.makedirs(music_dir, exist_ok=True)
    entries = []
    names = list(make_sounds.SOUNDS) + list(MUSIC)
    music_gain = 1.0
    for name in names:
        raw = os.path.join(RAW, name + ".wav")
        info = make_sounds.SOUNDS.get(name)
        is_music = name in MUSIC
        loop = is_music or info["kind"] == "loop"
        if is_music:
            out = os.path.join(music_dir, name + ".ogg")
        elif loop:
            out = os.path.join(sounds_dir, name + ".ogg")
        else:
            out = os.path.join(sounds_dir, name + ".wav")
        data, sr = sf.read(raw, always_2d=True)
        grp = group_of(name)
        if name == "music_race_intensity":
            g = music_gain * INTENSITY_LIFT  # the base layer's gain, lifted a fixed amount, so the balance is set here
        else:
            g = 10 ** ((GROUP_TARGET[grp] - loudness_of(data, sr, loop)) / 20.0)
            if name == "music_race_base":
                music_gain = g
        data = soft_limit(data * g)
        for _ in range(3):
            if out.endswith(".ogg"):
                sf.write(out, data, sr, format="OGG", subtype="VORBIS")
            else:
                sf.write(out, data, sr, subtype="PCM_16")
            m = ebur(out, pad=not loop)
            tp = m["true_peak_dbtp"]
            if tp is None or tp <= TRUE_PEAK_MAX:
                break
            # bright sounds peak between samples: turn the whole sound down by the excess
            data = data * 10 ** ((TRUE_PEAK_MAX - 0.1 - tp) / 20.0)
        meta = sf.info(out)
        e = {
            "name": name,
            "file": "res://" + os.path.relpath(out, U).replace(os.sep, "/"),
            "made_by": ("art_src/audio/make_music.py" if is_music else "art_src/audio/make_sounds.py, function for \"%s\"" % name),
            "what": MUSIC[name] if is_music else info["desc"],
            "seconds": round(meta.frames / meta.samplerate, 3),
            "channels": meta.channels,
            "loop": loop,
            "group": grp,
            "target_lufs": GROUP_TARGET[grp],
            "integrated_lufs": m["integrated_lufs"],
            "momentary_max_lufs": m["momentary_max_lufs"],
            "true_peak_dbtp": m["true_peak_dbtp"],
            "bytes": os.path.getsize(out),
        }
        if loop:
            e["seam_ratio"], e["frames"] = seam(out)
            e["seam_ratio_raw"], _ = seam(raw)
        entries.append(e)
        print("%-24s %6.2fs ch%d I=%s M=%s TP=%s %s" % (name, e["seconds"], e["channels"], e["integrated_lufs"],
              e["momentary_max_lufs"], e["true_peak_dbtp"], ("seam %.2f" % e["seam_ratio"]) if loop else ""), flush=True)
    total = sum(e["bytes"] for e in entries)
    a, sr = sf.read(os.path.join(music_dir, "music_race_base.ogg"), always_2d=True)
    b, _ = sf.read(os.path.join(music_dir, "music_race_intensity.ogg"), always_2d=True)
    n = min(len(a), len(b))
    both = os.path.join(RAW, "_both.wav")
    sf.write(both, a[:n] + b[:n], sr, subtype="FLOAT")
    mb = ebur(both)
    os.remove(both)
    print("race base and intensity together: I=%s TP=%s" % (mb["integrated_lufs"], mb["true_peak_dbtp"]))
    doc = {
        "about": "Every sound file of Unleashed. All original, made from code in art_src/audio (no samples, no downloads). "
                 "Loudness by ffmpeg ebur128: integrated LUFS (needs 0.4 s or more), momentary maximum LUFS (400 ms window), "
                 "true peak dBTP; short sounds measured with 0.5 s of silence after them. seam_ratio: jump across the loop seam "
                 "over the 99th percentile of ordinary sample steps (1 or less: the seam is no bigger than a normal step).",
        "total_bytes": total,
        "race_music_together": {"integrated_lufs": mb["integrated_lufs"], "true_peak_dbtp": mb["true_peak_dbtp"], "target_lufs": BOTH_TARGET},
        "files": entries,
    }
    with open(os.path.join(G, "audio", "manifest.json"), "w") as f:
        json.dump(doc, f, indent=1)
    print("TOTAL %.2f MB in %d files" % (total / 1048576.0, len(entries)))


if __name__ == "__main__":
    main()
