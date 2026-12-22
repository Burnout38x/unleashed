"""Engine loops of the second sound pass, cut from real recordings.

Three characters, each from one recording so the layers share one engine's
voice (layers from different engines would not blend when crossfaded):
  perf   balanced performance engine (the default): Audi A4 2.0 TFSI turbo four,
         a slow stationary rev ramp from idle to about 4200 rpm and back.
  heavy  heavy low engine (rammers and tanks): Case IH CX90 tractor diesel,
         stationary rev ramps.
  elec   high strung hybrid drive (top speed cars): SkyTrain traction motor
         whine, recorded as the train pulls away and cruises, over the perf engine.
For each layer a stretch where the revs barely move is cut, its leftover drift
is flattened (reclib.flatten) and it is looped with a crossfade (reclib.make_loop).
hz is the firing (or whine) frequency the loop holds; audio.gd pitches each
layer by wanted_hz / hz, so a layer is never pitched far from where it was recorded.

Run: ~/.creator-tools/earshot/venv/bin/python art_src/audio/pass2/make_engines.py
Writes pass2/raw/<name>.wav and pass2/raw/engines.json (layer frequencies).
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import reclib as R  # noqa: E402

AUDI = "engine/audi-a4-allroad-20tfsi-engine-rpm-ramp-fast-mono-freesound-425384.mp3"
TRACTOR = "engine/tractor-case-ii-cx90-engine-rpm-ramps-engine-off-m-freesound-425859.mp3"
SKYTRAIN = "engine/skytrain-acceleration-fs-freesound-87317.mp3"

# name: (source, start s, end s, track band lo, hi, family factor, description)
# family factor: the tracker can lock onto a sub harmonic family; the factor
# gives the true firing frequency so layers of one engine line up.
LAYERS = {
	"eng_idle": (AUDI, 0.5, 4.3, 20, 40, 1.0, "Performance engine idle: Audi A4 2.0 TFSI at about 780 rpm"),
	"eng_low": (AUDI, 9.0, 10.0, 45, 90, 1.0, "Performance engine low revs, about 1900 rpm, on the rise"),
	"eng_mid": (AUDI, 13.5, 15.0, 25, 45, 3.0, "Performance engine mid revs, about 2900 rpm, on the rise"),
	"eng_high": (AUDI, 17.7, 19.5, 110, 160, 1.0, "Performance engine high revs, about 4000 rpm, held"),
	"eng_overrun": (AUDI, 20.0, 21.4, 70, 110, 1.5, "Performance engine overrun: revs falling off throttle from about 4000 rpm"),
	"eng_heavy_idle": (TRACTOR, 18.0, 20.0, 20, 40, 1.0, "Heavy engine idle: Case IH CX90 tractor diesel"),
	"eng_heavy_low": (TRACTOR, 52.4, 54.5, 30, 50, 1.0, "Heavy engine low revs, held"),
	"eng_heavy_mid": (TRACTOR, 33.5, 35.3, 40, 65, 1.0, "Heavy engine mid revs, easing"),
	"eng_heavy_high": (TRACTOR, 45.3, 46.2, 55, 80, 1.0, "Heavy engine high revs, held"),
	"eng_heavy_overrun": (TRACTOR, 36.5, 38.4, 35, 55, 1.0, "Heavy engine overrun: diesel revs falling off throttle"),
	"_whine_idle": (SKYTRAIN, 28.5, 32.5, 220, 330, 1.0, "Traction motor whine at walking pace"),
	"_whine_low": (SKYTRAIN, 38.0, 48.0, 260, 340, 1.0, "Traction motor whine cruising"),
	"_whine_mid": (SKYTRAIN, 18.6, 21.0, 420, 650, 1.0, "Traction motor whine pulling hard"),
	"_whine_high": (SKYTRAIN, 21.6, 23.6, 520, 700, 1.0, "Traction motor whine near top speed"),
	"_whine_overrun": (SKYTRAIN, 49.5, 53.5, 260, 340, 1.0, "Traction motor whine coasting"),
}


def build(name):
	src, t0, t1, lo, hi, fam, desc = LAYERS[name]
	x = R.load(src, t0, t1)
	x = R.highpass(x, 18.0)
	y, med, spread = R.flatten(x, lo, hi)
	y, med, _ = R.flatten(y, lo, hi)  # a second pass takes out what the first left
	xf = 0.12 if len(y) > R.SR * 1.6 else 0.07
	loop = R.make_loop(y, xfade=xf, cycle_hz=med)
	R.write_raw(name, loop)
	lic = R.licence(src)
	return {
		"name": name, "hz": round(med * fam, 2), "tracked_hz": round(med, 2), "drift_percent": round(spread, 1),
		"seconds": round(len(loop) / R.SR, 3), "seam": round(R.seam(loop), 3), "source": src, "cut": [t0, t1],
		"desc": desc, "licence": lic,
	}


# The electric character is a hybrid: a recorded traction motor whine over the
# performance engine at the same rev point (a whine alone was heard as a train,
# not a car). The whine loop is resampled as a periodic signal (no seam) to a
# whole number of engine loops, so the mix loops cleanly; both then pitch together.
HYBRID = {
	"eng_elec_idle": ("eng_idle", "_whine_idle", "High strung hybrid drive idle: motor whine over the performance engine"),
	"eng_elec_low": ("eng_low", "_whine_low", "High strung hybrid drive low revs: motor whine over the engine"),
	"eng_elec_mid": ("eng_mid", "_whine_mid", "High strung hybrid drive mid revs: rising motor whine over the engine"),
	"eng_elec_high": ("eng_high", "_whine_high", "High strung hybrid drive high revs: high motor whine over the engine"),
	"eng_elec_overrun": ("eng_overrun", "_whine_overrun", "High strung hybrid drive overrun: coasting motor whine over the engine"),
}
# whine RMS against the engine RMS, dB: the high whines are piercing, so they sit lower
WHINE_DB = {"eng_elec_idle": 0.0, "eng_elec_low": 0.0, "eng_elec_mid": -2.0, "eng_elec_high": -7.0, "eng_elec_overrun": -7.0}


def hybrid(name, info):
	import soundfile as sf
	from scipy import signal
	eng_n, wh_n, desc = HYBRID[name]
	p, _ = sf.read(os.path.join(R.HERE, "raw", eng_n + ".wav"))
	w, _ = sf.read(os.path.join(R.HERE, "raw", wh_n + ".wav"))
	n = max(1, int(round(len(w) / len(p))))
	target = n * len(p)
	w2 = signal.resample(w, target)
	rms = lambda a: float(np.sqrt(np.mean(a ** 2))) or 1e-9
	g = 10 ** (WHINE_DB[name] / 20.0) * rms(p) / rms(w2)
	mix = np.tile(p, n) + w2 * g
	R.write_raw(name, mix)
	e = dict(info[eng_n])
	e.update({"name": name, "desc": desc, "seconds": round(target / R.SR, 3), "seam": round(R.seam(mix), 3),
			"whine": {"layer": wh_n, "hz": round(info[wh_n]["hz"] * len(w) / target, 2), "source": info[wh_n]["source"],
				"cut": info[wh_n]["cut"], "licence": info[wh_n]["licence"]}, "engine_layer": eng_n})
	return e


def main():
	out = {}
	only = sys.argv[1:]
	for n in LAYERS:
		if only and n not in only:
			continue
		e = build(n)
		out[n] = e
		print("%-20s hz %7.2f drift %5.1f%%  %.2fs seam %.2f" % (n, e["hz"], e["drift_percent"], e["seconds"], e["seam"]), flush=True)
	if not only:
		for n in HYBRID:
			out[n] = hybrid(n, out)
			print("%-20s hz %7.2f whine %7.2f  %.2fs seam %.2f" % (n, out[n]["hz"], out[n]["whine"]["hz"], out[n]["seconds"], out[n]["seam"]), flush=True)
	p = os.path.join(R.HERE, "raw", "engines.json")
	old = {}
	if os.path.exists(p) and only:
		with open(p) as f:
			old = json.load(f)
	old.update(out)
	with open(p, "w") as f:
		json.dump(old, f, indent=1)


if __name__ == "__main__":
	main()
