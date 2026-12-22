# Pines for the track builder

Folder: `res://games/unleashed/tracks/shared/flora/`

- Table and helper: `flora_pines.gd` (preload it; no class_name)
- Meshes: `pine_<tree>_<level>.res`, where tree is tall, slender, worn or young, and level is near, mid, far or phone
- Material: `pines.tres` on desktop (2048 atlas) and `pines_phone.tres` on phones (1024 atlas). Both use the shader `pine_foliage.gdshader`.
- Textures: `pines_albedo(_1k).png` holds sRGB colour plus coverage. `pines_nrt(_1k).png` holds the normal in R and G, roughness in B and translucency in A. Its import keeps normal-map conversion and alpha-border fixing off: leave those settings as they are.
- Sources: `art_src/props/pines/build_pines.py` (Blender) writes the textures and `pines_meshes.json`. `make_res.gd` (Godot) writes the .res and .tres files. `pines_source.blend` holds the four source trees. `test_pines.gd` is the test bench.

## Triangles and heights (at scale 1)

| tree | height | near | mid | far | phone |
|---|---|---|---|---|---|
| tall (full spruce) | 22 m | 1596 | 246 | 4 | 162 |
| slender | 20 m | 1412 | 234 | 4 | 162 |
| worn (wind worn, gaps, leaning top) | 15.5 m | 1340 | 230 | 4 | 172 |
| young | 4.6 m | 1162 | 134 | 4 | 118 |

The old Terrace cone was 10 m at scale 1. To keep the present skyline, multiply flora.json's scale by about 0.5 to 0.6 for tall and slender, and by 0.65 for worn. Real mountain spruces are 20 to 35 m.

## Distances

- Desktop: near 0 to 60 m, mid 60 to 200 m, far (two crossed impostor cards) from 200 to 2800 m.
- Phones: phone 0 to 140 m, then far.
- Margins are 0 and fading is off. With fading off, a margin acts as a hysteresis band, so a tile that starts inside it would show neither level.

## Placing them

The simplest way:

```gdscript
const Pines := preload("res://games/unleashed/tracks/shared/flora/flora_pines.gd")
# rows: [x, y, z, yaw, scale, tree]; tree is 0..3 or "tall", "slender", "worn" or "young"
Pines.add_wood(self, rows, phone)          # tile 50 m (far uses 200 m), shadows from the near level only
```

`add_wood` makes one MultiMeshInstance3D for each tree, level and square tile. Each has its own `visibility_range_begin` and `visibility_range_end`, because Godot picks the level for the whole tile, not for each tree. For your own MultiMeshes, follow the same pattern:

- Use `Pines.mesh(tree, level)` with `material_override = Pines.material(phone)`.
- Use transform format TRANSFORM_3D. Put yaw and uniform scale in the basis.
- No custom data is needed. The shader takes a tint and a ±12 % size change from each instance's position. For your own tint, set `use_instance_custom = true` on the material, turn on `use_custom_data` and pass a Color (1 = no change).
- Keep tiles to about 50 m for near and mid. Larger tiles switch level too early or too late.
- A suggested mix: about 55 % tall, 20 % slender, 12 % worn and 13 % young. Put young trees at the wood edges and worn trees on ridges.

Shader switches (material parameters):

- `wind_enabled` and `wind_strength` control the sway
- `tint_amount` and `size_variation` control the per-tree variety
- `inner_dark` controls how dark the inner crown is
- `translucency` controls the light through the needles
- `alpha_cut` and `alpha_mip_scale` control how solid the coverage stays at distance

## Round 2 (shader and textures; paths, names and keys unchanged)

- Only the near level casts shadows by default. With its own shadow on itself, a mid tree was about 15 % darker than the near tree at the 60 m swap. To cast from the mid level too, pass `add_wood(..., shadows, true)` (the new last argument, `mid_shadows`).
- The impostor cards (far, and the core of mid and phone) build their normal toward the camera in the shader. This stops the pale cream crowns on phones when the sun is behind or beside them.
- Cards seen edge on now thin out (`edge_fade`), so they show no streaks.

## Cost

2,000 trees on Apple silicon: 27 near, 228 mid and 1,745 far, all in view. Times were measured at 1920x1080 (Godot reported the viewport as 1600x900) while other builders were using the Mac:

- Forward+: GPU time 5.3 to 6.4 ms with the wood and 2.4 to 2.8 ms without, so the wood adds about 3 ms. Tree shadows are about 0.4 of that.
- gl_compatibility on desktop: frame time 2.4 to 5.2 ms with the wood and 1.1 to 2.4 ms without, so the wood adds about 1.3 to 2.8 ms. Godot reports no GPU timer in this renderer.
- Phone levels (gl_compatibility): frame time 1.8 to 3.3 ms with the wood and 1.2 to 4.1 ms without. The run was too noisy to give a firm figure, and there were 16,000 primitives in frame.

Round 2, same scene, with shadows from the near level only:

- Forward+: GPU time 6.1 ms with the wood and 2.8 ms without.
- gl_compatibility on desktop: frame time 2.1 ms with the wood and 1.1 ms without.
- Phone levels: frame time 1.7 ms with the wood and 1.1 ms without.
