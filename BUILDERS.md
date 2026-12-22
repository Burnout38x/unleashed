# Builder map for Unleashed and the launcher

Read this first. It replaces exploring the tree. Written 2026-12-15; if a path is missing, `ls` and say so in your report.

## Roots
- C = `/Users/shadow/Documents/AI Code/anyplay/code/` (launcher in `C/launcher/`, shared tools in `C/tools/`)
- U = `C/games/unleashed/` (Godot project root, `DESIGN.md`, `CREDITS.md`, sources in `U/art_src/`, captures in `U/build-*/`)
- G = `U/games/unleashed/` (everything that ships in the game pack)
- Godot: `/Applications/Godot.app/Contents/MacOS/Godot`. Blender: `/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P script --`

## Check your work
- Named tests, one verdict line each: `U/tools/verify.sh race_test wiring_test` (`-w` first for tests that need a window; `car_gen_test:gen_wedge` passes a car).
- Everything headless: `Godot --headless --path U --script res://games/unleashed/tests/run_all.gd` (slow: only when asked).
- Launcher: from C, `BUILD_DIR="$PWD/build-<your-name>" tools/check.sh`, ends `CHECK ALL PASS`. Never run it while another run of it is going: they share the test library.

## Where things live in G
| Folder | What |
| --- | --- |
| `scripts/` | `car.gd` (physics, gearbox, `_build_model`), `track.gd` (loader), `input_setup.gd` |
| `race/` | `race.gd` (set up, config keys), `race_manager.gd` (laps, checkpoints, shortcuts), `race_feedback.gd`, `pause_menu.gd` |
| `ai/` | `driver.gd`, `field.gd`, `tuning.json` (difficulty pace) |
| `charge/`, `skills/`, `hover/`, `story/` | the Charge and Unleash meter, skills, hover cars, story missions |
| `roster/` | `cars.json` (sixteen cars: level, type, stats), `levels.json` |
| `cars/` | `car_look.gd` (looks, lights, badges), one `<id>.json` per look, `badges.json` |
| `models/<id>/`, `materials/car/` | car models by level of detail; shared paint, glass, lamp shaders |
| `tracks/<place>/` | `track.json` (line, checkpoints, shortcuts), `place.gd`, shaders, lighting. Places: `saltline`, `lowtide` |
| `render/` | `render_profile.gd`, `tiers/{low,medium,high,ultra}.json`, `rt/` |
| `audio/` | `audio.gd`, `manifest.json`, `engine_characters.json`, `sounds/`, `music/`, `ambience/` |
| `ui/`, `style/`, `settings/` | race display (`race_hud.gd`, `hud/`), menus (`ui/menus/`), tokens and widgets, settings `schema.gd` |
| `quality/` | the style checker and `allow.json` |
| `tests/` | one file per test; verdict line is `<NAME> PASS <n> checks` |

## One command pipelines (prefer these to hand work)
- Generated car to game ready, about two minutes: `U/art_src/cars/generated/tools/make_gen_car.sh <source_id> <look_id>` with hints in `generated/hints/<id>.json`.
- A place rebuilt from source: `sh U/art_src/tracks/<place>/rebuild.sh`.
- Sounds and songs: scripts in `U/art_src/audio/pass3/`. Launcher card: `U/art_src/card/make_card.sh`.

## Rules for every slice
- Touch only the files your brief names. If another file must change, report the exact lines.
- Never remove, loosen or skip a test to pass. If a check encodes a value you changed on purpose, report the line and the reason.
- No `class_name` and no autoloads in the game pack. No real brand names. Words on screen in sentence case.
- Install nothing, commit nothing, spend nothing. Downloads only where the brief allows, each credited in `U/CREDITS.md`.
- Every Blender build, bake or render goes through `U/tools/one_at_a_time.sh <command>`: it queues them (two at most on the whole Mac, when memory allows). `U/tools/verify.sh` queues tests the same way, four at once, so a wait is normal.
- One heavy process at a time (one Godot or one Blender). If `memory_pressure | tail -1` shows under 20% free, wait. Windows small and brief.
- Writing: no version numbers in prose; no dash between words where a comma or colon belongs.

## Known traps
- The phone renderer applies tone mapping inside the material pass: multiply blending darkens a whole rectangle; use alpha blended black. glTF flips texture V (`UV.y` is 1 minus metres).
- Track meshes are on render layer 13 and the driving surface on 11.
- Windowed tests can time out on a busy Mac: run them alone before calling a failure.

## Report (keep it under the word limit in your brief)
What changed per file; the verdict line of each test you ran; the two or three captures to open first with your honest view of them; what is still weak; lines other owners must add.
