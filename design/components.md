# Unleashed: components and logic

Lens: what the game is made of, how the parts talk during a race, and what must be designed in from the start for a Helio G99 phone. Sources read on 2026-12-14: `launcher/core/pack_loader.gd`, `launcher/kit/saves.gd`, `settings.gd`, `perf.gd`, `games/hello-cube/`, `launcher/project.godot`, `PLAN.md`, `DECISIONS.md`. Any number marked **(est.)** is an estimate to be measured; no number here was measured.

Platform facts that shape everything below:
- The launcher's project settings are the only ones in force. The physics engine, the physics tick rate, the input map, the audio bus layout and physics interpolation are all launcher settings. `launcher/project.godot` sets none of them, so the engine defaults apply. The game must set what it needs at runtime (`InputMap.add_action`, `Engine.physics_ticks_per_second`, `get_tree().physics_interpolation`, `AudioServer.add_bus`) and put everything back when it exits.
- Renderers in force: Forward+ on desktop and Compatibility on phones, from the launcher. PLAN.md's "Stack" line still says `mobile` on desktop; the launcher file says `forward_plus`. Trust the file and correct the plan.
- The game's own project has no `res://kit/`. Kit code exists only inside the launcher. See section 6 for how the game reaches it while it is being built.
- Data files should be plain JSON read by path, not custom resources. That avoids named classes and resource ids, which the pack contract does not carry reliably (an open gap in PLAN.md).

## 1. Components

| Component | What it does | Inputs | Outputs | Lives | Hardest part |
|---|---|---|---|---|---|
| Vehicle physics `car/car.gd` | Rigid body with four ray suspensions, a tyre grip model and arcade assists | DriveInput (throttle, brake, steer, handbrake, boost, item), car stats JSON | Body motion, wheel contact data, speed, slip | game, with the step function a C++ candidate for the kit | Feel that is forgiving at 250 km/h and stable at a 30 fps frame rate |
| Drift and boost `car/drift_boost.gd` | Starts a drift from handbrake plus steer, charges boost by drift angle and time, releases it in three levels | Slip angle, DriveInput | Boost force, charge level, signals for effects and sound | game | Drifts that are easy to hold but cannot be farmed on straights |
| Input `input/controls.gd` | Registers actions in code, reads keys, gamepad and touch, and produces one DriveInput a tick | Devices, remaps from game_settings | DriveInput | kit `kit/input_actions.gd` for registration, remapping and prompts; game for touch layout | Touch steering that feels fair; analog trigger curves |
| Camera `camera/chase_cam.gd` | Chase camera with spring lag, speed-based field of view, look back, hood view | Car transform and velocity | Camera3D | game | No jitter between 60 Hz physics and 30, 60 or 144 Hz display: needs physics interpolation |
| Track format and loading `track/track_loader.gd` | Loads the track scene and its `track.json`, warms up shaders, places spawns | Track id | Scene, TrackData dictionary | game | Shader compile stutter on Compatibility at first sight of each material |
| Checkpoints and laps `track/progress.gd` | Projects every car onto the centre line, counts laps, catches wrong way and shortcuts, finds the respawn point | Car positions, TrackData | Progress (lap, distance), positions order, respawn transform | game | Fast, cheat-proof progress with a windowed nearest-segment search, no physics areas |
| Race manager and modes `race/race_manager.gd`, `race/modes/*.gd` | Runs the race state machine; Circuit, Knockout and Time attack as small rule objects | Progress, timer, player choices | Race state, results, events | game | Knockout eliminations and ties at the line |
| Opponents `ai/driver_ai.gd` | Follows the racing line, picks a lane offset to overtake or block, brakes from a speed profile, makes scheduled mistakes, uses items | TrackData speed profile, nearby cars, ai_tuning JSON, difficulty | DriveInput (the same as the player's) | game | Racing that is close without visible rubber banding; far cars run cheaply |
| Pickups `items/items.gd` | Item boxes, a roulette weighted by race position, item effects (projectile, trap, self boost, area pulse), all original | Box touches, position | Item effects, events | game | Balance; projectiles as shape casts, never rigid bodies |
| Collisions and damage `damage/car_damage.gd` on `kit/physics/damage.gd` | Turns contact impulses into zone damage, blends dent shapes, detaches parts | Contact impulses from `_integrate_forces` | Zone health, detached parts, crash events | kit core, game tuning | Stable impulse reading; a hard cap on loose bodies |
| Crash camera and scenes `camera/crash_cam.gd` | On a big crash: slow motion, a camera orbiting the impact, up to three short cuts, then respawn | Crash event (impulse, point, car) | Camera, `Engine.time_scale`, audio pitch | game, with time scale guard in kit | Not annoying: rate limited, skippable, off switch |
| Effects `fx/` | Tyre smoke, sparks, boost flame, speed lines, skid marks, debris | Car and damage events | Particles, decals | game | Particle counts per tier; skid marks as one pooled ribbon mesh |
| Sound and music `audio/` | Layered engine loops pitched by revs, tyre squeal, impacts, items, music with a race layer | Car state, events | Audio | game; bus setup helper in kit | Engine voices on a phone: only the nearest four play |
| Race display `ui/hud.gd` | Position, lap, time, speed, boost, item slot, mini map, damage, wrong way | Race and car state | Control nodes | game | Draw calls: one atlas, few nodes, mini map as one Line2D |
| Menus `ui/menus/` | Title, mode, track, car, difficulty, pause, results, settings | Player | Choices, saved settings | game, using the launcher's fonts and theme from the kit | Full control by touch, gamepad and keys |
| Graphics settings `settings/graphics.gd` | The game's own tier, resolution, shadows, effects, draw distance, frame cap | `kit/game_settings.gd`, detected tier | Environment, viewport and LOD settings applied | game menu; storage in kit | Applying live without reloading the track |
| Haptics `kit/haptics.gd` | One call per effect: gamepad rumble, phone vibration, intensity scale | Events, the launcher's `vibration` setting | `Input.start_joy_vibration`, `Input.vibrate_handheld` | kit | Adaptive trigger resistance is not in Godot (see section 10) |
| Saves and progression `progress/profile.gd` | Unlocks, best times, settings snapshot, ghosts | Results | `Saves.save()` calls | game on the kit | Staying far under 256 KB with JSON |
| Performance tiers `kit/perf_tier.gd` | Detects device class on first run, proposes a tier, watches frame time and suggests dropping a tier | Renderer, GPU name, screen, measured frames | Tier name | kit | A trustworthy first guess on unknown Android phones |
| Ghost for Time attack `ghost/ghost.gd` on `kit/track_recorder.gd` | Records the best lap at 10 Hz, plays it back as a see-through car | Car transform | Packed bytes, ghost node | kit encoder, game player | Small size: quantised positions and rotations |
| Session guard `kit/session_guard.gd` | Snapshots global engine state on entry and restores it on exit | None | Restored state | kit | Missing from the plan; needed before the launcher can return to the library |
| Test harness `tests/` | Headless simulation runs, bots driving laps, budget checks | Scripts | Pass or fail lines | game, runner pattern from `launcher/tests` | Deterministic enough to assert on |

## 2. The race loop

Each physics tick (60 Hz on every tier; the game sets it on entry):
1. `controls.gd` samples devices into the player's DriveInput; each `driver_ai.gd` writes its DriveInput (near cars every tick; far cars every fourth tick).
2. Each near car steps: ray suspension, tyre forces, drift and boost, assists. Far cars run "rail mode": kinematic along the racing line at their profile speed.
3. The physics engine solves contacts; `_integrate_forces` passes contact impulses to `car_damage.gd`.
4. `progress.gd` updates each car's distance, lap and order.
5. `race_manager.gd` checks lap ends, eliminations and the finish; items move their shape casts.
6. Events (crash, boost, pickup, lap) go out on one game event bus.

Each frame:
1. Camera follows the interpolated car transform.
2. Effects, sound and haptics react to the events of this frame.
3. The display updates text only when a value changes.
4. `perf_tier.gd` adds the frame time to its rolling window.

Race states:
`MENU -> LOADING (track, shaders warmed, cars pooled) -> INTRO (fly-over, skippable) -> GRID -> COUNTDOWN -> RACING`
`RACING <-> PAUSED`; `RACING -> CRASH_SCENE -> RESPAWN -> RACING` (player only; others respawn without cameras)
`RACING -> ELIMINATED` (Knockout, last place at each lap end) `-> SPECTATE -> RESULTS`
`RACING -> FINISHING (player crossed; others finish or time out after 20 s) -> RESULTS -> RESTART | NEXT | MENU`
Leaving any state to the launcher runs `session_guard.restore()`.

## 3. Data formats

**Track.** Authored in Blender, exported as glTF to `tracks/<id>/track.glb`. Naming rules: collision meshes use Godot's `-colonly` suffix; surface type in the material name (`road_`, `grass_`, `gravel_`); empties named `spawn_00..11`, `box_00..`, `cam_00..`; the centre line is one mesh edge loop named `line_centre`, with an optional `line_race`. glTF does not carry curves, so an import script in the game's editor project reads the empties and edge loops and writes `tracks/<id>/track.json`: `{v, length_m, centre: [[x,y,z,width]...], race: [...], speed_kmh: [...], spawns, boxes, cams, shortcuts}`. The speed profile is computed from curvature at import. The game reads only `track.glb` (imported scene) and `track.json`. Lighting is baked on phones (`LightmapGI`) per tier.

**Car stats** `cars/<id>.json`: mass, centre of mass, wheel positions, spring and damper, rest length, grip curve points, drift grip, top speed, torque curve, boost force, breakable parts list with health, dent shape names.

**Opponent tuning** `ai/tuning.json`, per difficulty: line skill (0 to 1), braking margin, overtake aggression, block chance, mistake rate per lap, item use delay, catch-up limit (Rookie +8%, Pro +4%, Legend 0% top speed, all (est.)).

**Save slot** `profile` (JSON through `kit/saves.gd`): version, unlocked cars and tracks (id lists), best times per track, mode and difficulty (3 x 3 x 8 tracks = 72 numbers), cups won, currency, chosen car colours, stats counters, last selections. About 6 KB of JSON before zstd, about 2 KB after **(est.)**. Ghosts go in their own slots, `ghost-<track>`: 10 Hz, 12 bytes a sample, a 2 minute lap is about 14 KB raw, under 20 KB as base64 JSON **(est.)**. Eight tracks use 9 of the 32 slots and about 170 KB of the 2 MB game budget. Every slot stays under a tenth of the 256 KB budget.

## 4. Vehicle physics choice

| | Built in VehicleBody3D | Rigid body with four ray suspensions (custom) | Fully kinematic arcade |
|---|---|---|---|
| Feel | Simulation-leaning; arcade drift needs fighting the wheel model | Any feel we write; assists are just forces | Any feel, but contact feels fake |
| Control | Limited: friction slip, no own tyre curve | Full | Full |
| Phone cost per car | Low (native wheel code) | Medium: four engine raycasts plus GDScript math, about 0.15 to 0.3 ms per tick on G99 **(est.)** | Lowest |
| 8 to 12 cars | Fine | Fine with far cars on rails; measure | Fine |
| Crashes, damage, items | Real contacts | Real contacts and impulses for the damage kit | Hand-written responses; crashes need a switch to rigid bodies anyway |

**Pick: rigid body with four ray suspensions**, using RayCast3D nodes (the engine updates them natively; script only reads them) and a custom tyre model. It gives arcade control and the real contact impulses that physics-driven damage needs, and it is the same code for player and opponents. The step function is the first candidate to move into a C++ kit module if measurement says so.
**Prove first (G1 spike):** one car on a grey track, tuned by James; then a headless benchmark of 12 cars on the G99 with `--perf`. Pass: car steps under 4 ms a frame on the phone at 30 fps (two ticks) **(est. budget)**. Also print `ProjectSettings.get_setting("physics/3d/physics_engine")` in the launcher to learn which engine is actually in force; the plan's choice should be Jolt if it is available.

## 5. Performance budgets

All numbers **(est.)**, to be measured in G1 and G12 with `kit/perf.gd`. Reasoning: the Mali-G57 MC2 is a two-core GPU at the low end of 2022 to 2024 phones, Compatibility renderer draw calls are expensive on its driver, and phones throttle after minutes, so the budget is for the 15th minute, not the first.

| | Phone low (G99, 30 fps) | Phone high (60 fps) | Desktop (60+ fps) |
|---|---|---|---|
| Draw calls | 120 | 200 | 1,500 |
| Triangles on screen | 150 k | 350 k | 3 M |
| Texture memory | 150 MB (ASTC/ETC2) | 250 MB | 1 GB |
| Active physics bodies | 6 cars + 6 loose parts | 8 cars + 12 parts | 12 cars + 48 parts |
| Opponents | 5 | 7 | 11 |
| Particles | 300 CPU | 800 | 5,000 GPU |
| Frame (ms) | 33.3: physics 6, AI and race 3, effects and audio 2, render submit 8, slack 14 | 16.7: 4 / 2 / 1.5 / 5 / 4 | 16.7: 3 / 1.5 / 1 / 4, GPU separate |

Designed in from the start, or it will not fit on a G99: baked light and no real-time shadows except the player car's blob or a single small shadow map; one material atlas per track zone so draw calls stay low; LOD meshes and visibility ranges on every prop; far opponents on rails; dent shapes as blend shapes, not mesh edits; a loose-part pool with a hard cap; a shader warm-up during LOADING; 0.75 render scale by default on large phone screens (already in `settings.gd`).

## 6. Kit versus game

Goes in `res://kit/` (every game gets it free): `game_settings.gd` (in progress), `input_actions.gd` (register actions from a dictionary, remap, save, neutral prompts), `haptics.gd`, `session_guard.gd`, `perf_tier.gd`, `audio_buses.gd`, `track_recorder.gd` (quantised transform recorder), `physics/damage.gd` (impulse to zone damage, blend shape driver, part detach), `physics/debris_pool.gd`, `testing/sim_runner.gd` (headless frame stepping with pass lines). Later in `physics/`: active ragdoll (joints driven toward animation poses with balance), the character half of the physics kit, after car damage ships.
Stays in the game: car tuning, drift and boost, tracks, AI, items, modes, display, menus, effects, music.
**How the game sees the kit while building:** a tool step links `code/launcher/kit` into `code/games/unleashed/kit` and the export preset excludes `kit/*`. Game code uses `preload("res://kit/...")`, which resolves to the launcher's copy at runtime. `check.sh` already fails any pack carrying files outside its folder, so a leak is caught.
**Native C++, only after measurement:** the car step (suspension and tyre math for 12 cars), the AI line search, and the active ragdoll solver. None before G1 numbers exist.

## 7. Build order

| Slice | Playable result | Depends on | Owns files |
|---|---|---|---|
| G0 Contract proof | Empty Unleashed pack loads, input works from code, kit link works, state restored | none | `main.*`, `input/`, kit link tool, `kit/session_guard.gd`, `kit/input_actions.gd` |
| G1 Driving feel | One car, grey track, chase camera; 12-car benchmark | G0 | `car/car.gd`, `camera/chase_cam.gd`, `cars/*.json`, `tracks/grey/` |
| G2 Drift and boost | Drift, charge, boost with simple effects | G1 | `car/drift_boost.gd`, `fx/boost*` |
| G3 Race rules | Laps, positions, countdown, results, all three modes | G1 | `track/`, `race/`, `ui/hud.gd` |
| G4 Opponents | Race against five to eleven cars at three difficulties | G3 | `ai/` |
| G5 Pickups | Item boxes and items | G3 | `items/` |
| G6 Crashes | Damage, parts, crash camera | G1, K1 | `damage/`, `camera/crash_cam.gd`, `kit/physics/` |
| G7 First track and cars | Finished track, three cars, credits | G1 format | `tracks/<id>/`, `art_src/`, `CREDITS.md` |
| G8 Menus and settings | Full flow, graphics settings, profile save | G3 | `ui/menus/`, `settings/`, `progress/` |
| G9 Haptics and triggers | Rumble, phone vibration, trigger curves | G0 | `kit/haptics.gd`, `input/triggers.gd` |
| G10 Sound and music | Engine, effects, music | G2 | `audio/`, `kit/audio_buses.gd` |
| G11 Lighting tiers | Baked phone lighting, desktop real-time lighting | G7 | `tracks/<id>/lighting`, `settings/graphics.gd` env part |
| G12 Speed pass and ghost | Budgets met, Time attack ghost, James's play test | all | `ghost/`, `kit/track_recorder.gd`, `kit/perf_tier.gd` |

Parallel after G1: G2, G3, G6 (with K1), G7, G9 and G10's sound sourcing. After G3: G4, G5 and G8 in parallel. Shared touch points are one file each, owned by one slice: `main.gd` (G0), the event bus `race/events.gd` (G3), `cars/*.json` schema (G1). Others add keys only through a reviewed change.

## 8. Tests

| System | Automated (headless where possible) | Only a human judges |
|---|---|---|
| Pack and kit | `check.sh` exports, loads, refuses kit files in the pack; session guard restores time scale, tick rate, input map | none |
| Car physics | Bot holds full throttle: top speed within 3% of stats; car settles at rest within 2 s; no NaN over 10,000 ticks | Feel, drift, grip |
| Drift and boost | Scripted drift reaches charge level 2 within set time; straight-line wiggle earns no charge | Reward timing |
| Progress and laps | Bot laps count right; reversing across the line never adds a lap; a shortcut gate is refused | none |
| Modes | Knockout removes last place each lap; Time attack has no opponents | Tension |
| AI | Twelve bots finish ten laps with no car stuck over 5 s; Legend lap times within 2% of the reference lap, Rookie slower | Fair, fun, believable mistakes |
| Items | Each item applies its effect in a test scene; roulette weights match position | Balance |
| Damage | Known impulse gives known zone damage; loose parts never exceed the tier cap | Look of crashes |
| Crash camera | Time scale returns to 1.0 after every crash scene and on exit | Is it exciting or annoying |
| Saves | Profile and ghost round trip; sizes under 25 KB a slot | none |
| Settings | Each graphics key applies and persists through `game_settings.gd` | Looks right per tier |
| Performance | `--perf` lines on G99 for 15 minutes: worst 1% under 40 ms, draws under budget | Smoothness felt |
| Haptics, touch | Calls made with the right strength (logged) | Feel on James's controller and phone |

## 9. Missing or risky, ranked

1. **Global engine state leaks out of the game** (input map, time scale, tick rate, buses, interpolation). Not in the plan. Proof: G0 test that enters and leaves the game and compares a snapshot.
2. **Twelve GDScript cars on a G99.** Proof: the G1 benchmark before any art.
3. **Shader compile stutter on Compatibility** the first time each material is seen. Proof: count first-frame hitches on the phone with and without a warm-up pass during LOADING.
4. **The game project cannot see the kit.** Proof: the kit link in G0 and a pack check.
5. **Which physics engine the launcher runs** is unset and unknown. Proof: print it; pin it in `launcher/project.godot`.
6. **Adaptive trigger resistance** (PlayStation controller) is not exposed by Godot, as far as I know; trigger dead zone and curve are. Proof: read the input docs for this Godot release; try `Input` on James's controller.
7. **Per-platform packs**: lightmaps and textures compress differently on phones. Proof: export the grey track for Android and load it on the phone.
8. **Touch steering quality.** Proof: two schemes (tilt, on-screen pedals with steer buttons) tested by James in G1.

## 10. Questions for James

1. **Does "adjustable trigger sensitivity" mean how far you press before the car reacts, or the controller pushing back against your finger?** Recommended: the first now (it works on every controller); the push-back needs native code in the launcher and is a later spike.
2. **How many cars in a race on your phone?** Recommended: 6 on phones and 12 on PC and Mac, with the same tracks; races are tuned for both.
3. **Should crashes cost you more than time?** Recommended: damage is mostly visual with a mild handling effect, a full repair on respawn, and a "realistic damage" switch off by default.
