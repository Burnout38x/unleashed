# Unleashed: the look

Lens: LOOK. Written 2026-12-14. Figures marked "est." are estimates to be replaced by measurements in G12.

## 1. Identity

1. Unleashed is a real world caught at the edge of the day: low sun or wet night, long shadows, real paint, real asphalt, real rain.
2. Over that world sits a graphic layer of pure light: drift charge glows ember orange, boost burns ion teal, and both are drawn as flat, sharp ribbons that no real car could make.
3. Every car carries one continuous light blade across its nose and one ember slit across its tail, so a car is recognisable as Unleashed from its silhouette at night.
4. Tracks are dressed like places people live and work, with invented brands, hand painted signs and clutter, never empty showroom tarmac.
5. Nothing on screen shimmers, crawls or grains: clean edges beat extra effects at every tier.

**Start grid at dusk.** Low camera behind the third row, sun just above the horizon ahead. Eight cars in two staggered rows; paint shows a warm sun streak on the roof, cool sky on the flanks. Wet patches mirror the gantry's five red lamps glowing in amber haze. Nose blades lit white, tail slits ember. Banners with invented brands sag between poles. Grade: warm highlights, teal shadows, blacks lifted at most 3 percent.

**Drift through a corner.** Three quarter chase view, car 30 degrees sideways. Tyre smoke is backlit so its edges glow. A flat ember ribbon runs from the rear wheels, thickening and stepping amber, orange, white hot as charge grows. Kerbs blur radially at the frame edges; the car stays crisp.

**A crash.** Time slows to 15 percent. The car hits a tyre wall; the bumper tears off and tumbles, the bonnet buckles, glass crazes. Short white yellow spark streaks; a thin teal ring pulses from the impact point. The camera orbits 40 degrees in 1.2 seconds, then snaps back to the chase view at full speed.

## 2. The mix

**The rule: anything that exists in the world is physical; anything that is information or game power is graphic.** Physical things use real materials and obey the scene's light. Graphic things are unlit, flat or outlined, never cast shadows, and use only the game's two signal colours plus white.

| Realistic (physical) | Stylised (graphic) |
| --- | --- |
| Materials: metal, rubber, concrete, glass, fabric, all physically based | Speed effects: radial streaks, edge blur, wind lines |
| Lighting: one sun or moon, sky light, real lamps | Boost trails: flat teal ribbons with a hard edge |
| Car paint: base coat, metal flakes, clear coat | Drift charge: ember ribbon in three steps |
| Asphalt: aggregate, patches, tar seams, wet puddles | Pickups: floating crystal shapes with an outline |
| Weather: rain, wet sheen, mist, dust | Interface and hit markers |
| Tyre smoke, sparks (shape and light are physical) | Colour grading: warm highlights, teal shadows, pushed saturation on signal colours only |

Smoke and sparks are physical in shape but may be boosted in brightness for readability.

## 3. The game's graphics menu

Lives in Unleashed's own pause and main menu (owner's decision: graphics per game). Phone default = Helio G99 class; desktop default = any machine running Forward+.

| Option | Choices | What it changes | Phone default | Desktop default | Cost (est.) |
| --- | --- | --- | --- | --- | --- |
| Preset | Low, Medium, High, Ultra, Custom | Sets all below | Low (G99), Medium (faster chips) | High | n/a |
| Resolution scale | Auto, then 50 to 100 percent in steps of 5, above Auto only | Viewport 3D scale; interface always native. Auto reads screen size and GPU and picks the start, then lowers it if the frame rate target is missed for 3 seconds. Phones: bilinear. Desktop: FSR 2 | Auto (about 70 percent on a 1080p phone) | Auto (100 percent) | Linear with pixel count; 100 vs 70 percent is about +100 percent GPU fill |
| Frame rate target | 30, 60, 90, 120, Unlimited (only rates the display supports) | Frame cap and the target Auto aims for | 60 | Display rate | 60 vs 30: double GPU time, more heat |
| Shadows | Off, Low, Medium, High | Off = baked only; Low = one 1024 cascade for cars; High = 4 cascades at 4096 with soft filter | Low | High | Low 1 to 2 ms phone; High 2 ms desktop |
| Lighting | Baked, Baked plus, Dynamic | Baked = lightmaps and probes; Baked plus adds screen space ambient occlusion; Dynamic = SDFGI global light | Baked | Baked plus | Dynamic 3 to 5 ms desktop |
| Reflections | Probes, Screen space, Enhanced | Probes = baked cube maps; Screen space adds SSR on wet roads and paint | Probes | Screen space | SSR 1.5 to 3 ms desktop |
| Anti aliasing | Off, MSAA 2x, MSAA 4x, TAA plus FSR 2 (desktop) | Edge smoothing; alpha to coverage on fences | MSAA 4x (cheap on Mali tile GPUs) | MSAA 4x | 4x on Mali about 5 to 10 percent |
| Effects quality | Low, Medium, High | Particle counts, smoke lighting, motion blur on or off | Low | High | 0.5 to 2 ms |
| Texture quality | Half, Full | Drops top mip level | Full if 4 GB RAM or more | Full | Memory only |
| Draw distance | Near, Far, Very far | Level of detail ranges and prop fade | Near | Far | CPU draw calls |
| Motion blur | Off, Light | Camera blur on world only, never on cars | Off | Light | 1 ms |
| Ray traced reflections and shadows | On, Off | See below | Hidden | Hidden until proven | Unknown |

**Ray tracing, honestly.** Godot's stable release has no ready made ray traced effects, only the low level rendering interface; G99 class phones have no ray tracing hardware. The entry is shown only when the renderer is Forward+, the GPU reports ray tracing support through the low level interface, and the ray tracing spike (PLAN Open gaps) has passed. Until then nothing is called ray tracing; Ultra offers "Enhanced reflections" (SDFGI, SSR, denser probes) instead. After a passed spike it reads "Ray traced reflections and shadows (experimental)".

## 4. Tiers

| | Phone low (G99, Compatibility) | Phone high (newer phones, Compatibility) | Desktop high (Forward+) | Desktop ultra (Forward+) |
| --- | --- | --- | --- | --- |
| Lighting | Lightmaps, one sun, no real time lights | Lightmaps plus 4 real time lamps near the car | Lightmaps, SSAO, volumetric haze | SDFGI, SSIL, volumetric fog |
| Shadows | Baked; car blob shadow plus one 1024 cascade | 2048, 2 cascades | 4096, 4 cascades | 4096 soft, contact shadows |
| Reflections | 2 baked probes per sector, paint uses a sky cube | Probes per sector | Probes plus SSR | Probes plus SSR plus SDFGI (or ray traced if proven) |
| Anti aliasing | MSAA 4x | MSAA 4x | MSAA 4x | TAA plus FSR 2 Quality |
| Post | Tonemap, grade lookup, bloom 1 pass | Plus light bloom, vignette | Plus motion blur, depth of field in replays | Plus lens dirt in replays |
| Textures | 512 car, 256 props | 1024 car, 512 props | 2048 car, 1024 props | 4096 hero car, 2048 props |
| Model detail | Lowest level | Middle level | Full | Full, near level of detail held longer |
| Particles | 64 smoke, 32 sparks | 160, 64 | 600, 200 | 1500, 400, lit smoke |
| Draw distance | 250 m | 400 m | 900 m | 1500 m |

**Marketing:** store and trailer shots from desktop high (what most players see). Desktop ultra only for key art, labelled "PC". Phone store listings use phone high, captured on a real phone, never desktop shots.

## 5. Track themes

**Saltline Causeway.** Golden hour. Palette: bone white, rose pink, steel blue, amber.
Props: brine pools with pump stations, salt heaps under tarps, wind turbines, causeway bridge, rusted rail gantries, fuel kiosk (invented brand), fishing floats on wire, road crew trailers, a leaning lighthouse.
Memorable detail: pink brine pools mirror the sky so the road seems to float, and the turbine shadows sweep across the track.

**Kiln District.** Night in rain. Palette: wet black, brick red, sodium orange, teal signs.
Props: brick kilns glowing through grates, steam vents, pallets of glazed tiles, hand painted shutters, overhead cables, tea stalls with tarps, parked scooters, a freight tram line, invented neon signs.
Memorable detail: one kiln door opens as you pass on lap two and floods the corner with orange light.

**Terrace Pass.** Early morning mist. Palette: moss green, slate grey, cream, cherry red.
Props: stone crop terraces, irrigation pipes, a cable car, flower planters at bends, log piles, goats behind a fence, timber snow sheds, distance markers, a hut cafe.
Memorable detail: a gondola passes overhead at the hairpin and its shadow crosses your bonnet.

## 6. Car design language

Proportions: wheels at the corners, short overhangs, cab slightly forward, a 12 degree rake (the interface's angle). Ours: the single nose light blade (no headlight eyes), wheel arches as pods joined by a crease, a hoop wing over the tail, the ember slit, flat panels with one hard crease.

Must not: shield or kidney grilles, twin round lamps, any known maker's intakes or scoops, any real badge. Each car is compared side by side with the ten closest real cars before it ships; the current front page car fails and is replaced.

Archetypes for release: **Blade** (balanced coupe), **Pip** (tiny, light, nimble, near kart), **Bruiser** (heavy, wide, rams well), **Ridge** (raised rally wedge, best on dirt), **Vapor** (long, low, fastest top speed).

Damage: stage 1 scuffs and paint chips (mask in paint shader); stage 2 dents (blended prebuilt dent shapes per panel) and cracked glass decal; stage 3 bumper, bonnet, wing, mirror and wheel covers detach through the physics kit. Light blade flickers when the nose is hit.

## 7. Effects and readability (6 inch screen at speed)

| Effect | What the player must read |
| --- | --- |
| Drift smoke | Who is drifting and which way; smoke never hides the car ahead for more than 0.3 s |
| Drift charge | Charge level in three colour steps, visible from behind |
| Sparks | Contact with walls or cars, and where |
| Boost | Who is boosting; teal ribbon at least 2 percent of screen height |
| Slipstream | Wind lines appear when in draft; a ring fills when the bonus is ready |
| Pickups | Type by shape, not colour alone (triangle, cube, ring), visible 150 m out |
| Hits | Who hit whom: teal ring on the hit car, a short shake and a phone haptic |

## 8. Interface

Race display: position top left (40 dp numerals), lap top right, speed and boost bar bottom right, minimap bottom left (optional on phones). Touch: steering on the left half, boost and gadget buttons 64 dp, every target at least 48 dp with 8 dp gaps, inside the safe area. Menus: cards over a live, blurred track.

It shares the launcher's condensed display face and warm orange but not its shapes: panels skew 12 degrees with hard corners where the launcher uses rounded pills, and teal belongs to the game alone.

## 9. Live versus pre rendered

Everything is live: race, replays, crash scenes, results. A pre rendered crash cannot show the player's car, colour or damage, and Godot's built in video format (Ogg Theora) costs about 1 to 1.5 MB a second at 1080p (est.): 30 to 45 MB for a 30 second film players skip. One later exception: a 20 second Blender Cycles attract film for the desktop launcher card, 720p, about 15 MB, never in the phone pack.

## 10. Pipeline and budgets

| Asset | Phone low | Phone high | Desktop high | Desktop ultra |
| --- | --- | --- | --- | --- |
| Car triangles | 15k | 30k | 80k | 150k |
| Car textures | 512 | 1024 | 2048 | 4096 |
| Track, triangles on screen | 150k | 300k | 1.2M | 3M |
| Prop triangles | 300 to 1.5k | 500 to 3k | 1k to 8k | same |
| Prop textures | 256 shared atlas | 512 atlas | 1024 | 2048 |

Pack targets: phone 200 MB or less (ETC2 or ASTC textures), desktop 600 MB or less. Sources, in order: made in Blender; generated (Higgsfield) then remodelled until no real shape is recognisable; CC0 libraries (Poly Haven, CC0 items on Poly Pizza). Licence rule: nothing ships without its CREDITS.md line (source, licence, date); no non commercial or unknown terms; generated models only once the generator's commercial terms are read.

## 11. Phone artifacts and their prevention

- **Shimmer:** mipmaps on everything, 4x anisotropic filtering, specular roughness limiter on paint and wet asphalt.
- **Grain** (the phone screenshot's asphalt): no fine noise in albedo; asphalt detail lives in a 512 detail map faded by distance; no screen space ambient occlusion or noisy effects on Compatibility.
- **Banding:** skies as baked gradients with dithering in the texture; grade lookup at 32 steps.
- **Darkness:** calibrate exposure per renderer with a grey card test scene; phone must match desktop within 5 percent brightness.
- **Shadow acne:** normal bias tuned per cascade; static scenery uses baked shadows only.
- **Texture crawl:** no sharpening; trilinear filtering; lines on road are geometry decals with soft edges, not 1 pixel textures.
- **Thin props** (fences, cables, poles): alpha to coverage with MSAA, minimum width of 2 pixels at 30 m, fade beyond.

## 12. Missing and risky, ranked

1. Ray tracing is unproven on Godot 4.8; the menu must not promise it.
2. The front page car resembles real cars; the generator's commercial terms are unread.
3. No frame rate measured on a G99 phone (T3.7).
4. Lightmap and reflection probe support in the 4.8 Compatibility renderer must be verified before phone tiers are final.
5. Texture formats force separate phone and desktop packs.
6. Three tracks and five cars is many weeks of art for one person.

**Questions for the owner**
1. Hide the ray tracing entry everywhere until it is proven? Recommended: yes, and offer "Enhanced reflections" meanwhile.
2. Phone default 60 frames with resolution lowering itself, or 30 with sharper picture? Recommended: 60, with 30 as a battery saver.
3. Phone download ceiling? Recommended: 200 MB for the first release.
