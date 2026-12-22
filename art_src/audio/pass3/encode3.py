"""Encodes the third pass into the game and merges it into games/unleashed/audio/manifest.json.

Engines and hover drives: pass3/raw/<name>.wav (made by make_engines3.py) become mono
OGG Vorbis loops in games/unleashed/audio/sounds, levelled to the engine group target,
turned to start at a calm point, measured (ebur128 loudness, true peak, loop seam) and
given their sources, licences and earshot result (pass3/earshot3.json, made by
listen3.py). A loop shorter than 0.8 s is written twice over (still seamless) so its
integrated loudness can be measured. Engine files of the second pass that no set uses
any more are removed from the folder and the manifest.

Interface sounds: games/unleashed/audio/sounds/ui_*.wav are made by the launcher's
tools_src/sounds/make_sounds.py --game (one family for launcher and game, cut from CC0
recordings, sources in art_src/audio/ui_rec); here they are only measured and recorded.
Their group target is -31.5 LUFS momentary maximum: quiet, well under the effects.

Run after make_engines3.py and listen3.py:
    ~/.creator-tools/earshot/venv/bin/python -I art_src/audio/pass3/encode3.py
"""
import json
import os
import re
import sys

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
AUDIO_SRC = os.path.normpath(os.path.join(HERE, ".."))
sys.path.insert(0, AUDIO_SRC)
sys.path.insert(0, os.path.join(AUDIO_SRC, "pass2"))
import encode as E  # noqa: E402
import encode2 as E2  # noqa: E402

U = E.U
G = E.G
RAW = os.path.join(HERE, "raw")
MANIFEST = os.path.join(G, "audio", "manifest.json")
SOUNDS = os.path.join(G, "audio", "sounds")
ENGINE_TARGET = -20.0
UI_TARGET = -31.5

WHAT = {
	"perf": "Turbo four (Audi A4 2.0 TFSI, stationary rev ramp)",
	"heavy": "V8 (Ford Mustang, driven in gear)",
	"flat4": "Flat four boxer (Scion FR-S on a DynoJet)",
	"v8hi": "High revving flat plane V8 (Ferrari 360)",
}
SLOT_WORDS = {"idle": "idle", "low": "low revs", "mid": "mid revs", "upper": "upper revs", "high": "high revs",
	"overrun": "off load", "overrun_low": "off load, lower revs"}
HOVER_WHAT = "Electric drive whine: a train's traction motor"

UI = {
	"ui_move": ("Interface move: one soft muted switch tick", ["switch"]),
	"ui_select": ("Interface select: a slightly brighter double tick", ["clack", "switch"]),
	"ui_back": ("Interface back: a low soft wooden thud", ["knock"]),
	"ui_error": ("Interface error: a dull short muffled knock", ["pat"]),
	"ui_purchase": ("Interface confirm (purchase): a soft thud, then the double tick", ["knock", "clack", "switch"]),
	"ui_reward": ("Interface reward: a restrained low air swell (earshot, free for any use) with the double tick on top", ["clack", "switch"]),
}
UI_SRC = {
	"switch": "ui_rec/switch-click-4-freesound-164549.mp3",
	"clack": "ui_rec/quick-clack-freesound-443328.mp3",
	"knock": "ui_rec/wood-knock-freesound-369710.mp3",
	"pat": "ui_rec/wood-pat-05-freesound-137086.mp3",
}


def lic_of(rel):
	with open(os.path.join(AUDIO_SRC, rel + ".licence.json")) as f:
		d = json.load(f)
	d["file"] = os.path.join(AUDIO_SRC, rel)
	return d


def src_record(lic, cut=None):
	r = E2.source_record(lic, cut)
	return r


def what_of(name, e):
	if name.startswith("hover_hum"):
		return "Electric drive hum: the low band of a train's traction motor"
	if name.startswith("hover_"):
		return "%s at about %d Hz" % (HOVER_WHAT, round(e["hz"]))
	if name.startswith("eng_elec_"):
		slot = name[len("eng_elec_"):]
		return "Hybrid drive %s: a train's traction motor whine (about %d Hz) over the turbo four" % (SLOT_WORDS[slot], round(e["whine"]["hz"]))
	s = e["set"]
	txt = "%s, %s, firing frequency about %.0f Hz" % (WHAT[s], SLOT_WORDS[e["slot"]], e["hz"])
	if "derived_from" in e:
		txt += " (the %s loop, low passed at %d Hz)" % (e["derived_from"], e["lowpass_hz"])
	return txt


def main():
	eng = json.load(open(os.path.join(RAW, "engines3.json")))
	heard = json.load(open(os.path.join(HERE, "earshot3.json")))
	new = []
	for name in sorted(eng):
		if name.startswith("_"):
			continue
		e = eng[name]
		raw = os.path.join(RAW, name + ".wav")
		data, sr = sf.read(raw, always_2d=True)
		data = data.mean(axis=1, keepdims=True)
		if len(data) < 0.8 * sr:
			data = np.tile(data, (int(np.ceil(0.8 * sr / len(data))), 1))
		g = 10 ** ((ENGINE_TARGET - E.loudness_of(data, sr, True)) / 20.0)
		data = E2.calm_start(E.soft_limit(data * g))
		out = os.path.join(SOUNDS, name + ".ogg")
		for _ in range(4):
			E2.write(out, data, sr, "engine")
			m = E.ebur(out)
			tp = m["true_peak_dbtp"]
			if tp is None or tp <= E.TRUE_PEAK_MAX:
				break
			data = data * 10 ** ((E.TRUE_PEAK_MAX - 0.1 - tp) / 20.0)
		srcs = [src_record(lic_of(e["source"]), e["cut"])]
		if "whine" in e:
			srcs.append(src_record(lic_of(e["whine"]["source"]), e["whine"]["cut"]))
		meta = sf.info(out)
		h = heard[name]
		rec = {
			"name": name,
			"file": "res://" + os.path.relpath(out, U).replace(os.sep, "/"),
			"made_by": "art_src/audio/pass3/make_engines3.py, loop \"%s\"" % name,
			"what": what_of(name, e),
			"seconds": round(meta.frames / meta.samplerate, 3),
			"channels": meta.channels,
			"loop": True,
			"group": "engine",
			"target_lufs": ENGINE_TARGET,
			"integrated_lufs": m["integrated_lufs"],
			"momentary_max_lufs": m["momentary_max_lufs"],
			"true_peak_dbtp": m["true_peak_dbtp"],
			"bytes": os.path.getsize(out),
			"recorded": True,
			"licence": " and ".join(sorted({s["licence"] for s in srcs})),
			"sources": srcs,
			"layer_hz": e["hz"],
			"earshot": {"words": h["words"], "z": h["z"], "heard_as": h.get("heard_as", "as is"),
				"top_guesses": [[t.get("term"), round(float(t.get("z", 0)), 2)] for t in h.get("top_tags", [])[:3]] if h.get("top_tags") and isinstance(h["top_tags"][0], dict) else h.get("top_tags", [])[:3]},
		}
		if "whine" in e:
			rec["whine_hz"] = e["whine"]["hz"]
		rec["seam_ratio"], rec["frames"] = E.seam(out)
		new.append(rec)
		print("%-24s %5.2fs I=%s TP=%s seam %.2f %dkB z %.2f" % (name, rec["seconds"], rec["integrated_lufs"], rec["true_peak_dbtp"],
				rec["seam_ratio"], rec["bytes"] // 1024, h["z"]), flush=True)
	ui_heard = json.load(open(os.path.join(HERE, "earshot_ui.json")))
	for name, (what, keys) in UI.items():
		out = os.path.join(SOUNDS, name + ".wav")
		m = E.ebur(out, pad=True)
		meta = sf.info(out)
		srcs = [src_record(lic_of(UI_SRC[k])) for k in keys]
		h = ui_heard[name]
		new.append({
			"name": name,
			"file": "res://" + os.path.relpath(out, U).replace(os.sep, "/"),
			"made_by": "launcher/tools_src/sounds/make_sounds.py --game, sound \"%s\"" % name,
			"what": what,
			"seconds": round(meta.frames / meta.samplerate, 3),
			"channels": meta.channels,
			"loop": False,
			"group": "interface",
			"target_lufs": UI_TARGET,
			"integrated_lufs": m["integrated_lufs"],
			"momentary_max_lufs": m["momentary_max_lufs"],
			"true_peak_dbtp": m["true_peak_dbtp"],
			"bytes": os.path.getsize(out),
			"recorded": True,
			"licence": "CC0 1.0",
			"sources": srcs,
			"earshot": h,
		})
		print("%-24s %5.2fs M=%s TP=%s z %.2f" % (name, meta.frames / meta.samplerate, m["momentary_max_lufs"], m["true_peak_dbtp"], h["z"]))
	with open(MANIFEST) as f:
		doc = json.load(f)
	names = {e["name"] for e in new}
	files = []
	for e in doc["files"]:
		if e["name"] in names:
			continue
		if e["name"].startswith("eng_"):  # a second pass engine loop no set uses now
			p = os.path.join(U, e["file"][len("res://"):])
			for q in (p, p + ".import"):
				if os.path.exists(q):
					os.remove(q)
			print("removed", e["name"])
			continue
		files.append(e)
	files += new
	total = 0
	for e in files:
		p = os.path.join(U, e["file"][len("res://"):])
		e["bytes"] = os.path.getsize(p)
		total += e["bytes"]
	doc["files"] = files
	doc["total_bytes"] = total
	doc["about"] = re.sub(r" Third pass.*$", "", doc["about"]) + (
		" Third pass (art_src/audio/pass3): engine sets and hover drives cut from recordings in art_src/audio/recorded3 "
		"(and two of the second pass), layer_hz the firing or whine frequency each loop holds; interface sounds cut from CC0 "
		"recordings in art_src/audio/ui_rec by launcher/tools_src/sounds/make_sounds.py --game, group interface target -31.5 LUFS.")
	with open(MANIFEST, "w") as f:
		json.dump(doc, f, indent=1)
	print("TOTAL %.2f MB in %d files (%d from the third pass)" % (total / 1048576.0, len(files), len(new)))


if __name__ == "__main__":
	main()
