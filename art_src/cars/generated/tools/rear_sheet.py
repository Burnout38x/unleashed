"""Before and after sheet of the five generated cars (Blender's Python, no window).
blender -b --factory-startup -P rear_sheet.py -- <before dir> <after dir> <out png> <car,car,...> <shot,shot,...>
Rows: cars. Columns: for each shot, before then after (half size tiles).
"""
import os
import sys
import numpy as np
import bpy

a = sys.argv[sys.argv.index("--") + 1:]
before, after, out, cars, shots = a[0], a[1], a[2], a[3].split(","), a[4].split(",")


def load(p, w=480, h=270):
    if not os.path.exists(p):
        return np.full((h, w, 4), 0.15, np.float32)
    im = bpy.data.images.load(p)
    im.scale(w, h)
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    bpy.data.images.remove(im)
    return px.reshape(h, w, 4)


rows = []
for car in cars:
    tiles = []
    for s in shots:
        for d in (before, after):
            tiles.append(load(os.path.join(d, "%s_%s.png" % (car, s))))
            tiles.append(np.ones((270, 4, 4), np.float32))
    rows.append(np.concatenate(tiles, 1))
    rows.append(np.ones((4, rows[-1].shape[1], 4), np.float32))
sheet = np.concatenate(rows[::-1], 0)   # Blender's rows run bottom to top: first car on top
img = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0], alpha=False)
img.pixels.foreach_set(sheet.ravel())
img.filepath_raw = out
img.file_format = "PNG"
img.save()
