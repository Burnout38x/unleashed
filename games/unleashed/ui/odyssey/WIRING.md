# Odyssey wiring (slice S19)

Everything here is the exact text the owners of `ui/menus/` and `race/` add. Nothing in this folder edits their files.

## ui/menus/menu_app.gd

In `SCREENS`, after the `"story"` line:

```gdscript
	"odyssey": "res://games/unleashed/ui/odyssey/odyssey_screen.gd",
```

`app.open("odyssey")` then works. Optional arguments: `{"car": "meridian"}` shows that car first; `{"car": "meridian", "just_earned": "meridian"}` opens on the earned state with the "Just earned" label and the reward sound.

## ui/menus/screens/main_menu.gd

The banner. It shows only in the last 7 days before a window, during a window and during an Encore the player can use; otherwise it hides itself (`visible = false`, no gap). Because it hides, also add the Odyssey tile below so the screen can always be reached.

1. Under the other `const` lines:

```gdscript
const OdysseyBanner := preload("res://games/unleashed/ui/odyssey/odyssey_banner.gd")
```

2. A member next to `_list_box`: `var _odyssey: Button`

3. In `build()`, directly after `_split.add_child(_list_box)` and before `var list := make_list(...)`:

```gdscript
	_odyssey = OdysseyBanner.new()
	_odyssey.app = app
	_list_box.add_child(_odyssey)
```

4. In `refresh()` (runs when Home is shown again): `if _odyssey != null: _odyssey.refresh()`

5. In `relayout()`: `if _odyssey != null: _odyssey.set_dense(short)`

The banner opens the screen itself (`app.open("odyssey")`), is 72 dp tall (56 on a short screen), and re-reads the calendar every 5 seconds.

Add the tile (recommended, always shown) to `ENTRIES`: `["odyssey", "Odyssey", "Five trials, one car", "Earn an Odyssey car in the window that opens every four weeks.", "odyssey"]`; `_choose` already opens any id with `app.call("open", id)`.

## race/ (whoever connects `action_requested`)

Starting a trial is one function: `start_trial(car_id, trial_id)` on the screen. It asks the menu app for

```gdscript
app.request("odyssey_trial", config)     # menu_app emits action_requested("odyssey_trial", config)
```

`config` (from `calendar/odyssey_view.gd` `race_config`):

| key | meaning |
| --- | --- |
| `source` | `"odyssey"` |
| `car` | the Odyssey car this trial earns (`"meridian"`, `"zenith"`) |
| `trial_id`, `trial_index` | `"meridian_3"`, 3 (1 to 5) |
| `title` | the trial's name |
| `goal` | the whole goal dictionary from `calendar/data/trials.json` (`mode`, `cap`, `difficulty`, `place` or `max_place` or `medal`, `min_takedowns`, `last_at_end_of_lap`, `min_slipstream_cells`, `vs_current_rival`, `variant_needs`, `loaner`) |
| `mode`, `cap`, `difficulty`, `loaner` | copies of the goal's, `""` when absent. `loaner` is the car the player drives (trial 5) |
| `window_number`, `variant_seed` | pick the track variant with `Cal.variant_index(window_number, trial_index - 1, variant_count)` |
| `encore` | true when driven in an Encore |

Where the lead connects it:

```gdscript
# in the node that owns the menu app
app.action_requested.connect(func(what: String, data: Dictionary) -> void:
	if what == "odyssey_trial":
		start_odyssey_race(data))          # race slice: build the race from data.goal, loaner and variant
```

When that race ends and the goal is met (never on a loss or a quit):

```gdscript
var res: Dictionary = Data.economy().complete_odyssey_trial(config.car, config.trial_id)   # pays once, grants on the fifth
# then back to the menus:
app.open("odyssey", {"car": config.car, "just_earned": config.car if res.granted_now else ""})
```

`complete_odyssey_trial` already applies the window and Encore rules and the clock rules, so a trial driven after a window closed is refused (`res.reason == "closed"`).

The screen also emits `trial_requested(config)` for anything that prefers a signal to the app request.

## Pack and tests

- Nothing to add to the pack list: all new files are under `calendar/` and `ui/odyssey/`.
- `ui/odyssey/capture.gd` is a window tool (not a test): `godot --path U --script res://games/unleashed/ui/odyssey/capture.gd` writes `U/build-odyssey/` and prints `ODYSSEY CAPTURE PASS n checks`. It hosts the screen by hand until `"odyssey"` is in `SCREENS`.
