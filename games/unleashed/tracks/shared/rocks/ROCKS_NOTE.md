# Rock kit: note for the track builder

Folder: `res://games/unleashed/tracks/shared/rocks/`. Everything uses Godot axes, with +Y up.

Sources are in `art_src/props/rocks/`:
- `build_slate.py` renders the slate textures from real displaced geometry.
- `build_rocks.py` builds the meshes and renders the mine mouth's timber from displaced wood grain.
- `make_res.gd` turns those into the `.res` and `.tres` files.
- `test_rocks.gd` is the test bench.

Pictures are in `build-terrace/rocks/`. In each `<renderer>_rocks_sheet.png` the new kit is in the top three rows and the old r8 pictures 2 to 4 are at the bottom.

## Materials (one shader, `rock.gdshader`, both renderers)
- **`rock.tres`** (phone: **`rock_phone.tres`**) is for the walls, the ceiling, the boulders and the outcrops.
  - It uses `rock_albedo`, `rock_normal` and `rock_orm` (R occlusion, G roughness, B height), 2048 for desktop and `_1k` for phones.
  - One slate tile is 6 m on the panels, so the joins have no texture seam. Boulders are textured triplanar, so they need no UVs.
- **`mouth.tres`** (phone: **`mouth_phone.tres`**) is for the mine mouth. Its atlas holds the timber in the left half and the slate in the right half.
- Each mesh already carries its material, so no override is needed.
- Material parameters you can change:
  - `tint`: colour multiplier for the whole material.
  - `tri_tint`: brightness of the triplanar pieces (boulders, outcrops, mouth stones).
  - `tri_tilt`: angle of the beds on the triplanar pieces.
  - `wet_strength`: how strong the damp darkening is.
  - `normal_strength` and `ao_strength`.

## Gallery panels (gallery 12.0 m wide, 6.0 m high, flat roof)
- **Walls** are `wall_1_near.res`, `wall_2_near.res` and `wall_3_near.res` (1,440 triangles each). Phone versions are `wall_N_phone.res` (96).
  - Each is 6.0 m long and 6.0 m high.
  - Pivot: at floor level, on the wall line, at the panel's start.
  - The panel runs +X for 6 m and up +Y for 6 m. It faces the road on +Z, and its relief goes to −Z (into the rock), 0.15 to 0.6 m deep.
  - No part is nearer the road than the wall line.
  - The left wall (−Z side of the centre line when the gallery runs +X) goes at local (x0, 0, −6) with yaw 0.
  - The right wall goes at (x0 + 6, 0, +6) with yaw 180°.
- **Joins:** every variant has the same end profile, with 0.3 m kept identical at both ends, so any variant can follow any other with no step. This also works across the 180° turn.
  - The bottom row is 0.15 m into the rock and the top row 0.45 m.
  - Vary the order, for example 1 2 3 2 1 3.
  - On your 28 m bend, set each panel along the chord between gallery.json points. The outer wall's joints open a narrow wedge there, no wider than the relief, which is deepest at the joints. I have not checked it on the bend.
- **Ceiling** is `ceiling_near.res` (1,248 triangles); phone `ceiling_phone.res` (96).
  - Pivot: on the centre line at floor level, at the panel's start. It runs +X for 6 m and spans Z ±6.45.
  - Its lowest face is at Y 6.0 and its relief goes up to about 6.45.
  - Its edges meet the walls' top row 0.45 m into the rock. It tiles end to end with no step.

## Mine mouth
`mouth_near.res` has 2,460 triangles and `mouth_phone.res` has 108.
- Pivot: on the centre line at floor level, in the portal plane.
- The opening runs across Z ±6.0 and is 6.0 m high. The gallery's inside is +X.
- Entry mouth: turn it so +X points along +forward of the first gallery.json point.
- Exit mouth: turn it 180°, so +X points along −forward of the last point.
- Timber posts stand at |Z| 6.0 to 6.62, with the inner face on the wall line.
- The lintel runs from Y 5.9 to 6.75 over Z ±7.45.
- Rough dressed stone jambs run from |Z| 6.66 to 7.5, and a course of stones sits above the lintel up to Y 9.0.
- Depth through the portal is X −0.8 to 0.7.
- Nothing stands inside the 12 m opening, and the outer face reaches 7.5 m from the centre line, inside your 15 m limit.

## Boulders and outcrops

| piece | size | near | far | phone |
|---|---|---|---|---|
| boulder_1 | 0.5 m | 300 | 60 | 24 |
| boulder_2 | 1.0 m | 420 | 60 | 24 |
| boulder_3 | 1.8 m | 560 | 60 | 24 |
| boulder_4 | 2.8 m | 700 | 60 | 24 |
| boulder_5 | 4.0 m | 800 | 60 | 24 |
| outcrop_1 | 7 m | 800 | 60 | 24 |
| outcrop_2 | 9 m | 800 | 60 | 24 |

- Size is the largest horizontal extent at scale 1.
- Files are named `boulder_N_<near|far|phone>.res` and `outcrop_N_<near|far|phone>.res`.
- Pivot: the ground contact centre. About 28 % of a boulder's height and 35 % of an outcrop's lies below the pivot, so they sit into a slope.
- Any yaw works, and a tilt of up to about 15° is fine. Scale 0.7 to 1.4 is fine.
- Suggested levels: near to 60 m, far to 400 m, then hide boulders under 1 m. On phones, use the phone level for all of them.
