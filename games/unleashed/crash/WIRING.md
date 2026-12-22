# S7 wiring: lines for the lead to apply

S7 lives in `damage/`, `crash/`, `fx/` and `tests/crash_test.gd`. It runs on its own today: `crash/crash_capture.gd` stages it in a real Saltline race and adds the nodes itself. To put it in every race, only `race/race.gd` needs lines. `scripts/car.gd`, `race/race_feedback.gd`, `camera/` and the shared car shaders need none.

## race/race.gd

1. With the other preloads (after line 131, `const GameData := ...`):

```gdscript
const CarDamage := preload("res://games/unleashed/damage/car_damage.gd")
const CrashDirector := preload("res://games/unleashed/crash/crash_director.gd")
```

2. With the other `var` fields (next to `var camera: Camera3D`):

```gdscript
## S7: the crash scenes (wreck replay, takedown inset, photo finish).
var crash: Node
```

3. In the physics car setup, right after `_pausable(node)` (about line 677, the block that sets `impact_wrecks`). The car is in the tree by then, so its look exists:

```gdscript
	# S7: dents, loose parts and crash effects; repaired on respawn (bus respawned).
	var damage: Node = CarDamage.new()
	damage.name = "Damage"
	damage.set("tier", str(config.get("tier", tier)))
	damage.set("realistic", bool(config.get("realistic_damage", false)))
	node.add_child(damage)
```

4. In setup, right after `bus.wreck.connect(_on_wreck)` (about line 350):

```gdscript
	if views.size() <= 1 and crash == null and manager.get("player") != null:
		var cfg := {"player": (manager.get("player") as RaceCar).id, "tier": str(config.get("tier", tier)),
				"camera": camera, "time_left": _crash_time_left}
		# headless tests and the "slow_motion": false key keep the time scale at 1
		if not bool(config.get("slow_motion", _presenting())):
			cfg["crash_camera"] = "inset"
		crash = CrashDirector.new(cfg)
		add_child(crash)
```

5. The director now owns the wreck's slow motion and orbit, so the race's own handler steps aside. First line of `_on_wreck` (about line 554):

```gdscript
	if crash != null:
		return
```

6. In `_on_state` (about line 586), so the results and the pause never keep a scene:

```gdscript
	if crash != null and (state == Manager.PAUSED or state == Manager.RESULTS):
		crash.call("skip")
```

7. A new function anywhere below `_on_state`:

```gdscript
## Seconds of racing the player has left, roughly (the takedown inset stays quiet in the last 15 s).
func _crash_time_left() -> float:
	var p: RaceCar = manager.get("player")
	if p == null or p.node == null:
		return INF
	var spd := float(p.node.get("speed")) if "speed" in p.node else 30.0
	return maxf(0.0, float(manager.get("race_len")) - p.d) / maxf(spd, 20.0)
```

`_exit_tree` needs nothing: the director puts the time scale back to 1 when it leaves the tree.

## Already handled without changes

- Hits arrive through the bus `contact` signal the car already sends. Wrecks come through `wreck`, takedowns through `takedown`, finishes through `finished`, and repairs through `respawned`.
- The car's `damage_stage` is written by the Damage node. The mild handling pull is applied by the Damage node to the car's angular velocity. "Realistic damage" scales `top_speed` and puts it back on repair.
- A level of detail swap (`CarLook.set_role`, done by race_feedback.gd) rebuilds the model. The Damage node puts the damage back on the new model by itself. A "far" car shows its damage but sheds no parts.
- The chase camera's `play_wreck` and `stop_scene` fly the orbit. The director calls them, sets the time scale and ends the scene on any press.

## Optional, for the owners

- `settings/schema.gd` (S9): a "Realistic damage" switch (bool, off), read as config `realistic_damage`. The crash camera setting `gp_crash_camera` already exists and is read.
- Shared car materials (S12): trim, lamps and badges are StandardMaterial3D, and a script cannot add the dent block to those. Paint, glass and the other ShaderMaterials dent; the light bar and trim strips stay where they are. To make trim dent too, convert `trim.tres`, `satin.tres` and `gloss_black.tres` to ShaderMaterials (for example on `car_part.gdshader`). The damage block is then added automatically.
- DESIGN.md section 8 says "stage 2 dents (prebuilt blend shapes per panel)". S7 dents on the graphics card instead (a vertex block on the car's own shaders, in car space, up to six dents). It needs no extra model data and no per frame CPU work. The lead may want to change that sentence.

## Second pass (no new lines for race.gd)

The second pass adds tyre smoke, smoke lit by the place, torn rims and dark insides on lost panels, lamps that dent and go out, paint transfer, and a pod lost on every hover takedown. All of it is inside `damage/` and `fx/` and runs from the lines above. Damage now also listens to the bus `takedown` signal.

## The second before impact as a replay: not built

The race records nothing frame by frame today. `race_manager.gd` has `snapshot()` and `restore()` for saves, and there is no history. A cheap replay would need four things:

1. A ring buffer of every physics car's transform, steer and wheel spin for the last 1.2 s at 30 Hz. That is about 28 KB for 12 cars and about 10 µs a frame. It belongs with the ghost recorder (S15, `ghost/`) or `race_manager.gd`.
2. During the scene, the live bodies held still (time scale near 0, as the wreck already slows it). Each car's `Body` node is then driven from the buffer.
3. The damage hidden until the replay reaches the impact frame: `dmg_dent_count` 0, loose pieces and effects hidden, then shown.
4. The director playing that 1.2 s at half speed before its orbit. That adds about 2.4 s of real time; at a time scale near 0 it costs no race time.

Building it is about half a day once a recorder exists. The director has room for it in `play_wreck`.

## Second round

The wreck now replays the second before the impact from the race recorder (`recorder/recorder.gd`). Two edits in `race/race.gd`.

1. In the director's config (the `cfg := {...}` block from step 4 above), add the recorder and the track. Then the replay uses the ring and puts its trackside camera on the open side of the road:

```gdscript
		var cfg := {"player": (manager.get("player") as RaceCar).id, "tier": str(config.get("tier", tier)),
				"camera": camera, "time_left": _crash_time_left, "track": track,
				"recorder": get_node_or_null("Recorder")}
```

If the recorder is attached after the director, nothing is lost: the director also looks for its parent's `Recorder` node when a wreck happens. Without a recorder (headless, where `Recorder.attach` returns null), the wreck keeps the orbit.

2. `slow_motion_on()` (about line 634) should read the director's new `scene_active()`. The wreck now plays as "replay", then "hit" (or "cut" with reduce motion), never as "wreck" alone:

```gdscript
func slow_motion_on() -> bool:
	return _slow_from >= 0.0 or (crash != null and bool(crash.call("scene_active")))
```

### Why race_test's slow motion check failed

`race_test` runs the whole test at `Engine.time_scale = SPEED_UP`. The director set absolute scales (0.3 for the wreck) and put back exactly 1.0, so "after scene" read 1.0 against a base of `SPEED_UP`. That is fixed in `crash/crash_director.gd`: every scene now multiplies the time scale it found when it started and puts that exact value back on end, skip, pause and exit. The game's base is 1, so the game sees no change. With edit 2, `slow_motion_on()` also stays true through the replay and the hit, which the check's `_until(not slow_motion_on)` needs.
