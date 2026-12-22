"""Hover, tyre, road, wind, impact and ambience sounds of the second sound pass,
cut from real recordings in art_src/audio/recorded (each with its licence file).

Loops are cut where the recording is steady and closed with a crossfade
(reclib.make_loop); ambience beds use a long crossfade so the seam is a blend of
two moments of the same place. One shots are cut and given short fades.

Run: ~/.creator-tools/earshot/venv/bin/python art_src/audio/pass2/make_recorded.py
Writes pass2/raw/<name>.wav and pass2/raw/recorded.json.
"""
import json
import os
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import reclib as R  # noqa: E402

JET = "hover/jet-turbine-noise-freesound-205581.mp3"
MOTOR = "hover/motor-turbine-loud-mono-freesound-637714.mp3"
SQ1 = "tyre/chrysler-lhs-tire-squeal-01-04-25-2009-freesound-71736.mp3"
SQ2 = "tyre/chrysler-lhs-tire-squeal-02-04-25-2009-freesound-71737.mp3"
GRAVEL = "road/car-tire-on-gravel-rear-cu-blyth-21-6-12-freesound-577504.mp3"
CABIN = "road/inside-car-noise-while-driving-freesound-439311.mp3"
WIND = "ambience/atm-ext-openfarmlanddaystrongwindgustsmidpartshelt-freesound-487542.mp3"
SCRAPE = "impact/long-metal-scrape-03-freesound-337829.mp3"
CRASH = "impact/s36-08-car-crash-metal-sweetener-freesound-675469.mp3"
GLASS = "impact/glass-break-1-freesound-371094.mp3"
METAL = "impact/impact-on-metal-freesound-726486.mp3"
CROWD = "ambience/19-football-crowd-reaction-to-goal-freesound-528799.mp3"
SEA = "ambience/sea-and-seagull-wave-freesound-410323.mp3"
COMPRESSOR = "ambience/industrial-compressor-freesound-478118.mp3"
WRENCH = "ambience/impact-wrench-freesound-458855.mp3"
CITY = "ambience/busy-city-05-freesound-462494.mp3"

OUT = {}


def rms(x):
	return float(np.sqrt(np.mean(np.square(x)))) or 1e-9


def at_rms(x, db):
	"""x scaled so its RMS sits db below 1 (a mixing balance, the final level is set by the encoder)."""
	return x * (10 ** (db / 20.0) / rms(x))


def stereo(rel, t0, t1):
	"""Both channels of a recording (mono recordings come back doubled)."""
	src = os.path.join(R.REC, rel)
	tmp = os.path.join(R.TMP, "st_%d.wav" % os.getpid())
	os.makedirs(R.TMP, exist_ok=True)
	import subprocess
	subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", src, "-ss", "%.3f" % t0, "-t", "%.3f" % (t1 - t0),
			"-ac", "2", "-ar", str(R.SR), "-c:a", "pcm_f32le", tmp], check=True)
	x, _ = sf.read(tmp, dtype="float64", always_2d=True)
	os.remove(tmp)
	return x


def loop2(x, xfade):
	"""make_loop for stereo arrays."""
	return np.stack([R.make_loop(x[:, c], xfade=xfade) for c in range(x.shape[1])], axis=1)


def save(name, x, sources, desc, kind, **extra):
	p = R.write_raw(name, x)
	lic = [dict(R.licence(s), source=s, cut=c) for s, c in sources]
	e = {"name": name, "kind": kind, "desc": desc, "seconds": round(len(x) / R.SR, 3),
		"channels": 1 if x.ndim == 1 else x.shape[1], "sources": lic}
	if kind == "loop":
		e["seam"] = round(R.seam(x), 3)
	e.update(extra)
	OUT[name] = e
	print("%-20s %-5s %6.2fs ch%d %s" % (name, kind, e["seconds"], e["channels"], ("seam %.2f" % e["seam"]) if kind == "loop" else ""), flush=True)
	return p


def oneshot(rel, t0, t1, fade_in=0.004, fade_out=0.15):
	x = R.load(rel, t0, t1)
	n_in = max(1, int(fade_in * R.SR))
	n_out = max(1, int(fade_out * R.SR))
	x[:n_in] *= np.linspace(0, 1, n_in)
	x[-n_out:] *= np.linspace(1, 0, n_out) ** 2
	return x


# ---------------------------------------------------------------- hover

def hover():
	# turbine: the jet's spool up whine at full speed (a steady 2.5 kHz tone over the roar)
	x = R.highpass(R.load(JET, 63.2, 67.9), 60.0)
	save("hover_turbine", R.make_loop(x, xfade=0.25, cycle_hz=2510.0), [(JET, [63.2, 67.9])],
		"Hover turbine: a recorded jet turbine at speed, whine over the roar", "loop", hz=2510.0)
	# hum: an electric turbine motor (1 kHz whine) played an octave down and darkened, so it hums
	x = R.load(MOTOR, 0.4, 8.6)
	y = np.interp(np.arange(0, len(x) - 1, 0.5), np.arange(len(x)), x)  # half speed: an octave down
	y = R.lowpass(R.highpass(y, 40.0), 1400.0)
	save("hover_hum", R.make_loop(y, xfade=0.3, cycle_hz=502.0), [(MOTOR, [0.4, 8.6])],
		"Hover hum: a recorded turbine motor an octave down, low passed", "loop", hz=502.0)


# ---------------------------------------------------------------- tyres, road, wind

def tyres():
	# three intensity steps of one real squeal family: light, mid (the old name, kept), heavy
	x = R.highpass(R.load(SQ1, 0.5, 3.9), 200.0)
	save("tyre_squeal_light", R.make_loop(x, xfade=0.2), [(SQ1, [0.5, 3.9])],
		"Tyre squeal, light: a recorded Chrysler LHS squeal at its softest steady part", "loop")
	x = R.highpass(R.load(SQ1, 4.9, 7.6), 200.0)
	save("tyre_squeal", R.make_loop(x, xfade=0.2), [(SQ1, [4.9, 7.6])],
		"Tyre squeal, mid: a recorded Chrysler LHS squeal, its steady middle", "loop")
	x = R.highpass(R.load(SQ2, 3.0, 7.4), 200.0)
	save("tyre_squeal_heavy", R.make_loop(x, xfade=0.25), [(SQ2, [3.0, 7.4])],
		"Tyre squeal, heavy: a recorded Chrysler LHS squeal at full lock with its loud peaks", "loop")
	# road roll: cabin road noise (tarmac) and close tyres on gravel
	x = R.highpass(R.load(CABIN, 10.0, 22.0), 30.0)
	save("road_tarmac", R.make_loop(x, xfade=0.6), [(CABIN, [10.0, 22.0])],
		"Road roll on tarmac: recorded road noise inside a moving car", "loop")
	x = R.highpass(R.load(GRAVEL, 16.0, 28.0), 40.0)
	save("road_gravel", R.make_loop(x, xfade=0.6), [(GRAVEL, [16.0, 28.0])],
		"Road roll on gravel: a recorded car tyre rolling on gravel, close", "loop")
	# wind rush at speed: strong field wind, low cut so it reads as air rushing past
	x = R.highpass(R.load(WIND, 40.0, 56.0), 60.0)
	save("wind_rush", R.make_loop(x, xfade=1.0), [(WIND, [40.0, 56.0])],
		"Wind rush at speed: recorded strong wind gusts over open land", "loop")
	# gravel spray: a short burst of the gravel roll, pushed and shaped like stones thrown
	x = R.highpass(R.load(GRAVEL, 17.0, 18.4), 150.0)
	env = np.minimum(1.0, np.linspace(0, 8, len(x))) * np.exp(-np.linspace(0, 2.5, len(x)))
	save("gravel_spray", x * env, [(GRAVEL, [17.0, 18.4])], "Gravel spray: a burst of recorded gravel under a tyre", "oneshot")


# ---------------------------------------------------------------- impacts

def impacts():
	x = R.highpass(R.load(SCRAPE, 3.3, 9.0), 100.0)
	save("scrape_loop", R.make_loop(x, xfade=0.3), [(SCRAPE, [3.3, 9.0])],
		"Wall slide: a recorded long metal scrape, looped", "loop")
	save("crash_metal", oneshot(CRASH, 0.0, 3.6, fade_out=0.6), [(CRASH, [0.0, 3.6])],
		"Metal crunch: a recorded car crash metal sweetener (craigsmith)", "oneshot")
	save("glass_break", oneshot(GLASS, 0.15, 1.6, fade_out=0.3), [(GLASS, [0.15, 1.6])],
		"Glass break: recorded breaking glass", "oneshot")
	save("bump_metal", oneshot(METAL, 0.0, 1.2, fade_out=0.5), [(METAL, [0.0, 1.2])],
		"Light bump: a recorded impact on metal, cut short", "oneshot")


# ---------------------------------------------------------------- ambience

def place_events(bed, event, times, gain_db):
	y = bed.copy()
	e = at_rms(event, gain_db)
	for t in times:
		i = int(t * R.SR)
		n = min(len(e), len(y) - i)
		if n > 0:
			y[i:i + n] += e[:n]
	return y


def ambience():
	# Saltline: wind over open flats, the lagoon's water and gulls, distant machinery
	wind = R.highpass(stereo(WIND, 20.0, 52.0), 60.0)
	sea = R.highpass(stereo(SEA, 8.0, 40.0), 120.0)
	mach = R.lowpass(R.highpass(stereo(COMPRESSOR, 18.0, 50.0), 50.0), 700.0)  # far away: the highs are gone
	bed = at_rms(wind, -20) + at_rms(sea, -27) + at_rms(mach, -31)
	save("amb_saltline", loop2(bed, 2.0), [(WIND, [20.0, 52.0]), (SEA, [8.0, 40.0]), (COMPRESSOR, [18.0, 50.0])],
		"Saltline bed: recorded wind over open farmland, sea and gulls, a distant compressor", "loop", group="ambience")
	# street circuit: a busy city street, traffic and people
	city = R.highpass(stereo(CITY, 0.0, 30.0), 40.0)
	save("amb_city", loop2(city, 2.0), [(CITY, [0.0, 30.0])],
		"City street bed: recorded busy city traffic, horns and people", "loop", group="ambience")
	# grandstand crowd bed and its cheer swell hook
	crowd = R.highpass(stereo(CROWD, 12.0, 42.0), 60.0)
	save("amb_crowd", loop2(crowd, 2.0), [(CROWD, [12.0, 42.0])],
		"Grandstand bed: a recorded football crowd, steady", "loop", group="ambience")
	cheer = stereo(CROWD, 1.0, 9.0)
	n = int(2.5 * R.SR)
	cheer[-n:] *= np.linspace(1, 0, n)[:, None] ** 2
	save("crowd_cheer", cheer, [(CROWD, [1.0, 9.0])], "Cheer swell: a recorded crowd roaring up and settling", "oneshot")
	# pit garage: compressor hum and impact wrench bursts
	comp = R.highpass(stereo(COMPRESSOR, 20.0, 44.0), 50.0)
	wr = R.highpass(stereo(WRENCH, 7.0, 12.0), 100.0)
	pit = place_events(at_rms(comp, -30), wr, [2.0, 11.0, 17.5], -24)
	save("amb_pit", loop2(pit, 1.5), [(COMPRESSOR, [20.0, 44.0]), (WRENCH, [7.0, 12.0])],
		"Pit garage bed: a recorded compressor with impact wrench bursts", "loop", group="ambience")
	# start line: the crowd further off and calmer, the pit tools behind it
	crowd_far = R.lowpass(R.highpass(stereo(CROWD, 44.0, 66.0), 80.0), 5000.0)
	start = at_rms(crowd_far, -20) + at_rms(R.lowpass(pit[:len(crowd_far)], 4000.0), -36)
	save("amb_startline", loop2(start, 2.0), [(CROWD, [44.0, 66.0]), (COMPRESSOR, [20.0, 44.0]), (WRENCH, [7.0, 12.0])],
		"Start line bed: a recorded crowd further off, pit tools behind", "loop", group="ambience")
	# emitters the track can place: machinery (mono) and gulls over water (mono)
	m = R.highpass(R.load(COMPRESSOR, 18.0, 42.0), 50.0)
	save("amb_machinery", R.make_loop(m, xfade=1.0), [(COMPRESSOR, [18.0, 42.0])],
		"Machinery emitter: a recorded industrial compressor", "loop", group="ambience")
	g = R.highpass(R.load(SEA, 40.0, 66.0), 120.0)
	save("amb_gulls", R.make_loop(g, xfade=1.5), [(SEA, [40.0, 66.0])],
		"Water and gulls emitter: recorded sea wash and seagulls", "loop", group="ambience")


def main():
	hover()
	tyres()
	impacts()
	ambience()
	with open(os.path.join(R.HERE, "raw", "recorded.json"), "w") as f:
		json.dump(OUT, f, indent=1)


if __name__ == "__main__":
	main()
