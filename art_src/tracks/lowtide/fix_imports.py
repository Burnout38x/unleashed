"""After the shared setup_imports.gd: the light map stays lossless (block
compression bands its soft pools), and the scenes keep full precision
vertices (the phone scene's sector meshes are 400 m across: compressed
positions move small sign faces by millimetres and skew their lettering).
python3 fix_imports.py"""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
G = os.path.abspath(os.path.join(HERE, "..", "..", "..", "games", "unleashed", "tracks", "lowtide"))
p = os.path.join(G, "textures", "lightmap.png.import")
if os.path.exists(p):
    s = open(p).read()
    s = s.replace("compress/mode=2", "compress/mode=0")
    open(p, "w").write(s)
    print("fix_imports: lightmap.png lossless")
for f in ("track.glb.import", "track_low.glb.import"):
    p = os.path.join(G, f)
    if os.path.exists(p):
        s = open(p).read()
        s = s.replace("meshes/force_disable_compression=false", "meshes/force_disable_compression=true")
        open(p, "w").write(s)
        print("fix_imports: %s full precision" % f)
