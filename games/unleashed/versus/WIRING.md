# Wiring for the lead (S22 versus and local)

Everything below is one line to a few lines in files outside the S22 folders. Until applied,
the screens open through `ui/versus/screen_host.gd` (works without registration), a race starts from
the config, and only the items marked "needs this" do not take effect.

## 1. Menus: register the three screens (`ui/menus/menu_app.gd`, in `SCREENS`)
```
	"versus": "res://games/unleashed/ui/versus/versus_hub.gd",
	"versus_setup": "res://games/unleashed/ui/versus/versus_screen.gd",
	"local": "res://games/unleashed/ui/versus/local_screen.gd",
```

## 2. Main menu entry (`ui/menus/screens/main_menu.gd`, in `ENTRIES`, after "quick_race")
```
	["versus", "Versus", "Computer drivers, split screen, online soon", "Set up a race against computer drivers, play split screen with friends on one screen, and see online marked as coming soon.", "versus"],
```
`_choose` already opens any id with `app.call("open", id)`. The hub has the Versus race, Local play and
an Online tile that says "Coming soon" and does nothing. (Section 9 lists Versus, Local and Online as separate
main menu tiles: if you prefer that, add "versus_setup" and "local" as entries and an inert "online" tile; the
screens work from either place.)

## 3. Gadgets off needs this (`race/race_manager.gd` line 217)
```
	gadgets_enabled = mode != TIME_ATTACK and bool(config.get("gadgets", true))
```
(versus and local configs carry `"gadgets": true|false`.)

## 4. Balanced needs this (`race/event_rules.gd`, `stats_for`)
The Epic band mapping there lands five cars (Skiff, Mantis, Halo, Meridian, Zenith) 2.8 to 3.1% off the Epic
benchmark lap. `versus/balanced.gd` trims every car onto it (all 16 within 0.04%; tests/versus_test.gd checks
0.5%). Add near the top `const Balanced := preload("res://games/unleashed/versus/balanced.gd")` and replace
everything after `if str(rules.get("fairness", "")) != "balanced": return stats` with:
```
	return Balanced.stats_for(car_id, stats)
```
After any change to `roster/cars.json` or `roster/levels.json`, run
`godot --headless --path U --script res://games/unleashed/versus/bake_balanced.gd` (versus_test fails on a stale table).
A hover car's grip and brake may rise to the wheeled Epic top under Balanced (the benchmark lap has no water lanes).

## 5. Pay needs this (`main.gd`, `start_race`, after `add_child(race)`)
Nothing pays versus or local races yet. Once per race, when the results come up:
```
	if str(config.get("event_type", "")) in ["versus", "local"] and race.get("manager") != null:
		race.get("manager").connect("results_ready", func(r: Dictionary) -> void:
				(load("res://games/unleashed/versus/pay.gd") as Script).call("settle", Data.economy(), config, r))
```
Versus My garage (not Balanced): half pay plus mastery; Showroom, Balanced: nothing; local: nothing, host mastery.
The unlock tracker and feats should count a race only when `Pay.counts_feats(config)` is true (the same file).

## 6. Catch up handicap needs this (`race/race.gd`, `_build`, after the manager is set up)
Local configs carry `"catch_up": "off" | "light" | "strong"`. After `manager.call("setup", ...)`:
```
	if str(config.get("catch_up", "off")) != "off":
		var catch_up: Node = (load("res://games/unleashed/local/catch_up.gd") as Script).new()
		catch_up.set("manager", manager)
		catch_up.set("mode", str(config["catch_up"]))
		_pausable(catch_up)
```

## 7. Menu input that knows the device (`ui/menus/menu_input.gd` or `menu_app.gd`)
The join screen already keeps guests' gamepad and key events away from the menu while it is open
(`ui/versus/local_screen.gd`, `handle_event`). For the rest of the menus during local play: drop events
whose `device` is not the host's (`Join.host_device()`, "pad:<n>" is `event.device == n`).

## 8. Not wired by S22
- Touch as a local player (tablet owner plays by touch, a second player on a gamepad): the join screen takes
  gamepads and the two keyboard sets only.
- The track list in Versus is every track in `tracks/`; "raced once in career or story" unlocking is not applied.
