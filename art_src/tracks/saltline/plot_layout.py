"""Draws the lap plan to a PNG (Blender's Python, for numpy and image saving).
blender -b --python plot_layout.py -- <out.png>"""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib, layout
importlib.reload(layout)
import numpy as np
import bpy

out = sys.argv[sys.argv.index("--") + 1]
lap = layout.Lap()
print("length %.1f closure %.3f free %.1f %.1f" % (lap.length, lap.closure_error, *lap.free))
for nm, a, b in lap.sections:
    print("  %-16s %7.1f %7.1f (%5.1f)" % (nm, a, b, b - a))
W, H = 1400, 1000
xs = [p[0] for p in lap.xy]; ys = [p[1] for p in lap.xy]
x0, x1, y0, y1 = min(xs) - 150, max(xs) + 150, min(ys) - 150, max(ys) + 150
sc = min(W / (x1 - x0), H / (y1 - y0))
img = np.ones((H, W, 4), dtype=np.float32) * 0.12
img[..., 3] = 1


def dot(x, y, c, r=1):
    px = int((x - x0) * sc); py = int((y - y0) * sc)
    if 0 <= px < W and 0 <= py < H:
        img[max(0, py - r):py + r + 1, max(0, px - r):px + r + 1, :3] = c


for i in range(lap.n):
    x, y = lap.xy[i]; lx, ly = lap.left[i]
    hcol = lap.h[i] / 11.0
    dot(x, y, (1, 1 - hcol, 0.2), 1)
    for side in (1, -1):
        o = lap.wall_offset(i, side) * side
        dot(x + lx * o, y + ly * o, (0.4, 0.7, 1.0), 0)
        o = (lap.width[i] / 2) * side
        dot(x + lx * o, y + ly * o, (0.8, 0.8, 0.8), 0)
    if i % 50 == 0:
        dot(x, y, (1, 0, 0), 3)
# grid every 100 m
for gx in range(int(x0 // 100) * 100, int(x1), 100):
    for gy in np.arange(y0, y1, 4):
        dot(gx, gy, (0.25, 0.25, 0.25), 0)
im = bpy.data.images.new("plot", W, H)
im.pixels = img.ravel()
im.filepath_raw = out
im.file_format = "PNG"
im.save()
# clearance check: samples far apart along the lap but close in plan
n = lap.n
worst = 1e9
for i in range(0, n, 3):
    for j in range(0, n, 3):
        ds = abs(i - j) * lap.step
        ds = min(ds, lap.length - ds)
        if ds < 150:
            continue
        d = math.dist(lap.xy[i], lap.xy[j])
        need = lap.wall_offset(i, 1) + 2
        if d < worst:
            worst = d; wi = (i, j)
print("closest non-adjacent centre points %.1f m at s %.0f / %.0f" % (worst, wi[0] * lap.step, wi[1] * lap.step))
