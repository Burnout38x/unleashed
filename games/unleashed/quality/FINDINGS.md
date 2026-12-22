# Style gate findings against existing work (S24, 2026-12-14)

Source: `tests/style_check.gd` in report mode (every line with file, node, rule and detail: `build/style/style_report.txt`, rewritten on each run) and the review captures (`build/review/contact_sheet_forward.png`). Menu screens are checked at three shapes, so one cause can show as many lines. S24 edited none of these files; each owner makes the change and reruns the test. When an owner is clean, the lead adds its folders to `quality/gate.json` `strict_paths`, and at the end sets `strict_everywhere` to true.

Adopting the style in a screen (by path, no class names):

    const Style := preload("res://games/unleashed/style/style.gd")
    Style.adopt(root)                 # the Theme: every Label, Button, Slider, panel under root is on style
    Style.fit_dp(root, px_per_dp)     # scale to dp and draw text sharp at that scale
    box.add_child(Style.text("Saltline Causeway", "headline"))
    box.add_child(Style.button("Start race", "primary", "play", true))

## S9 Menus and settings (about 1,800 lines)

1. Fonts: every menu label draws with system fonts (Helvetica Neue, Open Sans SemiBold; `ui/menus/look.gd` line 79 builds a SystemFont list and uses `variation_embolden` faux bold). Replace `Look.bold()`, `Look.wordmark()`, `Look.label()` with `Style.text(text, role)`; buttons take their font from the Theme. Rule font.face.
2. Sizes 13, 15, 18, 19, 21, 24, 26, 32, 34, 61, 85, 129 are in use (`Look.TEXT_ITEM` 21, `TEXT_TITLE` 34, literal overrides in every screen). Map: 13 to 12 or 14; 18, 19 to 17; 21, 24 to 22; 26, 32 to 30; 34 and up to 44. Rule font.size.
3. Colours: `look.gd` EMBER (1.0, 0.45, 0.10), TEAL (0.10, 0.89, 0.82), NIGHT, PANEL and alpha variants are not tokens; pressed buttons are teal, focus borders ember or teal. Point Look's constants at `style/tokens.gd` and use the theme's button looks (focus = white 2 dp ring; pressed = same hue deeper). Rule colour.token.
4. Buttons: `Look.style_button` becomes `Style.button(text, kind)`; one primary (ember) per screen. Today the focused tile is ember with a teal ring, so focus and the primary action look alike.
5. Text: "Grey test track" is shown in Quick race and Time attack (`ui/menus/game_data.gd` line 21). Key hints in `menu_app.gd` lines 441 to 443 are padded with runs of spaces; lay them out as separate labels 24 dp apart with key icons. `settings_screen.gd` line 139 starts a shown string with a space. `title_screen.gd` types "UNLEASHED": write "Unleashed" in the display role. Rules text.placeholder, text.spacing, text.case.
6. `sandbox/sandbox.gd` line 94 runs the control help together with triple spaces; use rows.
7. Phone portrait screens pass the 48 dp rule; wide screens put content in a narrow column with large empty space (`menu_*_wide_forward.png`). Use a 12 column grid inside the 48 dp margins.

## S3 Race rules and modes (87 lines)

1. `ui/race_hud.gd`, `scripts/hud.gd`, `ui/results.gd` draw with the engine's default font at 13, 16, 20, 24 and 56. Use `Style.number(value, role)` for place, lap and time (tabular figures), `Style.text` for the rest.
2. Colours 1.0/0.55/0.15, 0.3/0.95/0.9, 1.0/0.25/0.2 (red), 1.0/0.8/0.25, 0.8/0.5/0.25 and black scrims: HUD uses EMBER, TEAL, WHITE only (no red); results medals may use the level gold token; scrims `T.SCRIM`.
3. Typed capitals: "WRONG WAY", "WRECKED", "FINISHED", "ELIMINATED", "PAUSED", "READY", "CHARGE", "BOT DRIVING", "MARKED: ION LANCE", "DNF"; world signs "START / FINISH" and "JUMP" in `scripts/track.gd` must also be set in the game's fonts.
4. Standings rows are strings like " 1  Vex •" (leading spaces, bullet character); `race_hud.gd` lines 383 to 391 pad "  OUT", "  FIN", " [BOT]". Lay out as columns.
5. `race/event_rules.gd` line 65 currently fails to parse ("Cannot infer the type of want"), which breaks loading `race.gd` from the menus.

## S8 Economy, progression and admin (6 lines)

`admin/admin_panel.gd` lines 149 and 193 "Grant Embers (test only)" / "(test)": say "(admin)". Size 36 and Color(0, 0, 0, 0.85): use 30 or 44 and `T.SCRIM`. "Reset Rival grudges" Title Case; `economy/economy.gd` line 435 "needs Rank %s first": lower-case "rank".

## S10 Hands (6 lines)

`scripts/touch_controls.gd` lines 22 to 26: "BRAKE", "DRIFT", "BOOST", "RESET", "GFX" typed in capitals at size 26. Use set icons (boost, charge, restart, settings; ask S24 for a brake icon) with an overline label, sizes 22 or 30.

## S13 Places (18 lines)

1. No CREDITS.md line for `tracks/saltline/track.glb`, `track_low.glb` and the 16 files in `tracks/saltline/textures/`. Rule credits.missing.
2. Captures `track_saltline_cam01_*`: the "PELLUM MOTOR OIL" billboard is lettered in a face that is neither Inter nor Barlow Condensed; regenerate `textures/signs.png` from `style/fonts/`.

## S12 Cars (6 lines)

`models/car.glb` (prototype) and `models/blade/*` have no CREDITS.md line.

## S14 Rendering tiers (11 lines)

`spikes/raytrace/shots/*.png` (including `debug_1.png`, `_repeat_tmp.png`) ship inside the pack without credits. Move them to `build/` or exclude `spikes/` from release.

## S18 Skills (8 lines)

`ui/skill_slot.gd`: seven non-token colours (1.0/0.48/0.1, 0.1/0.9/0.82, greys); use EMBER, TEAL, SURFACE_3, SCRIM. `skills/skill_defs.gd`: shown strings joined with spaces at the edges.

## S2, S17, S0 (small)

- S2 (7): `ui/charge_meter.gd` and the charge demo use near-token ember and teal; use `T.EMBER`, `T.TEAL`.
- S17 (2): `hover/hover_demo.gd` line 115 "HOVER (Skiff)", "WHEELS (Blade)" typed in capitals.
- S0 (1): `core/data.gd` line 35 shows "JSON"; fine if it is only logged.

## Lead and release

- Exclude `quality/` and `tests/` from release packs (S8 `tests/release_check.gd`).
- Section 7A also places a material library (`style/materials/`) and the interface sound family in `style/`; not built in this pass.
- The gate cannot measure motion timing, laid-out overlap or sign spelling: those stay with `quality/CHECKLIST.md` and the critic.
