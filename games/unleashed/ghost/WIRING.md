# S15 ghost and recorder: lines for the lead

Runs on its own today (tests, `ghost/capture.gd`). To put it in every Time attack and Daily Run race:

## race/race.gd, in `_build`, after `manager.call("setup", ...)` and the views are built
```gdscript
	var ghosts: Node = (load("res://games/unleashed/ghost/ghost_session.gd") as Script).call("attach", self)
```
`attach` returns null for every race but Time attack and the Daily Run (and in headless runs unless the
config has `"ghost_force": true`), so it is safe to call always. Config `"ghosts": false` turns it off.
It adds the recorder (`recorder/recorder.gd`, child "Recorder") and one see through ghost per slot
(your best on the Pure board, the next medal's), and saves a faster Pure lap by itself.

## Time attack menu (ui/menus/screens/time_attack.gd)
Replace the note "Ghost cars are not ready yet..." with nothing or "Race your best ghost and the next medal's
ghost." (the row's help already says it). Time attack configs need no new keys. A skills-on (Open) board
records nothing: `"skills": "pure"` (the default for Time attack) is what saves ghosts.

## Crash scenes: what the recorder offers (crash/WIRING.md "The second before impact")
With the lines above the race node has a child `Recorder` (also available without a ghost session through
`Recorder.attach(race, {"force": true})`): ring of 1.5 s at 30 Hz for every car, 12 cars = 26 KB, about 5 microseconds a frame.
```
rec.window(1.2)          -> {hz, t_end, cars: {id: [{t, transform, steer, speed} oldest to newest]}}
rec.frame_at(id, back_s) -> {transform, steer, speed, t}   interpolated, 0 = newest
rec.mark_impact(id)      -> keeps a copy; rec.last_impact() -> {id, clock, window}
```
Wheel spin is not stored: derive it from speed over the wheel radius. Call `mark_impact` from the bus
`wreck` or `contact` signal before the crash director starts its scene; drive each car's `Body` from
`frame_at` while the live bodies are held. The recorder keeps running during a scene; read `last_impact()`.

## Sizes
A 90 s lap is 10.8 KB raw and about 5 KB stored; the 16 KB slot holds a 120 s lap. Files live in `user://ghosts/`
(`ghost/ghost_store.gd`; `memory_only = true` when a device cannot write). The slot keys are
`ghost-<place>-<dir>-<light>` and `ghost-daily`. If the lead wants them in the profile save instead,
`Store.save_if_best` and `Store.load_key` are the only two functions to move.
