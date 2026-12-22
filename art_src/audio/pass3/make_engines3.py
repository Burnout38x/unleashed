"""Third sound pass: engine and electric drive loops cut from real recordings.

Each set is one recording (or, for the heavy V8, one car), so the layers of a set
share one engine's voice. A layer is a stretch where the revs barely move (a dyno
hold, a slow sweep, a cruise); its leftover drift is flattened along its own phase
(pass2/reclib.flatten), then it is looped with an equal power crossfade
(reclib.make_loop). hz is the firing (or whine) frequency the loop holds, in the
set's own units: tracked frequency times the family factor (the tracker can lock
onto a harmonic; the factor puts every layer of a set on one scale, checked by
comparing spectra of neighbouring layers at their crossover, see check_family).

On load layers: idle, low, mid, upper, high. Off load layers: overrun (high revs
falling with the throttle shut) and overrun_low (lower revs falling).

Recordings and licences: art_src/audio/recorded3/*.licence.json (and, for the four
cylinder set, art_src/audio/recorded/engine, the Audi recording of the second pass).

Run: ~/.creator-tools/earshot/venv/bin/python -I art_src/audio/pass3/make_engines3.py [set ...]
Writes pass3/raw/<name>.wav and pass3/raw/engines3.json.
"""
import json
import os
import sys

import numpy as np
import soundfile as sf
from scipy import signal

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "pass2"))
import reclib as R  # noqa: E402

R.REC = os.path.normpath(os.path.join(HERE, ".."))  # paths below are relative to art_src/audio
R.HERE = HERE  # write_raw writes into pass3/raw
RAW = os.path.join(HERE, "raw")

FRS = "recorded3/dynojet-scion-fr-s-freesound-183654.mp3"
AUDI = "recorded/engine/audi-a4-allroad-20tfsi-engine-rpm-ramp-fast-mono-freesound-425384.mp3"
MUSTANG = "recorded3/mustang-9-freesound-205511.mp3"
F360 = "recorded3/ferrari-360-spider-engine-sound-freesound-241083.mp3"
TRAIN = "recorded3/train-on-board-accelerating-decelerating-freesound-237998.mp3"
SKYTRAIN = "recorded/engine/skytrain-acceleration-fs-freesound-87317.mp3"
TRAIN2 = "recorded3/train-depart-fast-1-freesound-341202.mp3"

# set: {"what": ..., "layers": {slot: (file name, source, t0, t1, band lo, band hi, family)}}
SLOTS = ["idle", "low", "mid", "upper", "high", "overrun", "overrun_low"]
SETS = {
	"heavy": {"what": "Ford Mustang V8 driven in gear (CC0 recording): deep, low revving",
		"prefix": "eng_heavy_",
		"layers": {
			"idle": (MUSTANG, 27.0, 29.2, 15, 40, 1.0),
			"low": (MUSTANG, 20.2, 21.8, 18, 45, 1.0),
			"mid": (MUSTANG, 3.26, 3.9, 22, 60, 1.0),
			"upper": (MUSTANG, 24.0, 25.5, 28, 70, 1.0),
			"high": (MUSTANG, 22.8, 23.3, 30, 80, 1.0),
			"overrun": ("derive", "upper", 2500.0),
			"overrun_low": ("derive", "low", 2000.0),
		}},
	"flat4": {"what": "Scion FR-S flat four on a DynoJet (CC0 recording): a boxer engine pulling through the revs",
		"prefix": "eng_flat4_",
		"layers": {
			"idle": (FRS, 2.1, 3.5, 22, 60, 1.0),
			"low": (FRS, 6.3, 6.9, 30, 80, 1.0),
			"mid": (FRS, 9.3, 10.0, 40, 100, 1.0),
			"upper": (FRS, 14.3, 14.9, 80, 200, 2.0 / 3.0),
			"high": (FRS, 21.6, 22.6, 40, 100, 2.0),
			"overrun": (FRS, 18.75, 19.4, 40, 100, 2.0),
			"overrun_low": None,
		}},
	"perf": {"what": "Audi A4 2.0 TFSI turbo four, stationary rev ramp (CC BY recording of the second pass)",
		"prefix": "eng_",
		"layers": {
			"idle": (AUDI, 1.0, 4.6, 20, 40, 1.0),
			"low": (AUDI, 5.8, 7.1, 25, 50, 1.0),
			"mid": (AUDI, 8.3, 8.75, 35, 80, 1.0),
			"upper": (AUDI, 12.4, 13.3, 20, 45, 3.0),
			"high": (AUDI, 18.3, 19.3, 100, 180, 1.0),
			"overrun": (AUDI, 20.0, 21.0, 60, 120, 1.5),
			"overrun_low": (AUDI, 22.0, 23.0, 50, 100, 1.5),
		}},
	"v8hi": {"what": "Ferrari 360 V8, a high revving flat plane V8 (CC0 recording): idle and free revs",
		"prefix": "eng_v8hi_",
		"layers": {
			"idle": (F360, 19.0, 25.5, 25, 60, 1.0),
			"low": (F360, 10.45, 10.85, 40, 100, 1.0),
			"mid": (F360, 12.0, 12.4, 60, 160, 1.0),
			"upper": (F360, 14.2, 14.6, 80, 200, 1.0),
			"high": (F360, 15.0, 15.6, 110, 240, 1.0),
			"overrun": ("derive", (F360, 12.4, 13.9, 80, 160, 1.0), 4500.0),
			"overrun_low": None,
		}},
}
# Electric whines: (source, t0, t1, band lo, hi) tracked by the strongest narrow peak.
# The _tr_ loops are the train's traction motor at five speeds (for the hybrid); the
# hover_ loops are each hover car's main whine (turbine slot) and higher whine.
WHINES = {
	"_tr_545": (TRAIN, 1.4, 2.6, 450, 700),
	"_tr_610": (TRAIN, 33.6, 36.0, 500, 750),
	"_tr_700": (TRAIN, 24.2, 25.8, 600, 800),
	"_tr_785": (TRAIN, 7.4, 8.6, 650, 900),
	"_tr_860": (TRAIN, 52.0, 55.0, 750, 1000),
	"_tr_coast": (TRAIN, 37.0, 39.5, 750, 1000),
	# hover drives (pure electric): a main whine and a higher one for each hover set
	"hover_turbine": (TRAIN, 1.4, 2.6, 450, 700),
	"hover_whine": (TRAIN, 24.2, 25.8, 600, 800),
	"hover_mantis_turbine": (TRAIN, 33.6, 36.0, 500, 750),
	"hover_mantis_whine": (SKYTRAIN, 10.2, 11.0, 420, 640),
	"hover_halo_turbine": (TRAIN2, 1.0, 6.0, 1000, 1200),
	"hover_halo_whine": (TRAIN, 52.0, 55.0, 750, 1000),
	"hover_zenith_turbine": (TRAIN, 7.4, 8.6, 650, 900),
	"hover_zenith_whine": (TRAIN, 37.0, 39.5, 750, 1000),
}
HUM = ("hover_hum", TRAIN, 1.0, 9.0, 260.0)  # traction motor hum under the whine: the train's low band
# The electric character is a hybrid: the traction motor whine of the train over the
# perf engine. Each whine is resampled so its frequency keeps one ratio to the engine
# layer's firing frequency (a motor geared to the engine), then made exactly as long
# as a whole number of engine loops, so the mix loops cleanly.
HYBRID = {
	"eng_elec_idle": ("eng_idle", "_tr_545", 0.0),
	"eng_elec_low": ("eng_low", "_tr_610", -1.0),
	"eng_elec_mid": ("eng_mid", "_tr_860", -3.0),
	"eng_elec_upper": ("eng_upper", "_tr_860", -5.0),
	"eng_elec_high": ("eng_high", "_tr_860", -7.0),
	"eng_elec_overrun": ("eng_overrun", "_tr_coast", -6.0),
	"eng_elec_overrun_low": ("eng_overrun_low", "_tr_610", -9.0),
}
WHINE_PER_HZ = 10.0  # whine frequency over engine firing frequency


def track_peak(x, lo, hi, sr=R.SR):
	"""Frequency of the strongest narrow peak (prominence over the local median) every 20 ms."""
	from scipy import ndimage
	f, t, Z = signal.stft(x, sr, nperseg=8192, noverlap=8192 - 882)
	A = 20 * np.log10(np.abs(Z) + 1e-9)
	band = (f >= lo) & (f <= hi)
	base = ndimage.median_filter(A, size=(41, 1))
	prom = (A - base)[band]
	k = np.argmax(prom, axis=0)
	hz = f[band][k]
	hz = signal.medfilt(hz, 7)
	return t, hz, float(np.median(hz))


def flatten_whine(x, lo, hi, sr=R.SR):
	ts, hz, med = track_peak(x, lo, hi, sr)
	n = len(x)
	f = np.interp(np.arange(n) / sr, ts, hz)
	rate = f / med
	phase = np.cumsum(rate) / sr
	m = int(phase[-1] * sr)
	src = np.interp(np.arange(m) / sr, phase, np.arange(n))
	y = np.interp(src, np.arange(n), x)
	spread = 100.0 * (np.percentile(hz, 95) / np.percentile(hz, 5) - 1.0)
	return y, med, spread


def hybrid(name, data):
	eng_n, wh_n, db = HYBRID[name]
	p, _ = sf.read(os.path.join(RAW, eng_n + ".wav"))
	w, _ = sf.read(os.path.join(RAW, wh_n + ".wav"))
	want = WHINE_PER_HZ * data[eng_n]["hz"]
	shift = want / data[wh_n]["hz"]
	w = signal.resample(w, int(round(len(w) / shift)))  # periodic resample: the loop stays seamless
	# whole numbers of engine loops (n) and whine loops (m) of nearly the same length
	# (whine loop lengths may be cut shorter first: any stretch of a steady whine loops)
	best = None
	for a in range(1, 9):
		for b in range(1, 9):
			for cut in (1.0, 0.9, 0.8, 0.7, 0.6, 0.5):
				err = abs(np.log(b * len(w) * cut / (a * len(p))))
				if err < 0.03 and a * len(p) < 5.0 * R.SR and (best is None or a * len(p) < best[0] * len(p)):
					best = (a, b, cut)
	if best is None:
		best = min(((a, b, 1.0) for a in range(1, 9) for b in range(1, 9)), key=lambda q: abs(np.log(q[1] * len(w) / (q[0] * len(p)))))
	n, m, cutf = best
	if cutf < 1.0:
		w = R.make_loop(w[:int(len(w) * cutf) + int(0.05 * R.SR)], xfade=0.05)
	stretch = n * len(p) / (m * len(w))
	w2 = signal.resample(np.tile(w, m), n * len(p))
	rms = lambda a: float(np.sqrt(np.mean(a ** 2))) or 1e-9
	g = 10 ** (db / 20.0) * rms(p) / rms(w2)
	mix = np.tile(p, n) + w2 * g
	R.write_raw(name, mix)
	e = dict(data[eng_n])
	e.update({"name": name, "seconds": round(len(mix) / R.SR, 3), "seam": round(R.seam(mix), 3), "engine_layer": eng_n,
		"whine": {"layer": wh_n, "hz": round(data[wh_n]["hz"] * shift / stretch, 2), "shift": round(shift, 3),
			"source": data[wh_n]["source"], "cut": data[wh_n]["cut"], "licence": data[wh_n]["licence"]}})
	return e


def hum():
	name, src, t0, t1, cut = HUM
	x = R.load(src, t0, t1)
	x = R.lowpass(R.highpass(x, 30.0), cut, order=4)
	loop = R.make_loop(x, xfade=0.3)
	R.write_raw(name, loop)
	return {"name": name, "hz": None, "seconds": round(len(loop) / R.SR, 3), "seam": round(R.seam(loop), 3),
		"source": src, "cut": [t0, t1], "licence": lic(src)}


def lic(src):
	with open(os.path.join(R.REC, src + ".licence.json")) as f:
		return json.load(f)


def build_layer(name, spec):
	src, t0, t1, lo, hi, fam = spec[:6]
	x = R.load(src, t0, t1)
	x = R.highpass(x, 18.0)
	if len(spec) > 6:  # a whistle above the engine (the dyno's rollers): low passed out
		x = R.lowpass(x, spec[6], order=4)
	y, med, spread = R.flatten(x, lo, hi)
	y, med2, _ = R.flatten(y, lo, hi)
	xf = 0.12 if len(y) > R.SR * 1.6 else (0.07 if len(y) > R.SR * 0.6 else 0.04)
	loop = R.make_loop(y, xfade=xf, cycle_hz=med2)
	R.write_raw(name, loop)
	return {"name": name, "hz": round(med2 * fam, 2), "tracked_hz": round(med2, 2), "family": round(fam, 4),
		"drift_percent": round(spread, 1), "seconds": round(len(loop) / R.SR, 3), "seam": round(R.seam(loop), 3),
		"source": src, "cut": [t0, t1], "licence": lic(src)}


def derive_overrun(name, base, cut):
	"""Off load: the recordings' lift offs fall too fast to loop, so the overrun loops are
	the set's own on load loop at those revs, low passed and a little rough (throttle shut:
	the bright induction roar gone)."""
	x, _ = sf.read(os.path.join(RAW, base["name"] + ".wav"))
	n = len(x)
	t = np.tile(x, 3)  # filtered as a loop (three copies, the middle kept), so the seam stays clean
	t = R.lowpass(t, cut, order=4)
	y = t[n:2 * n]
	R.write_raw(name, y)
	e = dict(base)
	e.update({"name": name, "seconds": round(len(y) / R.SR, 3), "seam": round(R.seam(y), 3),
		"derived_from": base["name"], "lowpass_hz": cut})
	return e


def build_whine(name, spec):
	src, t0, t1, lo, hi = spec
	x = R.load(src, t0, t1)
	x = R.highpass(x, 30.0)
	y, med, spread = flatten_whine(x, lo, hi)
	xf = 0.12 if len(y) > R.SR * 1.6 else 0.07
	loop = R.make_loop(y, xfade=xf)
	R.write_raw(name, loop)
	return {"name": name, "hz": round(med, 2), "drift_percent": round(spread, 1), "seconds": round(len(loop) / R.SR, 3),
		"seam": round(R.seam(loop), 3), "source": src, "cut": [t0, t1], "licence": lic(src)}


def spectrum_at(name, hz, f_target, sr=R.SR):
	x, _ = sf.read(os.path.join(RAW, name + ".wav"))
	y = signal.resample_poly(x, 1000, int(round(1000 * f_target / hz)))  # plays at f_target
	f, P = signal.welch(y, sr, nperseg=8192)
	band = (f > 20) & (f < 3000)
	return np.log10(P[band] + 1e-12)


def check_family(a, b):
	"""Spectral correlation of layers a and b both pitched to their crossover, for b's
	frequency times 0.5, 2/3, 1, 1.5 and 2: the best factor should be 1."""
	f = np.sqrt(a["hz"] * b["hz"])
	sa = spectrum_at(a["name"], a["hz"], f)
	out = {}
	for k in (0.5, 2.0 / 3.0, 1.0, 1.5, 2.0):
		sb = spectrum_at(b["name"], b["hz"] * k, f)
		n = min(len(sa), len(sb))
		out[round(k, 3)] = round(float(np.corrcoef(sa[:n], sb[:n])[0, 1]), 3)
	return out


def main():
	os.makedirs(RAW, exist_ok=True)
	p = os.path.join(RAW, "engines3.json")
	data = json.load(open(p)) if os.path.exists(p) else {}
	only = sys.argv[1:]
	for s, spec in SETS.items():
		if only and s not in only:
			continue
		info = {}
		for slot in SLOTS:
			name = spec["prefix"] + slot
			sp = spec["layers"][slot]
			if sp is None:  # no off load recording that earshot hears as an engine: the on load layers play quieter
				data.pop(name, None)
				p_raw = os.path.join(RAW, name + ".wav")
				if os.path.exists(p_raw):
					os.remove(p_raw)
				continue
			if sp[0] == "derive":
				base = info[sp[1]] if isinstance(sp[1], str) else build_layer("_base_" + name, sp[1])
				e = derive_overrun(name, base, sp[2])
				if not isinstance(sp[1], str):
					os.remove(os.path.join(RAW, "_base_" + name + ".wav"))
			else:
				e = build_layer(name, sp)
			e["set"], e["slot"] = s, slot
			info[slot] = e
			data[name] = e
			print("%-22s hz %7.2f drift %5.1f%%  %.2fs seam %.2f" % (name, e["hz"], e["drift_percent"], e["seconds"], e["seam"]), flush=True)
		for a, b in zip(SLOTS[:4], SLOTS[1:5]):  # noqa: B007
			c = check_family(info[a], info[b])
			best = max(c, key=c.get)
			print("   family %s->%s %s best x%s%s" % (a, b, c, best, "" if best == 1.0 else "  <-- check"), flush=True)
	if not only or "whines" in only:
		for n, spec in WHINES.items():
			e = build_whine(n, spec)
			data[n] = e
			print("%-22s hz %7.2f drift %5.1f%%  %.2fs seam %.2f" % (n, e["hz"], e["drift_percent"], e["seconds"], e["seam"]), flush=True)
	if not only or "hybrid" in only:
		for n in HYBRID:
			data[n] = hybrid(n, data)
			print("%-22s hz %7.2f whine %7.2f (x%.2f)  %.2fs seam %.2f" % (n, data[n]["hz"], data[n]["whine"]["hz"], data[n]["whine"]["shift"], data[n]["seconds"], data[n]["seam"]), flush=True)
		data["hover_hum"] = hum()
	with open(p, "w") as f:
		json.dump(data, f, indent=1)


if __name__ == "__main__":
	main()
