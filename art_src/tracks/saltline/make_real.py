"""Saltline's photoreal layer: the scanned road and ground textures and the
lap map the road shader reads. Plain Python 3 and ffmpeg (no Blender):

    python3 make_real.py

Writes into G/tracks/saltline/textures/:
  road_a_diff.jpg, road_a_nor.jpg     Poly Haven Asphalt Track, 4096 px over 2 m
  road_b_diff.jpg, road_b_nor.jpg     Poly Haven Asphalt 02 (cracked road), 4096 px over 3 m
  road_rough.png                      R = Asphalt Track roughness, G = Asphalt 02
                                      roughness, B = Asphalt 02 cracks (0 = crack)
  road_a_diff_1k.jpg, road_b_diff_1k.jpg, road_rough_1k.png, road_a_nor_1k.jpg
                                      the same at 1024 for the phone tiers
  ground_diff.jpg, ground_nor.jpg, ground_rough.jpg
                                      Poly Haven Mud Cracked Dry Riverbed 002 at
                                      2048 (desktop), *_1k.jpg for phones
  gravel_rough.jpg, concrete_rough.jpg  roughness for the gravel and concrete scans
  road_lap.png                        one texel per 2 m of the lap (u = metres / lap length),
                                      two rows. Row 0 (v = 0.25): R = rubber laid down (braking zones and corner exits,
                                      from track.json's own speed along the racing line),
                                      G = half the road's width / 16 m (layout.py),
                                      B = braking (skid marks), A = the grid (oil stains).
                                      Row 1 (v = 0.75): R, G = run off left and right of the
                                      kerb to the wall face / 16 m; B, A = gravel trap there
  road_grid.json                      the twelve grid slots in road UV (lateral, metres)
"""
import json, math, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
G = os.path.join(ROOT, "games", "unleashed", "tracks", "saltline")
TEX = os.path.join(G, "textures")
PH = os.path.join(HERE, "polyhaven")
FF = ["ffmpeg", "-loglevel", "error", "-y"]


def ff(*args):
    subprocess.run(FF + list(args), check=True)


def jpg(src, dst, size=None, q=2):
    vf = ["-vf", "scale=%d:%d:flags=lanczos" % (size, size)] if size else []
    ff("-i", os.path.join(PH, src), *vf, "-q:v", str(q), os.path.join(TEX, dst))
    print("wrote", dst)


def rough_pack(size, dst):
    s = "scale=%d:%d:flags=lanczos," % (size, size)
    # cracks: the dark lines of Asphalt 02's colour, as 0 in a white field
    ff("-i", os.path.join(PH, "asphalt_02_rough_4k.jpg"),
       "-i", os.path.join(PH, "asphalt_02_diff_4k.jpg"),
       "-i", os.path.join(PH, "asphalt_track_rough_4k.jpg"),
       "-filter_complex",
       "[0]%sformat=gray[g];[1]%sformat=gray,curves=all='0/0 0.12/0.0 0.22/1 1/1'[b];[2]%sformat=gray[r];"
       "[g][b][r]mergeplanes=0x001020:gbrp,format=rgb24" % (s, s, s),
       os.path.join(TEX, dst))
    print("wrote", dst)


def textures():
    jpg("asphalt_track_diff_4k.jpg", "road_a_diff.jpg")
    jpg("asphalt_track_nor_gl_4k.jpg", "road_a_nor.jpg")
    jpg("asphalt_02_diff_4k.jpg", "road_b_diff.jpg")
    jpg("asphalt_02_nor_gl_4k.jpg", "road_b_nor.jpg")
    rough_pack(4096, "road_rough.png")
    jpg("asphalt_track_diff_4k.jpg", "road_a_diff_1k.jpg", 1024)
    jpg("asphalt_track_nor_gl_4k.jpg", "road_a_nor_1k.jpg", 1024)
    jpg("asphalt_02_diff_4k.jpg", "road_b_diff_1k.jpg", 1024)
    rough_pack(1024, "road_rough_1k.png")
    jpg("mud_cracked_dry_riverbed_002_diff_4k.jpg", "ground_diff.jpg", 2048)
    jpg("mud_cracked_dry_riverbed_002_nor_gl_4k.jpg", "ground_nor.jpg", 2048)
    jpg("mud_cracked_dry_riverbed_002_rough_4k.jpg", "ground_rough.jpg", 2048)
    jpg("mud_cracked_dry_riverbed_002_diff_4k.jpg", "ground_diff_1k.jpg", 1024)
    jpg("bicolour_gravel_rough_2k.jpg", "gravel_rough.jpg", 1024)
    jpg("concrete_slab_wall_02_rough_2k.jpg", "concrete_rough.jpg", 1024)


def smooth(a, r):
    n = len(a)
    out = []
    for i in range(n):
        acc = 0.0
        w = 0.0
        for k in range(-r, r + 1):
            f = 1.0 - abs(k) / (r + 1.0)
            acc += a[(i + k) % n] * f
            w += f
        out.append(acc / w)
    return out


def lap():
    tj = json.load(open(os.path.join(G, "track.json")))
    L = float(tj["length_m"])
    centre = tj["centre"]
    vt = [float(x) for x in tj["speed_kmh"]]
    nt = len(centre)
    lap_ = layout.Lap()
    n = lap_.n                  # the road's UV.y runs i * (L / n) (build_saltline.py)
    step = L / n
    # track.json's samples (nt of them) resampled onto the road's n
    v = [vt[min(nt - 1, int(round(i * step / (L / nt))))] for i in range(n)]
    # braking: speed falling along the line (km/h per metre)
    brake, exitv = [], []
    for i in range(n):
        dv = (v[(i + 2) % n] - v[(i - 2) % n]) / (4.0 * step)
        brake.append(max(0.0, -dv))
        exitv.append(max(0.0, dv))
    kap = [abs(k) for k in lap_.kappa_smooth]
    bmax = max(brake) or 1.0
    emax = max(exitv) or 1.0
    kmax = max(kap) or 1.0
    brake = smooth([min(1.0, b / (0.55 * bmax)) for b in brake], 6)
    # corner exits: accelerating while still turning
    ex = smooth([min(1.0, e / (0.6 * emax)) * min(1.0, kap[i] / (0.35 * kmax) + 0.2) for i, e in enumerate(exitv)], 6)
    turn = smooth([min(1.0, k / (0.5 * kmax)) for k in kap], 8)
    rubber = [min(1.0, 0.35 + 0.65 * max(brake[i], ex[i], 0.6 * turn[i])) for i in range(n)]
    # the grid: twelve slots behind the start line
    slots = []
    grid = [0.0] * n
    for sp in tj["spawns"]:
        p = (sp[0], sp[2])
        best, bi = 1e18, 0
        for i, c in enumerate(centre):
            d = (c[0] - p[0]) ** 2 + (c[2] - p[1]) ** 2
            if d < best:
                best, bi = d, i
        a, b = centre[(bi - 1) % nt], centre[(bi + 1) % nt]
        tx, tz = b[0] - a[0], b[2] - a[2]
        tl = math.hypot(tx, tz)
        tx, tz = tx / tl, tz / tl
        lx, lz = tz, -tx          # Vector3.UP.cross(t): (t.z, 0, -t.x)
        dx, dz = p[0] - centre[bi][0], p[1] - centre[bi][2]
        s = (bi * (L / nt) + dx * tx + dz * tz) % L
        lat = dx * lx + dz * lz
        slots.append([round(lat, 3), round(s, 3)])
        gi = int(round(s / step))
        for k in range(-3, 4):
            grid[(gi + k) % n] = 1.0
    raw = bytearray()
    for i in range(n):
        half = lap_.width[i] * 0.5
        raw += bytes([int(round(255 * rubber[i])), int(round(255 * min(1.0, half / 16.0))),
                      int(round(255 * brake[i])), int(round(255 * grid[i]))])
    # second row: the run off on each side (metres from the kerb's outer edge
    # to the wall face, / 16) and whether it is a gravel trap
    for i in range(n):
        rl, rr = lap_.runoff_l[i], lap_.runoff_r[i]
        raw += bytes([int(round(255 * min(1.0, rl / 16.0))), int(round(255 * min(1.0, rr / 16.0))),
                      255 if rl > 6.5 else 0, 255 if rr > 6.5 else 0])
    tmp = os.path.join(HERE, "_lap.raw")
    open(tmp, "wb").write(raw)
    ff("-f", "rawvideo", "-pix_fmt", "rgba", "-s", "%dx2" % n, "-i", tmp, os.path.join(TEX, "road_lap.png"))
    os.remove(tmp)
    json.dump({"length_m": L, "texels": n, "slots": slots,
               "about": "grid slots in road UV: [metres left of the centre line, metres along the lap]"},
              open(os.path.join(TEX, "road_grid.json"), "w"), indent=1)
    print("wrote road_lap.png (%d texels), road_grid.json; braking texels %d, widest half %.1f m" % (
        n, sum(1 for b in brake if b > 0.3), max(lap_.width) / 2))


if __name__ == "__main__":
    what = sys.argv[1:] or ["all"]
    if "all" in what or "textures" in what:
        textures()
    if "all" in what or "lap" in what:
        lap()
