"""Builds the launcher card's hero model, card/hero.glb, from the game's own Blade.

Run with Blender's bundled Python (it has numpy), from anywhere:
  /Applications/Blender.app/Contents/Resources/<version>/python/bin/python3.13 make_card_hero.py [--lod=0] [--out=<path>]

Input: the game's shipped Blade (games/unleashed/models/blade/blade_lod<N>.glb, built by
art_src/cars/make_blade.py from blade_source.blend), its body maps (occlusion, normal,
rough_metal at 2048) and the material values of games/unleashed/materials/car/*.tres.

Every value is read from the game's files at run time (blade.json slots and slot files, the
.tres of each slot, the same slot rules as cars/car_look.gd), so one run picks up the newest
Blade that has landed: a slot whose .tres this script cannot read (a new shader) keeps the
source model's own exported glTF material; a StandardMaterial3D slot keeps its own values,
an albedo or emission picture (an emblem, a decal) embedded as PNG.

The launcher cannot run the game's shaders, so every material is rewritten as a standard
glTF metal and roughness material that stands for what the shader computes:
  paint   base colour texture = paint colour, dust mixed in (rough_metal B x dust amount);
          vertex colour = the darker lower body (model height, as the shader does it);
          ORM texture: R occlusion, G roughness (base + rough_metal R, dust), B metal
          (0.45 less rough_metal G); the clear coat folded into a lower roughness
          (see FOLD), or written as KHR_materials_clearcoat with --clearcoat=1
  parts   vertex colour = albedo with dust (vertex colour G) and half the baked
          occlusion (vertex colour R) multiplied in; roughness, metal as the .tres
  glass   alpha blended dark tint, the shader's facing and grazing opacity averaged
  frit    a small alpha mask texture: the solid band the shader draws at a distance
  lights  emissive with KHR_materials_emissive_strength (the .tres energy)
  screen  a dim emissive teal (the shader's drawn interface, averaged)
Wheels stay separate nodes (wheel_fl, wheel_fr, wheel_rl, wheel_rr); a left and a right
wheel share their geometry, each keeps its own baked occlusion.
Godot's glTF importer (this engine build) reads vertex colours as linear and multiplies them
into the base colour, and ignores KHR_materials_clearcoat (checked: clearcoat_enabled stays
false), so the clear coat is folded into roughness by default; --clearcoat=1 writes the
extension instead, for an importer that reads it.
Bytes: texture coordinates only where a texture reads them; vertex colours in 8 bits (a part's
material holds its dustiest colour, the vertex colour the share of it).
Pictures go through ffmpeg (read PNG, write PNG and JPEG); nothing is downloaded.
"""
import json
import os
import struct
import subprocess
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
U = os.path.normpath(os.path.join(HERE, "..", ".."))
G = os.path.join(U, "games", "unleashed")
BLADE = os.path.join(G, "models", "blade")

ARGS = dict(a.lstrip("-").split("=", 1) if "=" in a else (a.lstrip("-"), "1") for a in sys.argv[1:])
LOD = ARGS.get("lod", "0")
OUT = ARGS.get("out", os.path.join(U, "card", "hero.glb"))
TEX = int(ARGS.get("tex", "2048"))
CLEARCOAT = ARGS.get("clearcoat", "0") == "1"
JPEG_Q = int(ARGS.get("jpeg_q", "3"))  # ffmpeg -q:v, 2 best .. 31 worst
# The card folder may hold 8 MiB in all (core/catalog.gd MAX_CARD_BYTES); props, sky and
# cover take about 4.6 MB of it, so the hero gets at most this (2.1 MB in use).
DECALS = ARGS.get("decals", "0") == "1"
MAX_HERO_BYTES = int(ARGS.get("max_bytes", str(3 * 1024 * 1024)))


def srgb_to_linear(c):
    c = np.asarray(c, dtype=np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def hex_linear(h):
    h = h.lstrip("#")
    return srgb_to_linear([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


LOOK = json.load(open(os.path.join(G, "cars", "blade.json")))
PAINT = hex_linear(LOOK["default_paint"])  # the game's default Blade colour

MAT_DIR = os.path.join(G, "materials", "car")
DECALS_NODE = str(LOOK.get("nodes", {}).get("decals", "decals"))
# The game's own slot rules (cars/car_look.gd): a material named for a slot (or "slot.NNN")
# takes that slot's .tres; any other material is drawn as trim.
SLOTS = LOOK.get("slots") or ["paint", "glass", "trim", "blade_light", "tail_light", "wheel_cover", "rim_light"]
MAT_FILES = {"paint": "car_paint.tres", "glass": "glass.tres", "trim": "trim.tres", "blade_light": "blade_light.tres",
             "tail_light": "tail_light.tres", "wheel_cover": "wheel_cover.tres", "rim_light": "rim_light.tres"}
MAT_FILES.update(LOOK.get("slot_files", {}))
# car_part.gdshader's defaults, for parameters a .tres leaves out
PART_DEFAULTS = {"albedo": (0.02, 0.02, 0.022), "roughness": 0.6, "metallic": 0.0, "clearcoat_amount": 0.0,
                 "clearcoat_roughness": 0.1, "dust_amount": 0.0, "dust_colour": (0.40, 0.37, 0.33)}


def slot_of(name):
    n = name.lower()
    for slot in SLOTS:
        if n == slot or n.startswith(slot + "."):
            return slot
    return "trim"


def _value(text):
    text = text.strip()
    if text.startswith("Color("):
        return tuple(float(x) for x in text[6:-1].split(","))
    if text.startswith("ExtResource("):
        return ("ext", text[12:-1].strip().strip('"'))
    if text in ("true", "false"):
        return text == "true"
    try:
        return float(text)
    except ValueError:
        return text.strip('"')


def read_tres(file):
    """A .tres as {"type", "shader" (file name or ""), "ext" {id: path}, the [resource] keys}."""
    path = os.path.join(MAT_DIR, file)
    if not os.path.exists(path):
        return None
    out = {"type": "", "shader": "", "ext": {}}
    section = ""
    for line in open(path):
        line = line.strip()
        if line.startswith("[gd_resource"):
            out["type"] = line.split('type="')[1].split('"')[0]
        elif line.startswith("[ext_resource"):
            rid = line.split(' id="')[1].split('"')[0]
            rpath = line.split('path="')[1].split('"')[0]
            out["ext"][rid] = rpath
            if 'type="Shader"' in line:
                out["shader"] = os.path.basename(rpath)
        elif line.startswith("["):
            section = line
        elif "=" in line and section.startswith("[resource"):
            k, v = line.split("=", 1)
            k = k.strip()
            if k in ("shader", "type", "ext"):
                continue  # the shader's file is already known from its ext_resource
            out[k.replace("shader_parameter/", "")] = _value(v)
    return out


def ext_path(tres, key):
    v = tres.get(key)
    if isinstance(v, tuple) and len(v) == 2 and v[0] == "ext":
        rpath = tres["ext"].get(v[1], "")
        if rpath.startswith("res://games/unleashed/"):
            return os.path.join(G, rpath[len("res://games/unleashed/"):])
    return None


def part_values(t):
    """(albedo sRGB, roughness, metallic, clearcoat, clearcoat roughness, dust amount, dust colour sRGB)."""
    d = dict(PART_DEFAULTS)
    d.update({k: t[k] for k in PART_DEFAULTS if k in t})
    return (tuple(d["albedo"][:3]), float(d["roughness"]), float(d["metallic"]), float(d["clearcoat_amount"]),
            float(d["clearcoat_roughness"]), float(d["dust_amount"]), tuple(d["dust_colour"][:3]))


PARTS = {}  # material name -> part_values, filled in main() from the .tres files


# Without the clear coat extension a clear coated part keeps one specular lobe: the coat's
# sharp one matters most for the look (the sky's reflection), so the roughness moves most
# of the way towards the coat's own roughness.
FOLD = 0.6
OCCLUSION_IN_ALBEDO = 0.5  # the game lets occlusion darken direct light by 25 to 35%; half, baked


def part_top(name):
    """A part's dustiest colour (linear): every vertex colour of it is a share of this."""
    alb, _r, _m, _cc, _ccr, dust_amount, dust_c = PARTS[name]
    alb, dust_c = srgb_to_linear(alb), srgb_to_linear(dust_c)
    return alb * (1 - dust_amount) + dust_c * dust_amount


def read_glb(path):
    data = open(path, "rb").read()
    assert data[:4] == b"glTF"
    jlen = struct.unpack_from("<I", data, 12)[0]
    j = json.loads(data[20:20 + jlen])
    blen = struct.unpack_from("<I", data, 20 + jlen)[0]
    binary = data[28 + jlen:28 + jlen + blen]
    return j, binary


NP = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
COMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def accessor(j, binary, index):
    a = j["accessors"][index]
    view = j["bufferViews"][a["bufferView"]]
    assert "byteStride" not in view or view["byteStride"] == np.dtype(NP[a["componentType"]]).itemsize * COMP[a["type"]]
    off = view.get("byteOffset", 0) + a.get("byteOffset", 0)
    arr = np.frombuffer(binary, NP[a["componentType"]], a["count"] * COMP[a["type"]], off).reshape(a["count"], -1)
    if a.get("normalized"):
        arr = arr.astype(np.float64) / np.iinfo(arr.dtype).max
    return arr


class Writer:
    def __init__(self):
        self.chunks = []
        self.size = 0
        self.views = []
        self.accessors = []
        self.cache = {}

    def view(self, raw, target=None):
        pad = (-self.size) % 4
        if pad:
            self.chunks.append(b"\0" * pad)
            self.size += pad
        v = {"buffer": 0, "byteOffset": self.size, "byteLength": len(raw)}
        if target:
            v["target"] = target
        self.chunks.append(raw)
        self.size += len(raw)
        self.views.append(v)
        return len(self.views) - 1

    def accessor(self, arr, kind, normalized=False, target=34962, minmax=False, key=None):
        if key is not None and key in self.cache:
            return self.cache[key]
        arr = np.ascontiguousarray(arr)
        ctype = {np.dtype(np.float32): 5126, np.dtype(np.uint16): 5123, np.dtype(np.uint32): 5125, np.dtype(np.uint8): 5121}[arr.dtype]
        a = {"bufferView": self.view(arr.tobytes(), target), "componentType": ctype,
             "count": int(arr.shape[0]), "type": kind}
        if normalized:
            a["normalized"] = True
        if minmax:
            a["min"] = [float(x) for x in arr.reshape(arr.shape[0], -1).min(0)]
            a["max"] = [float(x) for x in arr.reshape(arr.shape[0], -1).max(0)]
        self.accessors.append(a)
        index = len(self.accessors) - 1
        if key is not None:
            self.cache[key] = index
        return index


def ffmpeg_read(path):
    """A picture file as a float array (h, w, 3) in 0..1 (the stored values, no colour change)."""
    probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                            "stream=width,height", "-of", "csv=p=0", path], capture_output=True, text=True, check=True)
    w, h = [int(x) for x in probe.stdout.strip().split(",")[:2]]
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(h, w, 3).astype(np.float64) / 255.0


def ffmpeg_write(arr, path, extra=()):
    """Writes (h, w, 3) or (h, w, 4) values in 0..1 to a PNG or JPEG file."""
    h, w, c = arr.shape
    fmt = "rgb24" if c == 3 else "rgba"
    raw = (np.clip(arr, 0, 1) * 255.0 + 0.5).astype(np.uint8).tobytes()
    cmd = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", fmt, "-s", "%dx%d" % (w, h), "-i", "-"]
    if path.endswith(".jpg"):
        cmd += ["-pix_fmt", "yuvj444p", "-q:v", str(JPEG_Q)]
    else:
        cmd += ["-compression_level", "9"]
    cmd += list(extra) + ["-frames:v", "1", path]
    subprocess.run(cmd, input=raw, check=True)
    return open(path, "rb").read()


def resize(arr, size):
    """Box resize by an integer factor (the maps are powers of two)."""
    h = arr.shape[0]
    if h == size:
        return arr
    f = h // size
    return arr.reshape(size, f, size, f, -1).mean(axis=(1, 3))


def linear_to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def main():
    src = os.path.join(BLADE, ("blade_lod%s.glb" if LOD.isdigit() else "blade_%s.glb") % LOD)
    j, binary = read_glb(src)
    w = Writer()
    tmp = tempfile.mkdtemp(prefix="card_hero_")
    images, textures, materials = [], [], []
    mat_index = {}

    def add_image(raw, mime):
        images.append({"bufferView": w.view(raw), "mimeType": mime})
        return len(images) - 1

    def add_texture(image, sampler=0):
        textures.append({"source": image, "sampler": sampler})
        return len(textures) - 1

    samplers = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071},
                {"magFilter": 9729, "minFilter": 9729, "wrapS": 33071, "wrapT": 33071}]
    # the frit picture covers v from 0.92 over 0.08 (the band's UVs are remapped to it)
    FRIT_V = (0.92, 0.08)

    # --- paint maps (body UV layout) ---------------------------------------------
    size = TEX
    pick = {512: "512", 2048: "2048", 4096: "4096", 1024: "2048"}[size]
    ao = ffmpeg_read(os.path.join(BLADE, "blade_ao_%s.png" % pick))[..., 0:1]
    nrm = ffmpeg_read(os.path.join(BLADE, "blade_normal_%s.png" % pick))
    rm = ffmpeg_read(os.path.join(BLADE, "blade_rough_metal_%s.png" % pick))
    ao, nrm, rm = resize(ao, size), resize(nrm, size), resize(rm, size)
    pt = read_tres(MAT_FILES["paint"]) or {}
    p_rough = float(pt.get("roughness", 0.32))
    p_metal = float(pt.get("metallic", 0.35))
    p_ccr = float(pt.get("clearcoat_roughness", 0.06))
    p_cc = float(pt.get("clearcoat_amount", 1.0))
    dust_amount = float(pt.get("dust_amount", 0.12))
    dust_col = srgb_to_linear(pt.get("dust_colour", (0.42, 0.38, 0.33))[:3])
    dust = rm[..., 2:3] * dust_amount
    base = PAINT[None, None, :] * (1 - dust) + dust_col[None, None, :] * dust
    rough = np.clip(p_rough + rm[..., 0:1], 0, 1)
    if not CLEARCOAT:
        rough = rough + (p_ccr - rough) * FOLD * p_cc
    rough = rough * (1 - dust) + 0.8 * dust
    metal = p_metal * (1 - rm[..., 1:2]) * (1 - dust)
    orm = np.concatenate([ao, rough, metal], axis=2)
    base_tex = add_texture(add_image(ffmpeg_write(linear_to_srgb(base), os.path.join(tmp, "base.jpg")), "image/jpeg"))
    orm_tex = add_texture(add_image(ffmpeg_write(orm, os.path.join(tmp, "orm.jpg")), "image/jpeg"))
    nrm_tex = add_texture(add_image(ffmpeg_write(nrm, os.path.join(tmp, "normal.png")), "image/png"))

    def new_material(name, m):
        m["name"] = name
        materials.append(m)
        mat_index[name] = len(materials) - 1
        return mat_index[name]

    paint = {"pbrMetallicRoughness": {"baseColorTexture": {"index": base_tex},
                                      "metallicRoughnessTexture": {"index": orm_tex},
                                      "metallicFactor": 1.0, "roughnessFactor": 1.0},
             "occlusionTexture": {"index": orm_tex, "strength": 1.0},
             "normalTexture": {"index": nrm_tex, "scale": 1.0}}
    if CLEARCOAT:
        paint["extensions"] = {"KHR_materials_clearcoat": {"clearcoatFactor": p_cc, "clearcoatRoughnessFactor": p_ccr}}
    new_material("paint", paint)

    def emissive(name, t):
        """A StandardMaterial3D slot (the lamps, the rim rings): its own values."""
        alb = srgb_to_linear(t.get("albedo_color", (1, 1, 1, 1))[:3])
        mat = {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, alb), float(t.get("albedo_color", (1, 1, 1, 1))[3])],
                                        "metallicFactor": float(t.get("metallic", 0.0)),
                                        "roughnessFactor": float(t.get("roughness", 1.0))}}
        if t.get("emission_enabled"):
            mat["emissiveFactor"] = [*map(float, srgb_to_linear(t.get("emission", (0, 0, 0, 1))[:3]))]
            energy = float(t.get("emission_energy_multiplier", 1.0))
            if energy != 1.0:
                mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": energy}}
        picture = ext_path(t, "albedo_texture")
        if picture:
            mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index": picture_texture(picture)}
        picture = ext_path(t, "emission_texture")
        if picture and "emissiveFactor" in mat:
            mat["emissiveTexture"] = {"index": picture_texture(picture)}
        if t.get("transparency", 0) in (1.0, 4.0):
            mat["alphaMode"] = "BLEND"
        elif t.get("transparency", 0) in (2.0, 3.0):
            mat["alphaMode"] = "MASK"
            mat["alphaCutoff"] = float(t.get("alpha_scissor_threshold", 0.5))
        return mat

    pictures = {}

    def picture_texture(path):
        """A texture of a .tres (an emblem, a decal) embedded as a PNG, at most 1024 a side."""
        if path not in pictures:
            raw = subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-vf",
                                  "scale='min(1024,iw)':-1", "-frames:v", "1", "-f", "image2", "-c:v", "png",
                                  "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
            pictures[path] = add_texture(add_image(raw, "image/png"))
        return pictures[path]

    def from_source(name):
        """A slot this script cannot read: the source model's own glTF material, as exported."""
        src_m = next((m for m in j["materials"] if m.get("name") == name), {})
        mat = {k: v for k, v in src_m.items() if k in ("pbrMetallicRoughness", "emissiveFactor", "alphaMode",
                                                       "alphaCutoff", "extensions")}
        pbr = {k: v for k, v in mat.get("pbrMetallicRoughness", {}).items() if not k.endswith("Texture")}
        mat["pbrMetallicRoughness"] = pbr
        ext = {k: v for k, v in mat.get("extensions", {}).items() if k == "KHR_materials_emissive_strength"}
        if ext:
            mat["extensions"] = ext
        else:
            mat.pop("extensions", None)
        return mat

    frit_names = set()
    lamp_names, badge_names, textured_extra = set(), set(), set()
    atlases = {}

    def atlas_textures(path):
        """The badge atlas (distance fields: R the mark, G its panel) as two pictures whose
        alpha is that field, steepened round 0.5 so a 0.5 alpha cut keeps the exact edge."""
        if path not in atlases:
            probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                                    "stream=width,height", "-of", "csv=p=0", path], capture_output=True, text=True, check=True)
            aw, ah = [int(x) for x in probe.stdout.strip().split(",")[:2]]
            raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
                                 capture_output=True, check=True).stdout
            a = np.frombuffer(raw, np.uint8).reshape(ah, aw, 4).astype(np.float64) / 255.0
            side = min(1024, aw)
            if aw > side:
                f = aw // side
                a = a[:side * f, :side * f].reshape(side, f, side, f, 4).mean(axis=(1, 3))
            out = []
            for ch, tag in ((0, "ink"), (1, "panel")):
                pic = np.ones(a.shape[:2] + (4,))
                pic[..., 3] = np.clip((a[..., ch] - 0.5) * 3.0 + 0.5, 0, 1)
                out.append(add_texture(add_image(ffmpeg_write(pic, os.path.join(tmp, "atlas_%s.png" % tag)), "image/png")))
            atlases[path] = tuple(out)
        return atlases[path]

    plain = []  # material names drawn from the source model's own material
    for src_m in j["materials"]:
        name = src_m.get("name", "")
        if name in mat_index:
            continue
        slot = slot_of(name)
        t = read_tres(MAT_FILES.get(slot, "trim.tres"))
        if slot == "paint":
            mat_index[name] = mat_index["paint"]
            continue
        if t is None:
            plain.append(name)
            new_material(name, from_source(name))
        elif t["type"] == "StandardMaterial3D":
            new_material(name, emissive(name, t))
        elif t["shader"] == "car_part.gdshader":
            PARTS[name] = alb_r = part_values(t)
            alb, r, m, cc, ccr, _d, _dc = alb_r
            top = part_top(name)
            mat = {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, top), 1.0], "metallicFactor": m, "roughnessFactor": r}}
            if cc > 0:
                if CLEARCOAT:
                    mat["extensions"] = {"KHR_materials_clearcoat": {"clearcoatFactor": cc, "clearcoatRoughnessFactor": ccr}}
                else:
                    mat["pbrMetallicRoughness"]["roughnessFactor"] = r + (ccr - r) * FOLD * cc
            new_material(name, mat)
        elif t["shader"] == "glass.gdshader":
            # the shader's tint, and its opacity between facing and grazing, averaged
            tint = srgb_to_linear(t.get("tint", (0.020, 0.026, 0.032, 1.0))[:3])
            facing = float(t.get("opacity_facing", 0.42))
            grazing = float(t.get("opacity_grazing", 0.96))
            alpha = facing + (grazing - facing) * 0.4
            new_material(name, {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, tint), alpha], "metallicFactor": 0.0,
                                                         "roughnessFactor": max(float(t.get("roughness", 0.02)), 0.03)},
                                "alphaMode": "BLEND"})
        elif t["shader"] == "frit.gdshader":
            frit_names.add(name)
            # d = 1 - v metres from the glass edge; at a distance the shader keeps it solid to
            # solid_width + 0.42 (band_width - solid_width), with no dots.
            edge = float(t.get("solid_width", 0.030)) + 0.42 * (float(t.get("band_width", 0.052)) - float(t.get("solid_width", 0.030)))
            rows = 256
            v = (np.arange(rows) + 0.5) / rows * FRIT_V[1] + FRIT_V[0]
            alpha = (1.0 - v < edge).astype(np.float64)
            frit_pic = np.zeros((rows, 4, 4))
            frit_pic[..., 3] = alpha[:, None]
            frit_tex = add_texture(add_image(ffmpeg_write(frit_pic, os.path.join(tmp, "frit.png")), "image/png"), 1)
            frit_alb = srgb_to_linear(t.get("albedo", (0.006, 0.006, 0.007, 1))[:3])
            new_material(name, {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, frit_alb), 1.0],
                                                         "baseColorTexture": {"index": frit_tex, "texCoord": 0},
                                                         "metallicFactor": 0.0, "roughnessFactor": float(t.get("roughness", 0.35))},
                                "alphaMode": "MASK", "alphaCutoff": 0.5})
        elif t["shader"] == "lamp.gdshader":
            # Emitter faces (vertex colour B 1) glow with the lamp's colour at energy x lit, as
            # the shader does seen straight on; the housing round them is its satin black.
            lamp_names.add(name)
            on = float(t.get("lit", 1.0))
            emit = srgb_to_linear(t.get("emit_colour", (0.957, 0.949, 0.929, 1))[:3])
            off = srgb_to_linear(t.get("off_albedo", (0.55, 0.55, 0.56, 1))[:3])
            face = off + (emit * 0.8 - off) * min(max(on, 0.0), 1.0) * 0.5
            mat = {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, face), 1.0], "metallicFactor": 0.0,
                                            "roughnessFactor": float(t.get("off_roughness", 0.3))}}
            if on > 0.0:
                mat["emissiveFactor"] = [*map(float, emit)]
                mat["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": float(t.get("energy", 6.0)) * on}}
            new_material(name, mat)
            housing = srgb_to_linear(t.get("housing_albedo", (0.018, 0.018, 0.02, 1))[:3])
            new_material(name + "_housing", {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, housing), 1.0],
                                             "metallicFactor": 0.0, "roughnessFactor": float(t.get("housing_roughness", 0.42))}})
        elif t["shader"] in ("badge.gdshader", "badge_etch.gdshader") and ext_path(t, "atlas"):
            ink_tex, panel_tex = atlas_textures(ext_path(t, "atlas"))
            if t["shader"] == "badge_etch.gdshader":
                # frosted print in the glass: the mark at the shader's opacity, blended
                frost = srgb_to_linear(t.get("frost", (0.82, 0.83, 0.82, 1))[:3])
                new_material(name, {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, frost), float(t.get("opacity", 0.42))],
                                                             "baseColorTexture": {"index": ink_tex},
                                                             "metallicFactor": 0.0, "roughnessFactor": 0.55},
                                    "alphaMode": "BLEND"})
                textured_extra.add(name)
            else:
                # the mark in each vertex's ink colour, over its backing panel where vertex alpha
                # asks for one (drawn as two layers, the mark a fraction of a millimetre above)
                badge_names.add(name)
                new_material(name, {"pbrMetallicRoughness": {"baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                                                             "baseColorTexture": {"index": ink_tex},
                                                             "metallicFactor": float(t.get("ink_metallic", 0.0)),
                                                             "roughnessFactor": float(t.get("ink_roughness", 0.35))},
                                    "alphaMode": "MASK", "alphaCutoff": 0.5})
                pc = srgb_to_linear(t.get("panel_colour", (0.957, 0.949, 0.929, 1))[:3])
                new_material(name + "_panel", {"pbrMetallicRoughness": {"baseColorFactor": [*map(float, pc), 1.0],
                                                                        "baseColorTexture": {"index": panel_tex},
                                                                        "metallicFactor": 0.0,
                                                                        "roughnessFactor": float(t.get("panel_roughness", 0.25))},
                                               "alphaMode": "MASK", "alphaCutoff": 0.5})
        elif t["shader"] == "screen.gdshader":
            # the drawn interface, averaged: a dim teal glow
            teal = srgb_to_linear(t.get("accent", (0.16, 0.78, 0.74, 1))[:3]) * float(t.get("glow", 0.9)) * 0.18
            new_material(name, {"pbrMetallicRoughness": {"baseColorFactor": [0.004, 0.004, 0.004, 1],
                                                         "metallicFactor": 0, "roughnessFactor": 0.08},
                                "emissiveFactor": [*map(float, teal)]})
        else:
            plain.append(name)
            new_material(name, from_source(name))

    # --- geometry ------------------------------------------------------------------
    textured = {n for n, i in mat_index.items() if "baseColorTexture" in materials[i].get("pbrMetallicRoughness", {})
                or "emissiveTexture" in materials[i] or "normalTexture" in materials[i]} | textured_extra | badge_names
    meshes, nodes = [], []
    geometry_of = {}
    def index_accessor(ids, key=None):
        ids = np.ascontiguousarray(ids)
        return w.accessor(ids.astype(np.uint16 if ids.size and ids.max() < 65536 else np.uint32), "SCALAR",
                          target=34963, key=key)

    def colour_accessor(rgb):
        cq = np.concatenate([(np.clip(rgb, 0, 1) * 255 + 0.5).astype(np.uint8),
                             np.full((rgb.shape[0], 1), 255, np.uint8)], axis=1)
        return w.accessor(cq, "VEC4", normalized=True)

    for ni, node in enumerate(j["nodes"]):
        out_node = {"name": node.get("name", "node%d" % ni)}
        for key in ("translation", "rotation", "scale", "matrix", "children"):
            if key in node:
                out_node[key] = node[key]
        nodes.append(out_node)
        # The race trim (look data node "decals": number panel, sponsor marks) is off in the
        # game's garage and showroom look, which is what the card shows: its node stays, empty.
        if "mesh" not in node or (out_node["name"] == DECALS_NODE and not DECALS):
            continue
        mesh = j["meshes"][node["mesh"]]
        prims = []
        # a left and a right wheel share geometry: identical arrays reuse one accessor
        for pi, p in enumerate(mesh["primitives"]):
            name = j["materials"][p["material"]]["name"]
            is_paint = slot_of(name) == "paint"
            pos = accessor(j, binary, p["attributes"]["POSITION"]).astype(np.float32)
            nor = accessor(j, binary, p["attributes"]["NORMAL"]).astype(np.float32)
            idx = accessor(j, binary, p["indices"]).ravel()
            col = accessor(j, binary, p["attributes"]["COLOR_0"]) if "COLOR_0" in p["attributes"] else None
            gkey = (pos.tobytes().__hash__(), nor.tobytes().__hash__(), idx.tobytes().__hash__())
            attrs = {
                "POSITION": w.accessor(pos, "VEC3", minmax=True, key=("p",) + gkey),
                "NORMAL": w.accessor(nor, "VEC3", key=("n",) + gkey),
            }
            if (name in textured or is_paint) and "TEXCOORD_0" in p["attributes"]:
                uv = accessor(j, binary, p["attributes"]["TEXCOORD_0"]).astype(np.float32)
                if materials[mat_index[name]].get("alphaMode") == "MASK" and name in frit_names:
                    uv = uv.copy()
                    uv[:, 1] = (uv[:, 1] - FRIT_V[0]) / FRIT_V[1]
                attrs["TEXCOORD_0"] = w.accessor(uv, "VEC2", key=("t",) + gkey + (name,))
            tris = idx.reshape(-1, 3)
            if name in lamp_names and col is not None:
                # split the faces: emitter (all three corners B 1) and housing
                emitter = (col[:, 2][tris] >= 0.99).all(axis=1)
                ao = 1 - 0.8 * (1 - col[:, 0:1])
                for faces, mname, with_ao in ((tris[emitter], name, False), (tris[~emitter], name + "_housing", True)):
                    if len(faces) == 0:
                        continue
                    a2 = dict(attrs)
                    if with_ao:
                        a2["COLOR_0"] = colour_accessor(np.repeat(ao, 3, axis=1))
                    prims.append({"attributes": a2, "indices": index_accessor(faces.ravel()), "material": mat_index[mname]})
                continue
            if name in badge_names and col is not None:
                panel = (col[:, 3][tris] >= 0.5).any(axis=1)
                if panel.any():
                    prims.append({"attributes": dict(attrs), "indices": index_accessor(tris[panel].ravel()),
                                  "material": mat_index[name + "_panel"]})
                ink = dict(attrs)
                ink["POSITION"] = w.accessor(pos + nor * 0.0003, "VEC3", minmax=True)
                ink["COLOR_0"] = colour_accessor(col[:, :3])
                prims.append({"attributes": ink, "indices": index_accessor(idx), "material": mat_index[name]})
                continue
            # vertex colour: what multiplies the base colour
            if is_paint:
                # the shader: base *= 1 - lower_tone * (1 - smoothstep(0.16, 0.40, y))
                y = pos[:, 1].astype(np.float64)
                t = np.clip((y - 0.16) / (0.40 - 0.16), 0, 1)
                low = 1 - t * t * (3 - 2 * t)
                f = 1 - 0.28 * low
                rgb = np.repeat(f[:, None], 3, axis=1)
            elif name in PARTS and col is not None:
                alb, _r, _m, _cc, _ccr, dust_amount_p, dust_c = PARTS[name]
                alb = srgb_to_linear(alb)
                dust_c = srgb_to_linear(dust_c)
                ao_v = col[:, 0:1]
                d = np.clip(1 - col[:, 1:2], 0, 1) * dust_amount_p
                rgb = (alb[None, :] * (1 - d) + dust_c[None, :] * d) * (1 - OCCLUSION_IN_ALBEDO * (1 - ao_v))
                # Godot keeps vertex colours in 8 bits, which rounds a near black linear albedo
                # (trim 0.001) to black: so a part's material holds its dustiest colour and the
                # vertex colour only the share of it (0 to 1), which 8 bits keep well.
                rgb = rgb / part_top(name)[None, :]
            else:
                rgb = None
            if rgb is not None:
                attrs["COLOR_0"] = colour_accessor(rgb)
            prims.append({"attributes": attrs, "indices": index_accessor(idx, ("i",) + gkey), "material": mat_index[name]})
        meshes.append({"name": mesh.get("name", out_node["name"]), "primitives": prims})
        out_node["mesh"] = len(meshes) - 1

    used = ["KHR_materials_emissive_strength"] + (["KHR_materials_clearcoat"] if CLEARCOAT else [])
    gl = {
        "asset": {"version": "2.0", "generator": "anyplay card: art_src/card/make_card_hero.py"},
        "extensionsUsed": used,
        "scene": 0,
        "scenes": [{"name": "Blade", "nodes": j["scenes"][j.get("scene", 0)]["nodes"]}],
        "nodes": nodes, "meshes": meshes, "materials": materials,
        "textures": textures, "images": images, "samplers": samplers,
        "accessors": w.accessors, "bufferViews": w.views,
    }
    body = b"".join(w.chunks)
    body += b"\0" * ((-len(body)) % 4)
    gl["buffers"] = [{"byteLength": len(body)}]
    js = json.dumps(gl, separators=(",", ":")).encode()
    js += b" " * ((-len(js)) % 4)
    out = b"glTF" + struct.pack("<II", 2, 12 + 8 + len(js) + 8 + len(body))
    out += struct.pack("<I", len(js)) + b"JSON" + js + struct.pack("<I", len(body)) + b"BIN\0" + body
    # Refuse anything over the launcher's limits (core/catalog.gd, ui/hero_view.gd) and only
    # then replace the card's file, in one step: a failed run leaves the last good model.
    assert len(out) <= MAX_HERO_BYTES, "hero.glb is %d bytes, over this card's %d budget" % (len(out), MAX_HERO_BYTES)
    assert len(nodes) <= 2000 and len(meshes) <= 2000 and len(w.accessors) <= 20000 and len(images) <= 64
    with open(OUT + ".tmp", "wb") as fh:
        fh.write(out)
    os.replace(OUT + ".tmp", OUT)
    for f in os.listdir(tmp):
        os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)
    tris = sum(j["accessors"][p["indices"]]["count"] // 3 for m in j["meshes"] for p in m["primitives"])
    print("HERO %s: %d bytes, %d triangles, %d nodes, %d accessors, %d images (lod%s, %d maps, clearcoat %s)"
          % (OUT, len(out), tris, len(nodes), len(w.accessors), len(images), LOD, TEX, CLEARCOAT))


main()
