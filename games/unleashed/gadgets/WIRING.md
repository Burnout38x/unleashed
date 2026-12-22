# Gadgets (S6): lines other owners add

Paths are under G (`games/unleashed/games/unleashed/`). The slice runs on its own
now: `gadgets/gadgets_demo.tscn` (sandbox, gadget world, two gates, the slot, two rivals),
`tools/verify.sh gadget_test`. Nothing below is needed for those. Everything the
lead has to add is one block per file.

What exists: `gadgets/gadget_world.gd` (one per race), `gadgets/supply_gate.gd`,
`gadgets/kinds/*.gd` (seven), `gadgets/gadget_defs.gd` + `gadgets.json` (every number
and the odds), `gadgets/gadget_car.gd` (the only door to a car), `gadgets/gadget_fx.gd`
(looks, tiers, Reduce motion), `ui/gadget_slot.gd`. The bus signals already in
`core/events.gd` are used as they are: `gadget_picked(car, kind)`, `gadget_used(car, kind)`,
`gadget_hit(kind, from, to)`. Gadget ids: `cold_patch`, `magnet_mine`, `static_net`,
`pulse_ram`, `tow_line`, `decoy`, `spare_cell`.

## 1. `race/race.gd` (the gadget world, once per race)

Near the other preloads (about line 118):

```gdscript
const GadgetWorld := preload("res://games/unleashed/gadgets/gadget_world.gd")
```

Near `var feedback: Node` (about line 176), and set to null beside `feedback = null` (about line 226):

```gdscript
## The race's gadgets (gadgets/gadget_world.gd): Supply Gates, held gadgets, what lies on the road.
var gadgets: Node
```

Right after `Hooks.attach(self, manager, race_cars, config)` (about line 318):

```gdscript
	gadgets = GadgetWorld.attach(self, track)   # two gates a lap; a track with more sites gets the two most evenly spread
	gadgets.name = "Gadgets"
	_pausable(gadgets)
	gadgets.set("enabled", bool(manager.get("gadgets_enabled")) and bool(config.get("gadgets", true)))
	gadgets.get("rng").seed = int(config.get("seed", 1)) * 7919 + 17
	var human_ids: Array = []
	for rc: RaceCar in race_cars:
		if rc.is_player:
			human_ids.append(rc.id)
	gadgets.set("humans", human_ids)
	gadgets.set("standings", func() -> Array:
		return manager.call("ranked").map(func(c: RaceCar) -> String: return c.id))
	# Cars recovering from a wreck ignore gadgets for their 1.5 s ghost (est.; Unleash and skills are asked by the world itself).
	gadgets.set("immune_hook", func(car_id: String, _kind: String) -> bool:
		var c: RaceCar = manager.call("get_car", car_id)
		return c != null and c.ghost_left > 0.0)
	manager.set("gadgets", gadgets)
```

`config["gadgets"]` is the Versus and event key (`versus/versus_rules.gd` already writes it);
Time attack is off through `manager.gadgets_enabled`. Rail stand in cars (`race/rail_car.gd`)
take and give gadgets only if they join the Charge group, which `charge/dummy_car.gd` does in
`_ready`: `add_to_group(Traffic.OTHER_CARS)` (with `car_id`, `velocity`, `half_width`,
`half_length`, `ghosted`).

## 2. `race/race_manager.gd` (computer drivers use gadgets)

Next to `var ai_field: Node` (about line 138):

```gdscript
var gadgets: Node
```

Call it where `_opponent_skills()` is called (about line 584):

```gdscript
	_opponent_gadgets()
```

and add beside `_opponent_skills()` (about line 516):

```gdscript
## Computer drivers' gadgets, once a physics step (gadgets/gadget_world.gd): Rookie never aims at a human.
func _opponent_gadgets() -> void:
	if gadgets == null or not gadgets_enabled:
		return
	var human_ids: Array = []
	for h: RaceCar in humans:
		human_ids.append(h.id)
	for c: RaceCar in cars:
		if c.controller != "ai" or c.eliminated or c.finished or c.held or c.respawn_hold > 0.0:
			continue
		if bool(gadgets.call("advice", c.id, str(difficulty), {"humans": human_ids})):
			gadgets.call("use", c.id)
```

The takedown credit ("the player gets the credit if their gadget or skill caused it") reads
`gadgets.call("credit_for", victim_node, 2.0)`, which answers the id of the car whose gadget last
hit that node in the last 2 s (empty if none). Add it where `_on_takedown` / the wreck and spin
rules name the credited car. A Magnet Mine's spin refreshes it at the moment of the spin.

## 3. `ai/` (what a driver may call)

`ai/` needs no change for the above. For a driver that wants more than the manager's loop:

```gdscript
gadgets.holds(car_id) -> String              # "" or the gadget id
gadgets.advice(car_id, difficulty, {"humans": ids}) -> bool   # call once per physics step; true: use it now
gadgets.use(car_id) -> String                # "ok" or why not ("no_target", "full", "unleashed", "empty", "off")
gadgets.decoys() -> Array                    # Decoys draw rivals: aim at them like cars (node.car_id is "<owner>_decoy")
gadgets.marked(car_id) -> bool               # an Ion Lance mark is on this car (a Decoy takes the lance)
```

Computer drivers set `gadget_pressed` on a `car.gd` car the same way as `skill_pressed`; both ways work.
`advice` already holds the difficulty table: Rookie 50% of chances, 1 s late, never at a human;
Pro 80%, 0.4 s; Legend every good chance, 0.2 s (`gadgets.json` "ai").

## 4. `ui/race_hud.gd` (the slot on the race display)

Preload and field (near `var _skill: Control`, about line 148):

```gdscript
const GadgetSlot := preload("res://games/unleashed/ui/gadget_slot.gd")
var _gadget_slot: Control
```

In `_build...` after the Skill node is made (about line 497), make it:

```gdscript
	_gadget_slot = GadgetSlot.new()
	_gadget_slot.name = "GadgetSlot"
	root.add_child(_gadget_slot)
```

In `bind(...)` (line 536), once the car's slot is known and the race's gadget world exists:

```gdscript
	var gw: Node = race_manager.get("gadgets")
	if gw != null and entry != null:
		_gadget_slot.call("bind", gw, entry.id)
		_gadget_slot.set("interactive", false)   # the touch Gadget button is the control; this slot only shows
```

In the layout (after `_skill.position = ...`, about line 1508): put it left of the Skill ring, never over the
dash. The slot's own size is `_gadget_slot.size` (about 64 x 82 dp, scales itself):

```gdscript
	_gadget_slot.position = Vector2(_skill.position.x - _gadget_slot.size.x - T.S2, _skill.position.y)
```

Add `_gadget_slot` to the list at line 591 and line 1115 beside `_skill` so it hides with the other blocks.
The slot hides itself when gadgets are off (`shown_state == "off"`). With touch controls on, leave
`interactive` false and keep the slot (it is the only place the held gadget is named). Reduce motion
is read by the slot itself.

## 5. `scripts/input_setup.gd` and `scripts/touch_controls.gd`

No change. The Gadget action (`unleashed_gadget`: Q, left shoulder) and the touch Gadget button already
exist; `race/race_feedback.gd` already enables the button from `gadget_picked` until `gadget_used`.
The slot's key hint reads the action's own events, so rebinding shows the right key.

## 6. `audio/` (cues to add, listening to the bus)

On `gadget_picked`: a canister pickup double tick. On `gadget_used(car, kind)` and `gadget_hit(kind, from, to)`
one short cue per kind (seven used, six hit; Spare Cell has none): cold patch a glassy crack,
magnet mine a clunk then a rising whine for the 2 s, static net a snap and fizz, pulse ram a low
thud with a ring, tow line a taut twang that snaps on a break, decoy a shimmer, spare cell the
cell chime. A Supply Gate canister refilling is silent. Gates are 3D positions: `gate.canister_world(i)`.

## 7. Track files

`tracks/<place>/track.json` already lists `gates` (distances of Supply Gates). Saltline lists 4 and
Lowtide 5; the world uses the two that are spread most evenly round the lap (design: two a lap).
If a place wants its own two, pass them: `GadgetWorld.attach(self, track, [s1, s2])`. Gates stand
on the road centre, 16 m of canister spread at most; put them on rough ground on hover tracks.

## 8. `scripts/car.gd` (S2, optional)

Grip has no contract field, so gadgets change `tyre_grip` (wheels) and `hover_grip_scale` (hover) and give
the first value back exactly (`gadgets/gadget_car.gd`). If S2 adds a `grip_mult` field, change
`GadgetCar.set_grip` / `grip_share` to use it and nothing else moves.

## Values I chose (the design leaves them open)

Place share is (place - 1) / (grid - 1); the grid share column is the band of shares that may be given
each gadget, all eligible gadgets equally likely. Canister refill 8 s; pickup radius 2.4 m (+ half the
car's width); canisters spread over 56% of the road width. Cold Patch: a 6 m disc, 25 s life, dropped 7 m
behind the rear bumper, harmless to its owner for 1.5 s. Magnet Mine: trigger radius 3 m, 25 s life, owner
safe 3 s, "sharp" means steer at 0.7 or more, spin 9 rad/s, decoys draw it from 4.5 m. Static Net: 110 m/s,
3 m wide, measured from the car's centre. Pulse Ram: 7.5 m/s sideways at the centre, falling 40% to the rim.
Tow Line: lane 12 m wide, pull 14 m/s^2 until the user is 12% faster than the target, line snaps beyond 60 m.
Decoy: starts 2.6 m beside the car toward the road's middle, slows 8% a second, fades over 0.4 s.
Spare Cell: kept (not wasted) at 3 cells or in Unleash. Ids of the AI table: the skill table's numbers.
Held but unusable gadgets (Tow Line with nobody ahead) are kept, not spent.

## Integration round 2 (applied by the integration builder)

Applied: sections 1, 2 and 4 (race.gd, race_manager.gd, race_hud.gd; the slot has its own place at every size and does not count
as a block while empty). Sections 5 and 7 need nothing. Gadgets are off in Time attack and when the config says `"gadgets": false`.

### Takedown credit (scripts/car.gd, owned by the car builder; not applied)
Takedowns on the bus come from `charge/traffic.gd` (line 110, "unleash") and `skills/kinds/ion_lance.gd` (line 109). A takedown caused by a
gadget (a Magnet Mine spin into a wall, a Static Net stall) has no attacker today. Where a wreck becomes a takedown credit (the place that
names the credited car), add:

```gdscript
	var gw: Node = get_tree().get_first_node_in_group("unleashed_gadgets")   # GadgetWorld adds itself to this group (add one line in gadget_world.gd _ready: add_to_group("unleashed_gadgets"))
	if gw != null:
		var by: String = gw.call("credit_for", self, 2.0)
		if not by.is_empty() and by != car_id:
			Events.bus().takedown.emit(by, car_id, "gadget")
```
Call it when this car emits `wreck` (inside `impacted`/wreck handling) and the attacker found by the car's own rules is empty.

### Audio (audio/, not applied: the sounds do not exist yet)
`audio/audio.gd` already plays one generic cue each for `gadget_picked`, `gadget_used` and `gadget_hit` (the bank names `gadget_pick`, `gadget_used`, `gadget_hit`). Per kind sounds needed (short, mono wav, 0.2 to 1.5 s): pickup double tick; cold_patch glassy crack; magnet_mine clunk and a rising whine (2 s); static_net snap and fizz; pulse_ram low thud with a ring; tow_line taut twang and a snap; decoy shimmer; spare_cell cell chime (reuse chime_1). Then map `gadget_used`/`gadget_hit` by kind in audio.gd.
