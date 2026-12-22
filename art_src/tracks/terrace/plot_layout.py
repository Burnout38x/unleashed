"""Draws Terrace Pass's plan and height profile to a PNG (Blender's Python, for
numpy and image saving).
blender -b --factory-startup --python plot_layout.py -- <out.png>

Plan (top, north up): the road coloured by height (blue low, yellow high),
barriers light blue, the gallery white, the rough terrace strip (hover lane)
green, the Updraft gap cyan, the switchbacks (wheeled sector) magenta edges,
Supply Gates white squares, the start line red, a dot every 100 m.
Profile (bottom): height against distance from the start line, 0 to the lap
length, with the same colours for the spans; grid every 20 m and 500 m."""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layout
import numpy as np
import bpy

out = sys.argv[sys.argv.index("--") + 1]
lap = layout.Lap()
W, H, PH = 1600, 1400, 330
xs = [p[0] for p in lap.xy]; ys = [p[1] for p in lap.xy]
x0, x1, y0, y1 = min(xs) - 60, max(xs) + 60, min(ys) - 60, max(ys) + 60
sc = min(W / (x1 - x0), (H - PH - 20) / (y1 - y0))
img = np.ones((H, W, 4), dtype=np.float32) * 0.10
img[..., 3] = 1


def px(x, y, c, r=1):
    """plan: Blender images start at the bottom row; the plan sits above the profile"""
    u = int((x - x0) * sc); v = int((y - y0) * sc) + PH + 20
    if 0 <= u < W and 0 <= v < H:
        img[max(0, v - r):v + r + 1, max(0, u - r):u + r + 1, :3] = c


def pp(u, v, c, r=1):
    if 0 <= u < W and 0 <= v < PH:
        img[max(0, v - r):v + r + 1, max(0, u - r):u + r + 1, :3] = c


hmin, hmax = min(lap.h), max(lap.h)


def hcol(h):
    t = (h - hmin) / (hmax - hmin)
    return (0.2 + 0.8 * t, 0.35 + 0.55 * t, 1.0 - 0.85 * t)


for i in range(lap.n):
    x, y = lap.xy[i]; lx, ly = lap.left[i]
    s = lap.s[i]
    col = hcol(lap.h[i])
    if lap.in_span(s, lap.updraft_gap):
        col = (0.2, 1.0, 1.0)
    if any(lap.in_span(s, r) for r in lap.low_roofs):
        col = (1.0, 1.0, 1.0)
    w = lap.width[i] / 2
    for f in np.linspace(-w, w, 7):
        px(x + lx * f, y + ly * f, col, 1)
    for side in (1, -1):
        o = lap.wall_offset(i, side) * side
        edge = (1.0, 0.25, 1.0) if lap.in_span(s, lap.wheeled) else (0.45, 0.7, 1.0)
        px(x + lx * o, y + ly * o, edge, 0)
    if lap.tram[i] > 0.5 and lap.in_span(s, lap.hover_span):
        for f in np.linspace(w + 1.5, w + 1.3 + lap.tram[i], 4):
            px(x - lx * f, y - ly * f, (0.2, 0.9, 0.3), 1)
    if i % 50 == 0:
        px(x, y, (0.9, 0.1, 0.1), 3)
for g in lap.gates:
    px(*lap.xy[lap.index(g)], (1, 1, 1), 5)
x, y = lap.xy[0]
for f in np.linspace(-9, 9, 40):
    px(x + lap.left[0][0] * f, y + lap.left[0][1] * f, (1, 0, 0), 2)
# profile
img[:PH, :, :3] = 0.14
for hh in range(-20, int(hmax) + 21, 20):
    v = int(20 + (hh - (hmin - 10)) / (hmax - hmin + 20) * (PH - 40))
    for u in range(0, W, 3):
        pp(u, v, (0.25, 0.25, 0.25), 0)
for sm in range(0, int(lap.length), 500):
    u = int(sm / lap.length * (W - 1))
    for v in range(0, PH, 3):
        pp(u, v, (0.25, 0.25, 0.25), 0)
for i in range(lap.n):
    s = lap.s[i]
    u = int(s / lap.length * (W - 1))
    v = int(20 + (lap.h[i] - (hmin - 10)) / (hmax - hmin + 20) * (PH - 40))
    col = hcol(lap.h[i])
    if lap.in_span(s, lap.wheeled):
        col = (1.0, 0.25, 1.0)
    if any(lap.in_span(s, r) for r in lap.low_roofs):
        col = (1.0, 1.0, 1.0)
    if lap.in_span(s, lap.hover_span):
        col = (0.2, 0.9, 0.3)
    if lap.in_span(s, lap.updraft_gap):
        col = (0.2, 1.0, 1.0)
    pp(u, v, col, 2)
im = bpy.data.images.new("plot", W, H)
im.pixels = img.ravel()
im.filepath_raw = out
im.file_format = "PNG"
im.save()
print("wrote", out, "height %.1f to %.1f" % (hmin, hmax))
