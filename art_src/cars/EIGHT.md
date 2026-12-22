# The eight scripted cars: progress

Brief (15 December): build Zenith, Halo, Mantis (hover) and Wraith, Cinder, Vapor, Rook, Ridge (wheels) as scripted
Blender models on `carkit.py`, in three batches, each with its look file, levels of detail and captures in `U/build-eight/`.

## How to rebuild one car

    tools/one_at_a_time.sh /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P art_src/cars/make_<id>.py
    Godot --headless --path . --import ; python3 art_src/cars/copy_imports.py <id> ; Godot --headless --path . --import

The build writes `games/unleashed/models/<id>/`, `art_src/cars/<id>_source.blend`, the look file `games/unleashed/cars/<id>.json`
(carkit's LOOK setting) and the car's badge spot materials `materials/car/badge_cells/<id>_{emblem,wordmark,model_name,plate}.tres`.
A trial build that touches nothing in the game: set `CARKIT_OUT=<folder>` (models, blend and look file go there).

## Kit changes (carkit.py), all opt in: Blade, Pip, Bruiser and Skiff build exactly as before

Checked: Skiff and Bruiser LOD0 built with the old and the new kit give identical vertex positions on every node.

- `LAMPS` entries may carry `proj=n` (head: n projector modules, each a chrome bowl, dark barrel, lit emitter and a
  domed glass lens, under the lit guide strip) and `bar=True` (tail: one round lit light guide tube over a chrome strip).
- `TAIL_EXITS` entries may carry `slats=n` (more slats for a taller exit).
- `WHEEL_SLOTS=(count, open share)`: blade wheels with more, thinner cover slots. `WHEEL_TREAD=True`: tread blocks.
- `PAD_STYLE="ring"`: open ring hover pads (spokes and a hub emitter) instead of closed pods.
- Helpers: `foil` (wings, fins, rings of wing section), `_lathe` (turned parts), `plate` with `flank_surf`/`top_surf`
  (armour plates, skirts, spats laid on the uncut skin), `side_x(y, z)` (the flank's half width at a height).
- `LOOK=dict(...)`: writes the look file and the badge spot materials from LOD0 (dimensions, slots, badges, pads).
- `ARCH_REAR=False`: no rear arches, the rear wheels run faired inside the body (Vapor).
- `CARKIT_OUT` environment variable for trial builds.

## Batches

| Car | Batch | Script | Status |
|---|---|---|---|
| Wraith | 1 | make_wraith.py | in game: full build, look file, imported, car_look_test passes |
| Zenith | 1 | make_zenith.py | in game: full build, look file, imported, car_look_test passes |
| Halo | 2 | make_halo.py | drafted |
| Mantis | 2 | make_mantis.py | drafted |
| Vapor | 2 | make_vapor.py | drafted |
| Cinder | 3 | make_cinder.py | drafted |
| Rook | 3 | make_rook.py | drafted |
| Ridge | 3 | make_ridge.py | drafted |

## Log

- 14:05 UTC: kit changes in, regression checked; all eight scripts drafted; first trial builds queued.
- 15:05 UTC: trial builds of all eight done (the heavy slot queue took an hour). The six later cars' look files are held
  back (kept outside the game) until their batch, so the game keeps showing a finished car for them meanwhile; their
  trial models sit in `models/<id>/` without textures.
- 15:10 UTC: batch 1 (Wraith, Zenith) full builds with bake, imported with Blade's import settings, added to
  `tests/car_look_test.gd` NEW_CARS. car_look_test, roster_test, garage_test, hover_test pass.
- Fixes already made in the batch 2 and 3 scripts after their trial sheets: cabin heights (dash top must stay 8 cm under
  the glass: 0.87 + CABIN_DZ below the crown at y -0.55 + CABIN_DY), Vapor's rear wheels now faired inside the body
  (kit ARCH_REAR=False) with a spat outlined by shut lines instead of an applied panel, tail badge heights checked
  against the slit rows (the slit sits between the crease and the shoulder fillet's start, not the shoulder).
- 15:33 UTC: batch 1 captures in `build-eight/` (`<id>_eight_{front34,side,rear34,place_chase}.png`, and
  `<id>_pair_{side,place_chase}.png` beside Bruiser on Saltline's grid). Handed back to the lead for review.
  Own view: at Bruiser's level, a little above it at the rear (lamp band, projector heads, exits with slats); not
  photoreal. Zenith's tail is a plain slab under the fin and its ring pads read as white discs. Next: batch 2
  (Halo, Mantis, Vapor), then batch 3, then the sixteen car line up sheet.

## Helper scripts (scratch, not shipped)

Trial sheets (Workbench material, zebra and black silhouette views of LOD0) were made with a small Blender script
in the session's scratch folder; captures with `games/unleashed/cars/showroom_check.gd` (shots front34, side, rear34,
place_chase, and `--with bruiser` for the pair).
