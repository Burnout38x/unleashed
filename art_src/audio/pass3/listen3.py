"""Listens to the third pass loops with earshot (describe and match), in one process so
the models load once. A loop shorter than 3 s is heard as the game plays it: repeated
to at least 3 s (a temporary file, removed after). Writes pass3/earshot3.json: per file the open description's top
guesses (z), the AudioSet tags and the match z of the words the manifest records.

Run: EARSHOT_HOME=~/.creator-tools/earshot/models ~/.creator-tools/earshot/venv/bin/python -I art_src/audio/pass3/listen3.py [names | --ui]
"""
import json
import os
import sys

import numpy as np
import soundfile as sf

from earshot.describe import describe
from earshot.match import match

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw")


def words_for(name):
	if name.startswith("eng_"):
		return "a car engine running"
	if name.startswith("hover_hum"):
		return "an electric motor humming"
	return "an electric motor whine"


def main():
	out_p = os.path.join(HERE, "earshot3.json")
	out = json.load(open(out_p)) if os.path.exists(out_p) else {}
	names = sys.argv[1:] or sorted(f[:-4] for f in os.listdir(RAW) if f.endswith(".wav") and not f.startswith("_"))
	for n in names:
		p = os.path.join(RAW, n + ".wav")
		x, sr = sf.read(p)
		tmp = None
		if len(x) < 3 * sr:
			tmp = os.path.join(HERE, "_listen_%s.wav" % n)
			sf.write(tmp, np.tile(x, int(np.ceil(3 * sr / len(x)))), sr, subtype="FLOAT")
			p = tmp
		d = describe(p)
		w = words_for(n)
		m = match(p, w)
		rec = {"words": w, "z": round(float(m["z"]), 2), "verdict": m["verdict"], "summary": d.get("summary", "")[:400], "top_tags": d.get("top_tags", [])[:3], "audioset": d.get("audioset"),
			"closest": [(c["term"], round(float(c["z"]), 2)) for c in m["closest_vocab"]]}
		rec["heard_as"] = "repeated to 3 s" if tmp else "as is"
		if tmp:
			os.remove(tmp)
		out[n] = rec
		print("%-24s %s z %.2f | %s" % (n, w, rec["z"], rec["summary"][:300]), flush=True)
	with open(out_p, "w") as f:
		json.dump(out, f, indent=1)




UI_WORDS = {"ui_move": "a soft interface click", "ui_select": "a soft interface click", "ui_back": "a wooden knock",
	"ui_error": "a wooden knock", "ui_purchase": "a soft interface click", "ui_reward": "a soft air whoosh"}


def listen_ui():
	"""The game's interface sounds (made by the launcher's make_sounds.py --game): earshot_ui.json."""
	snd = os.path.normpath(os.path.join(HERE, "..", "..", "..", "games", "unleashed", "audio", "sounds"))
	out = {}
	for n, w in UI_WORDS.items():
		p = os.path.join(snd, n + ".wav")
		d = describe(p)
		m = match(p, w)
		out[n] = {"words": w, "z": round(float(m["z"]), 2),
			"top_guesses": [[t["term"], round(float(t["z"]), 2)] for t in d.get("top_tags", [])[:3]]}
		print(n, out[n], flush=True)
	with open(os.path.join(HERE, "earshot_ui.json"), "w") as f:
		json.dump(out, f, indent=1)


if __name__ == "__main__":
	if sys.argv[1:] == ["--ui"]:
		listen_ui()
	else:
		main()
