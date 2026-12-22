"""Side by side sheets of two cars' showroom captures (Blender's Python, no window).
blender -b --factory-startup -P pair_sheets.py -- <out dir> <car> <ref> <shots comma list>
"""
import os
import sys
import numpy as np
import bpy

a = sys.argv[sys.argv.index("--") + 1:]
out, car, ref, shots = a[0], a[1], a[2], a[3].split(",")


def load(p):
    im = bpy.data.images.load(p)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    bpy.data.images.remove(im)
    return px.reshape(h, w, 4)


for r in ("forward_plus", "gl_compatibility"):
    for s in shots:
        pa = os.path.join(out, r, "%s_cmp_%s.png" % (car, s))
        pb = os.path.join(out, r, "%s_cmp_%s.png" % (ref, s))
        if not (os.path.exists(pa) and os.path.exists(pb)):
            continue
        A, B = load(pa), load(pb)
        h = min(A.shape[0], B.shape[0])
        sheet = np.concatenate([A[:h], np.ones((h, 8, 4), np.float32), B[:h]], 1)
        img = bpy.data.images.new("sheet", sheet.shape[1], h, alpha=False)
        img.pixels.foreach_set(sheet.ravel())
        img.filepath_raw = os.path.join(out, "pair_%s_%s.png" % (r, s))
        img.file_format = "PNG"
        img.save()
        bpy.data.images.remove(img)
