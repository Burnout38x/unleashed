"""Masters the four YuE songs (art_src/audio/music_yue) into the game's music and lists
them in games/unleashed/audio/manifest.json ("songs" and "files"), so a song is added
or removed by data alone (audio.gd reads the list).

Per song: silence trimmed from both ends (below -50 dBFS), a 40 ms fade in, a fade out
at the end (the YuE runs stop at the requested length, often mid phrase, so there is no
clean loop point; the menu song loops through its fade, silence to silence), folded to
mono (the songs are close to mono already: side under mid by 10 to 16 dB), levelled by
a plain gain (no limiter) to the game's music level, and encoded as mono OGG Vorbis at
44.1 kHz, compression 0.95 (about 55 kbit/s), which keeps the 12 MB sound budget.

Loudness: a mono file plays on both channels, so it sounds 3 LU louder than its own
ebur128 reading. Targets are set as played: race songs -16 LUFS (the race mix
reference), the menu song -18 LUFS (the music group), so the files read -19 and -21.
True peak at or under -1.5 dBTP; a song over it is turned down, never limited.

Also re-encodes the ambience beds (games/unleashed/audio/ambience) at compression 0.85
to make room (they sit about 26 LU under everything); their entries are re-measured.

Run: ~/.creator-tools/earshot/venv/bin/python -I art_src/audio/pass3/make_music3.py
"""
import json
import os
import sys

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
AUDIO_SRC = os.path.normpath(os.path.join(HERE, ".."))
sys.path.insert(0, AUDIO_SRC)
import encode as E  # noqa: E402

U = E.U
G = E.G
MANIFEST = os.path.join(G, "audio", "manifest.json")
MUSIC_DIR = os.path.join(G, "audio", "music")
AMB_DIR = os.path.join(G, "audio", "ambience")
YUE = os.path.join(AUDIO_SRC, "music_yue")
MONO_LU = 3.01  # a mono file played on both channels
TP_MAX = -1.5
MUSIC_Q = 0.95
AMB_Q = 0.85
LICENCE_LINE = "YuE weights are CC BY NC (non commercial). Personal use needs the creator's permission. Which licence governs is unverified."

SONGS = [
	# id, source, title (from its chorus), genre, where it plays, fade out seconds
	("afrobeats_01", "afrobeats_01", "Unleash am", "Afrobeats", "race", 4.0),
	("hiphop_01", "hiphop_01", "Leaving tracks", "Hip hop", "race", 3.0),
	("dnb_01", "dnb_01", "Light it up", "Drum and bass", "race", 4.0),
	("darkpop_01", "darkpop_01", "Quiet, then I'm gone", "Dark pop", "menu", 4.0),
]
TARGET = {"race": -16.0, "menu": -18.0}  # as played


def write_ogg(path, x, sr, q):
	with sf.SoundFile(path, "w", sr, x.shape[1], format="OGG", subtype="VORBIS", compression_level=q) as f:
		for i in range(0, len(x), 16384):
			f.write(x[i:i + 16384])


def as_played(path):
	"""ebur128 of the file as the game plays it (a mono file on both channels)."""
	x, sr = sf.read(path, always_2d=True)
	if x.shape[1] == 1:
		tmp = os.path.join(HERE, "_dual.wav")
		sf.write(tmp, np.repeat(x, 2, axis=1), sr, subtype="FLOAT")
		m = E.ebur(tmp)
		os.remove(tmp)
		return m
	return E.ebur(path)


def master(sid, src, fade_out):
	x, sr = sf.read(os.path.join(YUE, src + ".wav"), always_2d=True)
	m = x.mean(axis=1)
	thr = 10 ** (-50 / 20.0)
	idx = np.nonzero(np.abs(m) > thr)[0]
	m = m[idx[0]:idx[-1] + 1]
	fi = int(0.04 * sr)
	m[:fi] *= np.linspace(0.0, 1.0, fi)
	fo = int(fade_out * sr)
	m[-fo:] *= np.cos(np.linspace(0.0, np.pi / 2, fo)) ** 2
	if sr != 44100:
		from scipy import signal
		m = signal.resample_poly(m, 441, sr // 100)
		sr = 44100
	return m[:, None], sr


def main():
	with open(MANIFEST) as f:
		doc = json.load(f)
	files = [e for e in doc["files"] if not e["name"].startswith("music_")]
	songs = []
	new = []
	for sid, src, title, genre, plays, fade in SONGS:
		x, sr = master(sid, src, fade)
		name = "music_" + sid
		out = os.path.join(MUSIC_DIR, name + ".ogg")
		target_file = TARGET[plays] - MONO_LU
		g = 10 ** ((target_file - E.loudness_of(x, sr, True)) / 20.0)
		y = x * g
		for _ in range(4):
			write_ogg(out, y, sr, MUSIC_Q)
			mm = E.ebur(out)
			if mm["true_peak_dbtp"] is None or mm["true_peak_dbtp"] <= TP_MAX:
				break
			y = y * 10 ** ((TP_MAX - 0.1 - mm["true_peak_dbtp"]) / 20.0)
		played = as_played(out)
		meta = sf.info(out)
		e = {
			"name": name,
			"file": "res://" + os.path.relpath(out, U).replace(os.sep, "/"),
			"made_by": "art_src/audio/pass3/make_music3.py from art_src/audio/music_yue/%s.wav (lyrics %s.txt)" % (src, src),
			"what": "Song \"%s\" (%s, plays in the %s): made with the local music tool (YuE) from original lyrics; mono master, about -%d LUFS as played" % (title, genre, plays, -TARGET[plays]),
			"seconds": round(meta.frames / meta.samplerate, 3),
			"channels": meta.channels,
			"loop": True,
			"group": "music",
			"target_lufs": round(target_file, 2),
			"integrated_lufs": mm["integrated_lufs"],
			"momentary_max_lufs": mm["momentary_max_lufs"],
			"true_peak_dbtp": mm["true_peak_dbtp"],
			"as_played_lufs": played["integrated_lufs"],
			"bytes": os.path.getsize(out),
			"licence_line": LICENCE_LINE,
		}
		e["seam_ratio"], e["frames"] = E.seam(out)
		new.append(e)
		songs.append({"id": sid, "name": name, "title": title, "genre": genre, "file": e["file"], "seconds": e["seconds"], "plays": plays})
		print("%-20s %6.1fs I=%s (played %s) TP=%s %dkB" % (name, e["seconds"], mm["integrated_lufs"], played["integrated_lufs"], mm["true_peak_dbtp"], e["bytes"] // 1024), flush=True)
	# ambience beds: re-encoded smaller
	for e in files:
		if e.get("group") != "ambience":
			continue
		p = os.path.join(U, e["file"][len("res://"):])
		if e.get("ambience_q") == AMB_Q:
			continue
		x, sr = sf.read(p, always_2d=True)
		write_ogg(p, x, sr, AMB_Q)
		mm = E.ebur(p)
		e.update({"integrated_lufs": mm["integrated_lufs"], "momentary_max_lufs": mm["momentary_max_lufs"],
			"true_peak_dbtp": mm["true_peak_dbtp"], "ambience_q": AMB_Q})
		e["seam_ratio"], e["frames"] = E.seam(p)
		print("%-20s re-encoded %dkB seam %.2f" % (e["name"], os.path.getsize(p) // 1024, e["seam_ratio"]))
	files += new
	total = 0
	for e in files:
		e["bytes"] = os.path.getsize(os.path.join(U, e["file"][len("res://"):]))
		total += e["bytes"]
	race = [e for e, s in zip(new, songs) if s["plays"] == "race"]
	doc["race_music_together"] = {
		"note": "The race playlist as played (one song at a time): the loudest song's as played loudness and the highest true peak.",
		"integrated_lufs": max(e["as_played_lufs"] for e in race),
		"true_peak_dbtp": max(e["true_peak_dbtp"] for e in race),
		"target_lufs": TARGET["race"],
	}
	doc["songs"] = songs
	doc["song_licence_line"] = LICENCE_LINE
	doc["files"] = files
	doc["total_bytes"] = total
	with open(MANIFEST, "w") as f:
		json.dump(doc, f, indent=1)
	print("TOTAL %.3f MB (%d bytes) in %d files" % (total / 1048576.0, total, len(files)))


if __name__ == "__main__":
	main()
