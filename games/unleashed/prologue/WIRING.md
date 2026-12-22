# Wiring for the opening, "The borrowed night" (prologue/)

Everything below is for the lead. Until these lines are in, the whole opening runs from one scene:
`res://games/unleashed/prologue/prologue.tscn` (add `-- --replay` to start from the top), and it hands over to
chapter 1, mission 1 itself. Tested by `tests/prologue_test.gd`.

## main.gd
1. Constants, after `const PauseMenu ...`:
   ```gdscript
   const PROLOGUE := "res://games/unleashed/prologue/prologue.gd"
   const PrologueProgress := preload("res://games/unleashed/prologue/progress.gd")
   ```
2. In `_ready()`, replace `menu.call("open", "title")` and `_music("menu")` with:
   ```gdscript
   menu.call("open", "title")
   if ResourceLoader.exists(PROLOGUE) and not PrologueProgress.new().done():
       start_prologue(false)
   else:
       _music("menu")
   ```
3. In `_on_menu_request`, add: `"prologue": start_prologue(bool(data.get("replay", true)))`
4. New functions:
   ```gdscript
   ## The opening (first launch, or a replay from Story). It ends in mission 1's race.
   func start_prologue(replay: bool) -> void:
       _stop_playing()
       _music("off")
       var p: Node = (load(PROLOGUE) as Script).new()
       p.name = "Prologue"
       p.set("options", {"audio": audio, "replay": replay})
       add_child(p)
       p.connect("finished", _on_prologue_finished)
       p.connect("beat_started", func(_id: String) -> void:
           var r: Variant = p.get("race")
           GraphicsApply.set_scene(r if r is Node and is_instance_valid(r) else p)
           Settings.apply())
       _show_scene(p, "prologue")


   func _on_prologue_finished(handover: Dictionary) -> void:
       var cfg: Dictionary = handover.get("config", {})
       if cfg.is_empty():
           back_to_menu()
           return
       start_race(cfg)   # event_type "story": leaving it opens the story's result page as today
   ```
   `_stop_playing()` already frees `playing`, so it frees the prologue too. `back_to_menu()` needs no change.

## ui/story/story_screen.gd (the Story screen; reached from ui/menus/)
In `_page_ladder()`, after the chapter cards loop (`for n: int in story.call("chapter_ids"): ...`), add a replay row:
```gdscript
	var again := Style.list_row("The borrowed night", "Replay the opening", "", "play", true)
	again.name = "Prologue"
	again.pressed.connect(func() -> void: request("prologue", {"replay": true}))
	chapters_box.add_child(again)
```
(`request` is the screen's way to ask the menus for something, as `_start` does for "race".)

## garage/ and ui/menus/screens/garage.gd ("Driven once")
The borrowed car stays locked and earns nothing. In `ui/menus/screens/garage.gd` `_fill_list()`, the tile line becomes:
```gdscript
		var state := GarageData.state_of(car)
		if not bool(car["owned"]) and PrologueProgress.driven_once(id):
			state = "Driven once"
		var tile := make_tile(str(car["name"]), "%s · %s" % [String(car["level"]).capitalize(), state],
```
with `const PrologueProgress := preload("res://games/unleashed/prologue/progress.gd")` at the top.

## Save defaults (progress/profile.gd)
1. In `fresh()`, add: `"prologue": {"done": false, "beat": "", "car": "", "place": 0, "wrecks": 0, "skipped": false, "driven": []},`
2. In `_sanitize_v3`: `out["prologue"]["driven"] = _strings(out["prologue"]["driven"])`
3. A profile saved before this (no "prologue" key) that has played (`stats.races > 0` or any story stars) should load with
   `done: true`, so existing players are not sent through the opening; a fresh profile keeps `done: false`.
Once `fresh()` has the key, prologue/progress.gd uses the profile by itself (it checks `Profile.fresh().has("prologue")`)
and stops writing `user://unleashed_prologue.json`. No code change in prologue/ is needed.

## race/race_feedback.gd (full detail in the opening's close shots)
The opening's grid and finish shots film opponents from their own camera; feedback picks detail from the race's
cameras every 0.25 s and would lower them. Until this is in, `prologue/scene_run.gd` holds feedback's next pick off
(`_look_left`) while a shot plays. Add, and the opening uses it by itself:
```gdscript
var _looks_held := false
## Holds the near/far detail picks (a scene's own camera is filming; it sets "camera" on the cars it shows).
func hold_looks(on: bool) -> void:
	_looks_held = on
```
and at the top of `update_looks()`: `if _looks_held: return`

## A visible driver (hook for the coming slice)
Every scene of the opening calls `options["driver_hook"]` (a Callable, if given to the prologue) once before its
first shot: `driver_hook.call(scene_id, cars)`, where `cars` is {id: car node} (the garage's stand cars, "blade" and
"vex", or the race's cars by slot id). Pass it from main.gd's `start_prologue` options; nothing else changes.

## race/
- No change needed. The opening calls the race's `_set_ui_hidden(on)` to hide the displays while its own camera films the
  grid and the line; if you would rather that were public, rename it `set_ui_hidden` and change the two calls in
  `prologue/prologue.gd`.
- Pay: nothing pays race places yet. When race pay is wired, skip results with `event_type == "prologue"` (the borrowed
  car earns no coins, Embers or mastery; its slot is a loaner, so mastery is already 0).

## story/
No change. Facts checked against `story/chapters.json`, `drivers.json`, `missions/c1_m1.json` and `radio/c1.json`:
- The garage's voice is a new character, Hale (the night lead), not Marrow: Marrow is a seat holder (Gadget user, boss of
  chapter 2) and cannot be the garage's crew chief. Not Odile either: she introduces herself only after mission 1
  ("You need a crew. I'm Odile."). Hale only ever stands alone as a speaker label, so `quality/allow.json` needs no entry.
- Sable is right as the driver ahead: the holder of the tenth seat, calm, "speaks of doors and lines".
- Vex's line is a dare, not an invitation, so mission 1's "Nobody invited you" and Vex's "Whose car is that?" still hold:
  Vex has never seen the Blade.

## quality/allow.json
No new names.
