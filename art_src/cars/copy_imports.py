"""Gives a car's model and texture files Blade's import settings (texture
compression, mipmaps, normal map mode, mesh options), so every car imports alike.

Run (plain Python 3, after one `godot --headless --import` has made the .import files):
    python3 copy_imports.py <car_id>
then run `godot --headless --path <U> --import` again to reimport with them.
Keeps each file's own header (uid, imported paths); replaces only [params].
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.normpath(os.path.join(HERE, "..", "..", "games", "unleashed", "models"))


def params(path):
    text = open(path).read()
    i = text.index("[params]")
    return text[:i], text[i:]


def main(car):
    src_dir = os.path.join(MODELS, "blade")
    dst_dir = os.path.join(MODELS, car)
    changed = 0
    for name in sorted(os.listdir(dst_dir)):
        if not name.endswith(".import"):
            continue
        kind = name[len(car) + 1:]          # e.g. ao_2048.png.import, lod0.glb.import
        if kind.endswith(".glb.import"):
            kind = "lod0.glb.import"
        src = os.path.join(src_dir, "blade_" + kind)
        if not os.path.exists(src):
            print("no Blade import for", name)
            continue
        _, p = params(src)
        p = p.replace('nodes/root_name="blade"', 'nodes/root_name="%s"' % car)
        head, old = params(os.path.join(dst_dir, name))
        if old != p:
            open(os.path.join(dst_dir, name), "w").write(head + p)
            changed += 1
    print("import settings copied:", changed)


if __name__ == "__main__":
    main(sys.argv[1])
