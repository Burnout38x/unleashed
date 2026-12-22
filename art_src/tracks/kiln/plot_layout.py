"""Draws the Kiln District plan to a PNG (Blender's Python, for numpy and image saving).
blender -b --factory-startup --python plot_layout.py -- <out.png>

Colours: the road (yellow to red with height), barriers (light blue), the
covered stretches (white), the gravel yard hover lane (green), the Updraft
gap over the loading pit (cyan), the Crane Chicane wheeled sector (magenta),
the Kiln Hall shortcut (orange), Supply Gates (white squares), the start line
(a red bar), every 100 m a red dot; grid lines every 100 m."""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layout, shortcuts
import numpy as np
import bpy

out = sys.argv[sys.argv.index("--") + 1]
lap = layout.Lap()
cut = shortcuts.make(lap)[0]
W, H = 1600, 1300
xs = [p[0] for p in lap.xy]; ys = [p[1] for p in lap.xy]
x0, x1, y0, y1 = min(xs) - 80, max(xs) + 80, min(ys) - 80, max(ys) + 80
sc = min(W / (x1 - x0), H / (y1 - y0))
img = np.ones((H, W, 4), dtype=np.float32) * 0.10
img[..., 3] = 1


def dot(x, y, c, r=1):
    px = int((x - x0) * sc); py = int((y - y0) * sc)
    if 0 <= px < W and 0 <= py < H:
        img[max(0, py - r):py + r + 1, max(0, px - r):px + r + 1, :3] = c


for gx in range(int(x0 // 100) * 100, int(x1), 100):
    for gy in np.arange(y0, y1, 2):
        dot(gx, gy, (0.2, 0.2, 0.2), 0)
for gy in range(int(y0 // 100) * 100, int(y1), 100):
    for gx in np.arange(x0, x1, 2):
        dot(gx, gy, (0.2, 0.2, 0.2), 0)
for i in range(lap.n):
    x, y = lap.xy[i]; lx, ly = lap.left[i]
    s = lap.s[i]
    hcol = (lap.h[i] - 2.0) / 6.0
    col = (1, 1 - 0.8 * hcol, 0.15)
    if lap.in_span(s, lap.wheeled):
        col = (1.0, 0.2, 1.0)
    if lap.in_span(s, lap.updraft_gap):
        col = (0.2, 1.0, 1.0)
    if any(lap.in_span(s, r) for r in lap.low_roofs):
        col = (1.0, 1.0, 1.0)
    w = lap.width[i] / 2
    for f in np.linspace(-w, w, 7):
        dot(x + lx * f, y + ly * f, col, 1)
    for side in (1, -1):
        o = lap.wall_offset(i, side) * side
        dot(x + lx * o, y + ly * o, (0.45, 0.7, 1.0), 0)
    if lap.tram[i] > 0.5 and lap.in_span(s, lap.hover_span):
        for f in np.linspace(w + 1.5, w + 1.3 + lap.tram[i], 4):
            dot(x - lx * f, y - ly * f, (0.2, 0.9, 0.3), 1)
    if i % 50 == 0:
        dot(x, y, (0.9, 0.1, 0.1), 3)
for k in range(cut.n):
    x, y = cut.xy[k]; lx, ly = cut.left[k]
    for f in np.linspace(-cut.hw, cut.hw, 5):
        dot(x + lx * f, y + ly * f, (1.0, 0.55, 0.1), 1)
for g in lap.gates:
    i = lap.index(g)
    dot(*lap.xy[i], (1, 1, 1), 5)
x, y = lap.xy[0]
for f in np.linspace(-9, 9, 40):
    dot(x + lap.left[0][0] * f, y + lap.left[0][1] * f, (1, 0, 0), 2)
im = bpy.data.images.new("plot", W, H)
im.pixels = img.ravel()
im.filepath_raw = out
im.file_format = "PNG"
im.save()
print("wrote", out)
