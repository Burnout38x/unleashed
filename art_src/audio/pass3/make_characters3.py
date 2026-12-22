"""Writes games/unleashed/audio/engine_characters.json from the third pass loops.

Four characters (what audio.gd's character_for returns, by roster car id): perf, heavy,
elec and hover. Each character's own entry holds its default layer set. Engine sets
(more than one per character) are in "sets"; every roster car has a "tune": the set it
plays and its own rev range (firing frequency at rev 0 and rev 1) or, for hover cars,
its own pitch range, plus a mix (how loud the off load loops and the high whine are),
so no two cars sound the same. Layer frequencies come from pass3/raw/engines3.json.

Run: python3 art_src/audio/pass3/make_characters3.py
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
U = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(U, "games", "unleashed", "audio", "engine_characters.json")
ENG = json.load(open(os.path.join(HERE, "raw", "engines3.json")))
SLOTS = ["idle", "low", "mid", "upper", "high"]


def engine_set(prefix, what, rev_hz):
	names = [prefix + s for s in SLOTS]
	d = {"what": what, "layers": names, "layer_hz": [ENG[n]["hz"] for n in names]}
	for slot in ("overrun", "overrun_low"):
		n = prefix + slot
		d[slot] = n if n in ENG else ""
		d[slot + "_hz"] = ENG[n]["hz"] if n in ENG else 0.0
	d["rev_hz"] = rev_hz
	return d


def hover_set(name, what, pitch, whine_pitch):
	t = "hover_turbine" if name == "hover" else "hover_%s_turbine" % name
	w = "hover_whine" if name == "hover" else "hover_%s_whine" % name
	return {"what": what, "hover": True, "turbine": t, "turbine_hz": ENG[t]["hz"], "whine": w, "whine_hz": ENG[w]["hz"],
		"hum": "hover_hum", "pitch": pitch, "whine_pitch": whine_pitch}


def main():
	chars = {
		"perf": engine_set("eng_", "Turbo four: a recorded Audi 2.0 TFSI, idle to about 4000 rpm and its coast down", [27.0, 140.0]),
		"heavy": engine_set("eng_heavy_", "V8: a recorded Ford Mustang driven in gear, deep and low revving, for rammers and tanks", [22.5, 58.0]),
		"elec": engine_set("eng_elec_", "Hybrid electric: a recorded train traction motor whine geared to the turbo four, for top speed cars", [27.0, 150.0]),
		"hover": hover_set("hover", "Electric hover drive: recorded traction motor whines (no engine layers)", [0.85, 1.15], [0.85, 1.15]),
	}
	sets = {
		"flat4": engine_set("eng_flat4_", "Flat four boxer: a recorded Scion FR-S on a DynoJet", [32.0, 130.0]),
		"v8hi": engine_set("eng_v8hi_", "High revving flat plane V8: a recorded Ferrari 360", [36.0, 175.0]),
		"hover_mantis": hover_set("mantis", "Electric hover drive: train traction motor at 620 Hz, a light rail motor whine above it", [0.82, 1.2], [0.85, 1.2]),
		"hover_halo": hover_set("halo", "Electric hover drive: a train's high inverter whine at 1100 Hz, the traction motor at 860 Hz above it", [0.85, 1.18], [0.9, 1.2]),
		"hover_zenith": hover_set("zenith", "Electric hover drive: traction motor at 790 Hz, coasting whine above it", [0.8, 1.12], [0.82, 1.15]),
	}
	cars = {"blade": "perf", "pip": "perf", "bruiser": "heavy", "ridge": "perf", "vapor": "elec", "arc": "perf", "skiff": "hover",
		"rook": "heavy", "lumen": "perf", "mantis": "hover", "wraith": "perf", "cinder": "heavy", "tempest": "elec",
		"halo": "hover", "meridian": "perf", "zenith": "hover"}
	# set "" = the character's own; rev_hz for engines, pitch for hover; mix: overrun gain, high whine gain
	tunes = {
		"blade": {"set": "", "rev_hz": [27.0, 140.0], "overrun_gain": 0.8, "why": "balanced coupe: the turbo four through its whole range"},
		"pip": {"set": "flat4", "rev_hz": [34.0, 140.0], "overrun_gain": 0.7, "why": "tiny and nimble: the boxer four, revving high"},
		"bruiser": {"set": "", "rev_hz": [22.5, 58.0], "overrun_gain": 0.9, "why": "heavy rammer: the V8, low and deep"},
		"ridge": {"set": "flat4", "rev_hz": [28.0, 118.0], "overrun_gain": 0.8, "why": "all terrain: the boxer four held lower, more off load burble"},
		"vapor": {"set": "", "rev_hz": [27.0, 140.0], "overrun_gain": 0.6, "why": "top speed (rare): the hybrid, whine over the turbo four"},
		"arc": {"set": "v8hi", "rev_hz": [36.0, 165.0], "overrun_gain": 0.8, "why": "grip and track: the high revving V8"},
		"skiff": {"set": "", "pitch": [0.85, 1.12], "whine_gain": 0.6, "why": "entry hover: a low traction motor whine, the high whine kept back"},
		"rook": {"set": "", "rev_hz": [20.5, 54.0], "overrun_gain": 1.0, "why": "rammer: the V8 a little lower than Bruiser, more overrun"},
		"lumen": {"set": "", "rev_hz": [29.0, 160.0], "overrun_gain": 1.0, "why": "drifter: the turbo four revving higher, loud on the lift"},
		"mantis": {"set": "hover_mantis", "pitch": [0.82, 1.2], "whine_gain": 0.9, "why": "agile hover: a sharper motor whine, wide pitch"},
		"wraith": {"set": "v8hi", "rev_hz": [34.0, 185.0], "overrun_gain": 1.0, "why": "late braker: the V8 to its top, loud off throttle"},
		"cinder": {"set": "", "rev_hz": [19.0, 48.0], "overrun_gain": 0.8, "why": "heavy tank: the V8 at its lowest"},
		"tempest": {"set": "", "rev_hz": [30.0, 160.0], "overrun_gain": 0.7, "why": "top speed (legendary): the hybrid pulling higher"},
		"halo": {"set": "hover_halo", "pitch": [0.85, 1.18], "whine_gain": 1.0, "why": "flying hover: the high inverter whine"},
		"meridian": {"set": "v8hi", "rev_hz": [40.0, 190.0], "overrun_gain": 0.6, "why": "hunter: the V8 held higher, smooth on the lift"},
		"zenith": {"set": "hover_zenith", "pitch": [0.8, 1.12], "whine_gain": 0.8, "why": "drafter hover: a steady motor whine with the coasting whine above"},
	}
	doc = {
		"format": 2,
		"note": ("Engine sound of each roster car (roster/cars.json ids). cars: the character (perf, heavy, elec or hover); "
			"a car not listed gets the default. tunes: the layer set each car plays (\"\" = its character's own, else a name in "
			"sets) and its own rev range or pitch range and mix, so no two cars sound the same. Engine sets: five on load loops "
			"(layers, layer_hz the firing frequency each holds) crossfaded by revs, and off load loops (overrun, overrun_low; "
			"\"\" where no off load recording was heard as an engine, then the on load layers play quieter). rev_hz: frequency "
			"at rev 0 and rev 1, kept within about 20 to 40 percent of the outer layers so no loop is pitched far. Hover sets: "
			"a main whine (turbine), a higher whine and a hum, pitched within pitch and whine_pitch. All loops are recordings "
			"(manifest.json names them). Made by art_src/audio/pass3/make_characters3.py."),
		"default": "perf",
		"characters": chars,
		"sets": sets,
		"cars": cars,
		"tunes": tunes,
	}
	with open(OUT, "w") as f:
		json.dump(doc, f, indent=1)
	print("wrote", OUT)


if __name__ == "__main__":
	main()
