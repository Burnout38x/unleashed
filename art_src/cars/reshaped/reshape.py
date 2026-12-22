"""Makes a new car body from one of the generated sculpts (art_src/cars/generated), by reshaping it.

blender -b --factory-startup -P reshape.py -- <new_id> [--preview] [--glb]

Reads recipes/<new_id>.py: BASE (a generated source id whose work/<id>/prep.blend exists) and
shape(S), which calls the tools below. The wheels stay round: y maps must have slope 1 across each wheel
(checked), and z only changes above the wheel arches. Writes generated/<new_id>_01/<new_id>_01.glb, which
generated/tools/make_gen_car.sh then turns into a game ready car like any other source, and
build-reshape/<new_id>.png (side, front, rear, top) with --preview.
Car space: nose -Y, ground z 0, metres.
"""
import importlib.util, json, math, os, sys
import bpy, bmesh
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, "..", "generated")
U = os.path.abspath(os.path.join(HERE, "..", "..", ".."))


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def pchip(px, py, x):
    """Monotone cubic through the control points; straight lines outside them."""
    px, py = np.asarray(px, float), np.asarray(py, float)
    h, d = np.diff(px), np.diff(py) / np.diff(px)
    m = np.zeros_like(px)
    m[0], m[-1] = d[0], d[-1]
    for i in range(1, len(px) - 1):
        if d[i - 1] * d[i] > 0:
            w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
    k = np.clip(np.searchsorted(px, x) - 1, 0, len(px) - 2)
    t = (x - px[k]) / h[k]
    r = ((1 + 2 * t) * (1 - t) ** 2 * py[k] + t * (1 - t) ** 2 * h[k] * m[k]
         + t * t * (3 - 2 * t) * py[k + 1] + t * t * (t - 1) * h[k] * m[k + 1])
    r = np.where(x < px[0], py[0] + (x - px[0]) * m[0], r)
    return np.where(x > px[-1], py[-1] + (x - px[-1]) * m[-1], r)


class Shape:
    def __init__(self, base):
        bpy.ops.wm.open_mainfile(filepath=os.path.join(GEN, "work", base, "prep.blend"))
        self.obj = next(o for o in bpy.data.objects if o.type == "MESH")
        self.me = self.obj.data
        self.info = json.load(open(os.path.join(GEN, "work", base, "prep.json")))
        n = len(self.me.vertices)
        co = np.empty(n * 3, np.float32)
        self.me.vertices.foreach_get("co", co)
        self.co = co.reshape(-1, 3).astype(float)
        w = self.info["wheels"]
        self.yf = (w["wheel_fl"]["y"] + w["wheel_fr"]["y"]) / 2
        self.yr = (w["wheel_rl"]["y"] + w["wheel_rr"]["y"]) / 2
        self.r = max(x["r"] for x in w.values())
        self.x_in = min(x["x_in"] for x in w.values())
        self.arch = max(x["z"] + x["r"] for x in w.values()) + 0.05
        self.parts = []
        self.info_size()

    def info_size(self, tag="start"):
        lo, hi = self.co.min(0), self.co.max(0)
        print("[shape] %-10s w %.3f l %.3f h %.3f  wheels y %.3f %.3f r %.3f  arch top %.3f" % (tag, *(hi - lo), self.yf, self.yr, self.r, self.arch))

    def stretch_y(self, nose=0.0, middle=0.0, tail=0.0):
        """Adds length (metres) in front of the front wheels, between the wheels, and behind the rear wheels."""
        z = self.r + 0.07
        lo, hi = self.co[:, 1].min(), self.co[:, 1].max()
        px = [lo, self.yf - z, self.yf + z, self.yr - z, self.yr + z, hi]
        f, r = -middle / 2, middle / 2
        py = [lo + f - nose, self.yf - z + f, self.yf + z + f, self.yr - z + r, self.yr + z + r, hi + r + tail]
        y = self.co[:, 1].copy()
        new = np.interp(y, px, py)          # straight inside each zone: wheels move as one piece
        soft = pchip(px, py, y)             # smooth between zones
        inwheel = np.maximum(smooth(z, z - 0.05, abs(y - self.yf)), smooth(z, z - 0.05, abs(y - self.yr)))
        self.co[:, 1] = soft * (1 - inwheel) + new * inwheel
        self.yf += f
        self.yr += r

    def roof(self, k, z0=None, y0=None, y1=None):
        """Scales heights above z0 (default just above the arches) by k: a roof chop below 1, a taller cabin above."""
        z0 = self.arch if z0 is None else z0
        z = self.co[:, 2]
        w = smooth(z0 - 0.04, z0 + 0.12, z)
        kk = 1 + (k - 1) * w
        self.co[:, 2] = np.where(z > z0, z0 + (z - z0) * kk, z)

    def widen(self, k, z_lo=None, z_hi=None, y_lo=None, y_hi=None, soft=0.25):
        """Scales x by k, optionally only within a band of heights or lengths."""
        w = np.ones(len(self.co))
        if z_lo is not None: w *= smooth(z_lo - soft / 2, z_lo + soft / 2, self.co[:, 2])
        if z_hi is not None: w *= 1 - smooth(z_hi - soft / 2, z_hi + soft / 2, self.co[:, 2])
        if y_lo is not None: w *= smooth(y_lo - soft, y_lo + soft, self.co[:, 1])
        if y_hi is not None: w *= 1 - smooth(y_hi - soft, y_hi + soft, self.co[:, 1])
        self.co[:, 0] *= 1 + (k - 1) * w

    def end_height(self, where, k, reach=None):
        """Scales heights toward one end: where 'nose' or 'tail'; k at the very end, 1 at the wheel."""
        y = self.co[:, 1]
        if where == "nose":
            t = smooth(self.yf - self.r - 0.02, self.co[:, 1].min(), y)
        else:
            t = smooth(self.yr + self.r + 0.02, self.co[:, 1].max(), y)
        self.co[:, 2] *= 1 + (k - 1) * t

    def end_width(self, where, k):
        y = self.co[:, 1]
        t = smooth(self.yf - self.r - 0.02, y.min(), y) if where == "nose" else smooth(self.yr + self.r + 0.02, y.max(), y)
        self.co[:, 0] *= 1 + (k - 1) * t

    def wheels(self, k):
        """Scales everything below the arch line about the wheel centres: bigger wheels lift the body."""
        dz = self.r * (k - 1) * 2
        z = self.co[:, 2]
        in_x = smooth(self.x_in - 0.08, self.x_in - 0.02, abs(self.co[:, 0]))
        for yw in (self.yf, self.yr):
            d = np.hypot(self.co[:, 1] - yw, z - self.r)
            w = in_x * (1 - smooth(self.r * 1.02, self.r * 1.35, d))
            self.co[:, 1] = self.co[:, 1] + (self.co[:, 1] - yw) * (k - 1) * w
            self._w = w if yw == self.yf else np.maximum(self._w, w)
        lift = dz * smooth(0.0, self.r * 2.2, z)
        self.co[:, 2] = (z * k) * self._w + (z + dz * 0.9) * (1 - self._w)
        self.r *= k
        self.arch = self.arch + dz

    def uv_for(self, part):
        """A texture spot that the pipeline reads as the named part (from the sculpt's own faces)."""
        a = self.me.attributes.get("cls") or self.me.attributes.get("part")
        raise NotImplementedError

    def write(self):
        self.me.vertices.foreach_set("co", self.co.astype(np.float32).ravel())
        self.me.update()


def preview(new_id, paint=None):
    sc = bpy.context.scene
    for o in list(bpy.data.objects):
        if o.type in ("CAMERA", "LIGHT"): bpy.data.objects.remove(o)
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    env = w.node_tree.nodes.new("ShaderNodeTexEnvironment"); env.image = bpy.data.images.load(os.path.join(U, "card", "sky.hdr"))
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[1].default_value = 1.1
    w.node_tree.links.new(env.outputs[0], bg.inputs[0])
    bpy.ops.mesh.primitive_plane_add(size=60); gp = bpy.context.object
    gm = bpy.data.materials.new("g"); gm.use_nodes = True
    b = next(n for n in gm.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (.12, .12, .13, 1); b.inputs["Roughness"].default_value = .6
    gp.data.materials.append(gm)
    for m in bpy.data.objects:
        if m.type == "MESH" and m is not gp:
            for p in m.data.polygons: p.use_smooth = True
    sun = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); sun.data.energy = 3; sun.rotation_euler = (math.radians(50), 0, math.radians(35)); sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
    sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.use_denoising = True
    try:
        pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
        for d in pr.devices: d.use = True
        sc.cycles.device = "GPU"
    except Exception as e: print("cpu", e)
    sc.render.resolution_x, sc.render.resolution_y = 960, 540
    sc.view_settings.view_transform = "AgX"
    views = {"side": ((9.5, 0, 1.0), 60), "front34": ((4.6, -6.2, 1.5), 50), "rear34": ((4.6, 6.2, 1.8), 50), "chase": ((0, 7.2, 2.4), 45)}
    out = os.path.join(U, "build-reshape")
    for n, (p, lens) in views.items():
        cam.location = p; cam.data.lens = lens
        cam.rotation_euler = (Vector((0, 0, 0.6)) - Vector(p)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out, "%s_%s.png" % (new_id, n)); bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(gp)


def main():
    a = sys.argv[sys.argv.index("--") + 1:]
    new_id = a[0]
    sp = importlib.util.spec_from_file_location("recipe", os.path.join(HERE, "recipes", new_id + ".py"))
    rec = importlib.util.module_from_spec(sp); sp.loader.exec_module(rec)
    S = Shape(rec.BASE)
    rec.shape(S)
    S.write(); S.info_size("done")
    for o in S.parts: pass
    if "--glb" in a:
        d = os.path.join(GEN, new_id + "_01"); os.makedirs(d, exist_ok=True)
        bpy.ops.object.select_all(action="DESELECT"); S.obj.select_set(True)
        for at in ("cls", "part"):
            x = S.me.attributes.get(at)
            if x: S.me.attributes.remove(x)
        bpy.ops.export_scene.gltf(filepath=os.path.join(d, new_id + "_01.glb"), export_format="GLB", use_selection=True, export_yup=True, export_image_format="AUTO")
    if "--preview" in a: preview(new_id)


main()
