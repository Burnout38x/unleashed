"""Encodes the second pass sounds (pass2/raw) into the game, measures them the
same way as the first pass (encode.py: ebur128 loudness, true peak, loop seam)
and merges them into games/unleashed/audio/manifest.json. First pass entries
whose name a second pass sound takes are replaced; all others are kept as they
are (their files are not touched). total_bytes is recounted over every file.

Run after make_engines.py and make_recorded.py:
    ~/.creator-tools/earshot/venv/bin/python art_src/audio/pass2/encode2.py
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
import encode as E  # noqa: E402  (ebur, seam, soft_limit, loudness_of, targets)

U = E.U
G = E.G
RAW = os.path.join(HERE, "raw")
MANIFEST = os.path.join(G, "audio", "manifest.json")

TARGET = dict(E.GROUP_TARGET)
TARGET["ambience"] = -26.0  # beds sit well under engines, effects and music
VORBIS_Q = {"engine": 0.45, "ambience": 0.6, "effect": None}  # libsndfile compression level (0 best, 1 smallest)


def rel_src(path):
	return os.path.relpath(path, U).replace(os.sep, "/")


def source_record(lic, cut=None):
	page = lic["source_page"]
	m = re.search(r"/sounds/(\d+)", page)
	rec = {
		"freesound_id": int(m.group(1)) if m else None,
		"title": lic["title"],
		"author": lic["creator"],
		"licence": lic["licence"],
		"licence_url": lic["licence_url"],
		"page": page,
		"credit_line": lic["credit_line"],
		"licence_file": rel_src(lic["file"]) + ".licence.json",
	}
	if cut is not None:
		rec["cut_seconds"] = cut
	return rec


def entries():
	"""(name, raw path, kind, group, channels wanted, what, made_by, sources, extra)"""
	out = []
	with open(os.path.join(RAW, "engines.json")) as f:
		eng = json.load(f)
	for n, e in eng.items():
		if n.startswith("_"):
			continue
		srcs = [source_record(e["licence"], e["cut"])]
		extra = {"layer_hz": e["hz"]}
		if "whine" in e:
			srcs.append(source_record(e["whine"]["licence"], e["whine"]["cut"]))
			extra["whine_hz"] = e["whine"]["hz"]
		out.append((n, os.path.join(RAW, n + ".wav"), "loop", "engine", 1, e["desc"],
				"art_src/audio/pass2/make_engines.py, layer \"%s\"" % n, srcs, extra))
	with open(os.path.join(RAW, "recorded.json")) as f:
		rec = json.load(f)
	for n, e in rec.items():
		grp = e.get("group", "engine" if e["kind"] == "loop" else "effect")
		ch = e["channels"] if grp == "ambience" else 1
		srcs = [source_record(s, s.get("cut")) for s in e["sources"]]
		out.append((n, os.path.join(RAW, n + ".wav"), e["kind"], grp, ch, e["desc"],
				"art_src/audio/pass2/make_recorded.py, sound \"%s\"" % n, srcs, {}))
	return out


def out_path(name, kind, grp):
	if grp == "ambience" and kind == "loop":
		return os.path.join(G, "audio", "ambience", name + ".ogg")
	if kind == "loop":
		return os.path.join(G, "audio", "sounds", name + ".ogg")
	return os.path.join(G, "audio", "sounds", name + ".wav")


def write(out, data, sr, grp):
	if out.endswith(".ogg"):
		q = VORBIS_Q.get(grp)
		kw = {"compression_level": q} if q is not None else {}
		try:
			sf.write(out, data, sr, format="OGG", subtype="VORBIS", **kw)
		except TypeError:
			sf.write(out, data, sr, format="OGG", subtype="VORBIS")
	else:
		sf.write(out, data, sr, subtype="PCM_16")


def calm_start(data):
	"""A loop is circular: turn it so it starts where the wave is near zero and moving slowly,
	so the file's end and start (where the codec cuts) meet at a calm point."""
	x = np.abs(data).sum(axis=1)
	d = np.abs(np.diff(data, axis=0, prepend=data[-1:])).sum(axis=1)
	score = x + 2.0 * d
	i = int(np.argmin(score))
	return np.roll(data, -i, axis=0)


def main():
	os.makedirs(os.path.join(G, "audio", "ambience"), exist_ok=True)
	new = []
	for name, raw, kind, grp, ch, what, made_by, srcs, extra in entries():
		data, sr = sf.read(raw, always_2d=True)
		if ch == 1 and data.shape[1] > 1:
			data = data.mean(axis=1, keepdims=True)
		loop = kind == "loop"
		out = out_path(name, kind, grp)
		g = 10 ** ((TARGET[grp] - E.loudness_of(data, sr, loop)) / 20.0)
		data = E.soft_limit(data * g)
		if loop:
			data = calm_start(data)
		for _ in range(4):
			write(out, data, sr, grp)
			m = E.ebur(out, pad=not loop)
			tp = m["true_peak_dbtp"]
			if tp is None or tp <= E.TRUE_PEAK_MAX:
				break
			data = data * 10 ** ((E.TRUE_PEAK_MAX - 0.1 - tp) / 20.0)
		meta = sf.info(out)
		lic_set = sorted({s["licence"] for s in srcs})
		e = {
			"name": name,
			"file": "res://" + os.path.relpath(out, U).replace(os.sep, "/"),
			"made_by": made_by,
			"what": what,
			"seconds": round(meta.frames / meta.samplerate, 3),
			"channels": meta.channels,
			"loop": loop,
			"group": grp,
			"target_lufs": TARGET[grp],
			"integrated_lufs": m["integrated_lufs"],
			"momentary_max_lufs": m["momentary_max_lufs"],
			"true_peak_dbtp": m["true_peak_dbtp"],
			"bytes": os.path.getsize(out),
			"recorded": True,
			"licence": " and ".join(lic_set),
			"sources": srcs,
		}
		e.update(extra)
		if loop:
			e["seam_ratio"], e["frames"] = E.seam(out)
			e["seam_ratio_raw"], _ = E.seam(raw)
		new.append(e)
		print("%-20s %6.2fs ch%d I=%s M=%s TP=%s %s %dkB" % (name, e["seconds"], e["channels"], e["integrated_lufs"],
				e["momentary_max_lufs"], e["true_peak_dbtp"], ("seam %.2f" % e["seam_ratio"]) if loop else "", e["bytes"] // 1024), flush=True)
	with open(MANIFEST) as f:
		doc = json.load(f)
	names = {e["name"] for e in new}
	kept = [e for e in doc["files"] if e["name"] not in names]
	files = kept + new
	total = 0
	for e in files:
		p = os.path.join(U, e["file"][len("res://"):])
		e["bytes"] = os.path.getsize(p)
		total += e["bytes"]
	doc["files"] = files
	doc["total_bytes"] = total
	doc["about"] = ("Every sound file of Unleashed. First pass: made from code in art_src/audio (make_sounds.py, make_music.py). "
			"Second pass (\"recorded\": true): cut from real recordings downloaded from Freesound under CC0 or CC BY, each with its "
			"licence file under art_src/audio/recorded and its source, author, licence and credit line in \"sources\"; built by "
			"art_src/audio/pass2. Loudness by ffmpeg ebur128: integrated LUFS (needs 0.4 s or more), momentary maximum LUFS "
			"(400 ms window), true peak dBTP; short sounds measured with 0.5 s of silence after them. seam_ratio: jump across the "
			"loop seam over the 99th percentile of ordinary sample steps (1 or less: the seam is no bigger than a normal step).")
	with open(MANIFEST, "w") as f:
		json.dump(doc, f, indent=1)
	print("TOTAL %.2f MB in %d files (%d from the second pass)" % (total / 1048576.0, len(files), len(new)))




def record_earshot():
	"""Copies the earshot results (earshot_results.json) into the manifest entries."""
	with open(os.path.join(HERE, "earshot_results.json")) as f:
		res = json.load(f)["results"]
	with open(MANIFEST) as f:
		doc = json.load(f)
	for e in doc["files"]:
		if e["name"] in res and e.get("recorded"):
			e["earshot"] = res[e["name"]]
	with open(MANIFEST, "w") as f:
		json.dump(doc, f, indent=1)


if __name__ == "__main__":
	if "--earshot-only" not in sys.argv:
		main()
	record_earshot()
