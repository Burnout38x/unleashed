"""Bakes Lowtide Quarter's street light into lightmap.png: every lamp in the
scene (place_data.json "lamps": x, y, z, r, g, b, foot light, reach, height
above the ground) lights the ground below it as a point source:
E = foot * h^3 / (d^2 + h^2)^1.5, faded to nothing at its reach. Stored as
sqrt(E / LM_SCALE) so the dim edges of each pool keep their precision.
blender -b --factory-startup --python make_lightmap.py
"""
import bpy, os, sys, json, math
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import palette

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "games", "unleashed", "tracks", "lowtide", "textures", "lightmap.png")
data = json.load(open(os.path.join(HERE, "place_data.json")))
W, H = palette.LM_PX
px_x = palette.LM_W / W
px_y = palette.LM_H / H
E = np.zeros((H, W, 3), np.float32)
for l in data["lamps"]:
    x, y, z, r, g, b, foot, reach, h = l[:9]
    reach = max(reach, h * 2.0)
    cx = (x - palette.LM_X0) / px_x
    cy = (palette.LM_Y1 - y) / px_y
    rx, ry = reach / px_x, reach / px_y
    x0, x1 = int(max(0, cx - rx)), int(min(W, cx + rx + 1))
    y0, y1 = int(max(0, cy - ry)), int(min(H, cy + ry + 1))
    if x0 >= x1 or y0 >= y1:
        continue
    xs = (np.arange(x0, x1) + 0.5 - cx) * px_x
    ys = (np.arange(y0, y1) + 0.5 - cy) * px_y
    d2 = xs[None, :] ** 2 + ys[:, None] ** 2
    e = foot * h ** 3 / (d2 + h * h) ** 1.5
    fade = np.clip(1.0 - np.sqrt(d2) / reach, 0.0, 1.0) ** 0.5
    e *= fade
    E[y0:y1, x0:x1, 0] += e * r
    E[y0:y1, x0:x1, 1] += e * g
    E[y0:y1, x0:x1, 2] += e * b
v = np.sqrt(np.clip(E / palette.LM_SCALE, 0.0, 1.0))
img = bpy.data.images.new("lm", W, H, alpha=True)
img.colorspace_settings.name = "Non-Color"
rgba = np.concatenate([v, np.ones((H, W, 1), np.float32)], 2)
img.pixels.foreach_set(np.flipud(rgba).ravel())
sc = bpy.context.scene
s = sc.render.image_settings
s.file_format = "PNG"; s.color_mode = "RGB"; s.color_depth = "8"
img.save_render(OUT, scene=sc)
print("wrote", OUT, "from", len(data["lamps"]), "lamps; mean E %.3f, max %.2f" % (float(E.mean()), float(E.max())))
