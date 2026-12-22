"""Builds the launcher card's sky, card/sky.hdr, from Saltline's own sky.

Run with Blender's bundled Python (it has numpy):
  .../python/bin/python3.13 make_card_sky.py [--width=2048] [--out=<path>] [--ground=keep|smooth]

The game draws Saltline's sky with tracks/saltline/shaders/sky.gdshader over the panorama
tracks/saltline/textures/sky.hdr (Poly Haven "Industrial Sunset 02 (Pure Sky)", CC0, see
CREDITS.md) with the values in tracks/saltline/lighting/light.json. This script does the
shader's own sum for every pixel of the panorama (no camera, so no turn and no dither):
  colour = panorama x energy x tint
  below haze_height above the horizon, mixed towards the haze colour (h squared, as the shader)
  the soft shoulder that keeps the bright sky round the sun from flattening to white
and writes the result as a run length coded Radiance .hdr (the only sky file the launcher's
catalog accepts). The launcher turns the sky itself so its brightest point (the sun) sits
behind the car, so the shader's u offset is not needed.

--ground=smooth replaces the panorama below GROUND_FROM degrees under the horizon with each
row's average colour: the launcher's road covers it (it fades out only from 16 to 46 metres
away, about 2 to 5 degrees down), it only reaches the car as blurred reflection and ambient
light, and rows of one colour cost almost nothing run length coded.
"""
import json
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
U = os.path.normpath(os.path.join(HERE, "..", ".."))
PLACE = os.path.join(U, "games", "unleashed", "tracks", "saltline")
ARGS = dict(a.lstrip("-").split("=", 1) if "=" in a else (a.lstrip("-"), "1") for a in sys.argv[1:])
WIDTH = int(ARGS.get("width", "2048"))
OUT = ARGS.get("out", os.path.join(U, "card", "sky.hdr"))
GROUND = ARGS.get("ground", "smooth")
GROUND_FROM = float(ARGS.get("ground_from", "8"))  # degrees below the horizon
SCALE = float(ARGS.get("scale", "1.0"))  # extra exposure for the launcher's own tone map (1 = the game's)
SUN_GLOW = float(ARGS.get("sun_glow", "14"))  # peak of the glow added round the sun (linear)
SUN_SIGMA = float(ARGS.get("sun_sigma", "2.5"))  # its width in degrees


def read_hdr(path):
    data = open(path, "rb").read()
    end = data.index(b"\n\n") + 2
    line_end = data.index(b"\n", end)
    dims = data[end:line_end].split()
    assert dims[0] == b"-Y" and dims[2] == b"+X", dims
    h, w = int(dims[1]), int(dims[3])
    at = line_end + 1
    out = np.zeros((h, w, 4), np.uint8)
    buf = memoryview(data)
    for y in range(h):
        assert data[at] == 2 and data[at + 1] == 2, "only new style run length coding"
        assert (data[at + 2] << 8 | data[at + 3]) == w
        at += 4
        for c in range(4):
            x = 0
            row = out[y, :, c]
            while x < w:
                n = data[at]
                if n > 128:
                    n -= 128
                    row[x:x + n] = data[at + 1]
                    at += 2
                else:
                    row[x:x + n] = np.frombuffer(buf[at + 1:at + 1 + n], np.uint8)
                    at += 1 + n
                x += n
    rgbe = out.astype(np.float64)
    scale = np.where(out[..., 3:4] > 0, np.ldexp(1.0, out[..., 3:4].astype(np.int32) - 136), 0.0)
    return rgbe[..., :3] * scale


def to_rgbe(img):
    m = img.max(axis=2)
    mant, exp = np.frexp(m)
    ok = m > 1e-32
    f = np.where(ok, mant * 256.0 / np.where(ok, m, 1.0), 0.0)
    rgb = np.clip(np.floor(img * f[..., None]), 0, 255).astype(np.uint8)
    e = np.where(ok, exp + 128, 0).astype(np.uint8)
    return np.concatenate([rgb, e[..., None]], axis=2)


def encode_row(row):
    """Run length codes one channel of one scanline (Radiance new style)."""
    out = bytearray()
    w = len(row)
    x = 0
    # runs of equal bytes, found with numpy
    change = np.flatnonzero(np.diff(row)) + 1
    starts = np.concatenate([[0], change])
    lengths = np.diff(np.concatenate([starts, [w]]))
    literal = bytearray()

    def flush():
        i = 0
        while i < len(literal):
            n = min(128, len(literal) - i)
            out.append(n)
            out.extend(literal[i:i + n])
            i += n
        literal.clear()

    for s, n in zip(starts.tolist(), lengths.tolist()):
        if n >= 4:
            flush()
            v = int(row[s])
            while n >= 4:
                k = min(127, n)
                out.append(128 + k)
                out.append(v)
                n -= k
            if n:
                literal.extend(bytes([v]) * n)
        else:
            literal.extend(row[s:s + n].tobytes())
        x += n
    flush()
    return bytes(out)


def write_hdr(path, img):
    h, w, _ = img.shape
    rgbe = to_rgbe(img)
    parts = [b"#?RADIANCE\n# Saltline sky for the anyplay card (art_src/card/make_card_sky.py)\n"
             b"FORMAT=32-bit_rle_rgbe\n\n", ("-Y %d +X %d\n" % (h, w)).encode()]
    for y in range(h):
        parts.append(bytes([2, 2, w >> 8, w & 255]))
        for c in range(4):
            parts.append(encode_row(rgbe[y, :, c]))
    data = b"".join(parts)
    open(path, "wb").write(data)
    return len(data)


def resample_width(img, width):
    h, w, _ = img.shape
    if w == width:
        return img
    height = width // 2
    # separable linear resampling (box filter when shrinking), the panorama wraps in x
    def axis(a, n, wrap):
        old = a.shape[0]
        if n < old:
            f = old // n
            return a.reshape(n, f, *a.shape[1:]).mean(axis=1)
        pos = (np.arange(n) + 0.5) * old / n - 0.5
        i0 = np.floor(pos).astype(int)
        t = (pos - i0)[(slice(None),) + (None,) * (a.ndim - 1)]
        i1 = i0 + 1
        if wrap:
            i0, i1 = i0 % old, i1 % old
        else:
            i0, i1 = np.clip(i0, 0, old - 1), np.clip(i1, 0, old - 1)
        return a[i0] * (1 - t) + a[i1] * t
    img = axis(img, height, False)
    img = np.swapaxes(axis(np.swapaxes(img, 0, 1), width, True), 0, 1)
    return img


def main():
    light = json.load(open(os.path.join(PLACE, "lighting", "light.json")))["sky"]
    energy = float(light.get("energy", 0.6))
    tint = np.array(light.get("tint", [1, 1, 1]), np.float64)
    haze_colour = np.array(light.get("horizon_haze", [0.93, 0.8, 0.7]), np.float64)
    haze_strength = float(light.get("haze_strength", 0.35))
    haze_height = float(light.get("haze_height", 0.12))
    shoulder = float(light.get("shoulder", 1.6))
    shoulder_max = float(light.get("shoulder_max", 4.0))

    src = read_hdr(os.path.join(PLACE, "textures", "sky.hdr"))
    img = resample_width(src, WIDTH)
    h, w, _ = img.shape
    v = (np.arange(h) + 0.5) / h
    dy = np.cos(v * np.pi)  # the shader: v = acos(d.y) / PI
    c = img * energy * tint
    t = np.clip(dy / haze_height, 0, 1)
    hz = 1 - t * t * (3 - 2 * t)
    mix = (haze_strength * hz * hz)[:, None, None]
    c = c * (1 - mix) + (haze_colour * energy * 1.6)[None, None, :] * mix
    m = c.max(axis=2, keepdims=True)
    room = shoulder_max - shoulder
    x = np.maximum(m - shoulder, 0)
    squeezed = shoulder + room * x / (x + room)
    c = np.where(m > shoulder, c * squeezed / np.maximum(m, 1e-9), c)
    # The launcher finds the sun as the brightest cell of the panorama shrunk to 96 x 48
    # (hero_view.gd _brightest_direction, a bilinear shrink that samples sparsely). After the
    # shoulder the white cloud above the sun is brighter than the small orange disc, and a
    # disc of a few pixels can fall between the samples, so the light would come from the
    # cloud. A soft warm glow round the sun (as the game's glow and haze draw it there)
    # makes the sun the brightest place at any sampling.
    src_l = img @ np.array([0.2126, 0.7152, 0.0722])
    sy, sx = np.unravel_index(src_l.argmax(), src_l.shape)
    su, sv = (sx + 0.5) / w, (sy + 0.5) / h

    def direction(u, v):
        a, e = (u - 0.5) * 2 * np.pi, (0.5 - v) * np.pi
        return np.stack(np.broadcast_arrays(np.sin(a) * np.cos(e), np.sin(e), -np.cos(a) * np.cos(e)), axis=-1)

    uu, vv = np.meshgrid((np.arange(w) + 0.5) / w, v)
    cosang = np.clip(direction(uu, vv) @ direction(su, sv), -1, 1)
    ang = np.degrees(np.arccos(cosang))
    sun_colour = np.array(json.load(open(os.path.join(PLACE, "lighting", "light.json")))["sun"]["color"], np.float64)
    c += (SUN_GLOW * np.exp(-(ang / SUN_SIGMA) ** 2))[..., None] * sun_colour[None, None, :]
    if GROUND == "smooth":
        below = np.degrees(np.arcsin(np.clip(dy, -1, 1))) < -GROUND_FROM
        rows = np.flatnonzero(below)
        mean = c[rows].mean(axis=1, keepdims=True)
        # a soft hand over of a few rows so no seam shows in reflections
        first = rows.min()
        blend = np.clip((rows - first) / 12.0, 0, 1)[:, None, None]
        c[rows] = c[rows] * (1 - blend) + mean * blend
    c *= SCALE
    size = write_hdr(OUT, c)
    print("SKY %s: %dx%d, %d bytes (%.1f%% of raw RGBE), ground %s, scale %.2f, max %.2f"
          % (OUT, w, h, size, 100.0 * size / (w * h * 4), GROUND, SCALE, float(c.max())))


main()
