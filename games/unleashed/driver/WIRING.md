# Wiring the driver into the game

The driver lives under a car's look (`cars/car_look.gd make()`), so it follows the car, keeps through `set_role`, and picks its level of detail from the look's role by itself. Owners of the files below add these lines; nothing else changes.

## 1. `scripts/car.gd`, in `_build_model()` (one line)

Where the look is kept, add the third line:

```gdscript
			_model = look
			_has_look = true
			preload("res://games/unleashed/driver/driver.gd").attach(self, look, _drawn_look)
			return
```

That is all a racing car needs: hands on the wheel, the wheel turning with `steer_angle`, the head into bends and toward the nearest car in group `unleashed_cars`, the lean from the body's own `linear_velocity`, the jolt from the `impacted` signal and the tension from `unleashed`. Cars with no entry in `driver/seats.json` get no driver (attach returns null). Hover looks go through the same branch, so the skiff gets its pilot too.

## 2. `race/race.gd`, in the car builder (two lines) and `race/rail_car.gd` (one line)

Say who drives each car, so the helmet and suit are theirs. In the function that makes a physics car, right after `node.name = "Car_" + id`:

```gdscript
	if drivers().has(id): node.set_meta("driver_id", id)      # a story/drivers.json rival: "vex", "sable" ...
	elif kind in ["human", "remote"] and id != "p1": node.set_meta("driver_id", "versus_" + id.trim_prefix("p"))
```

The player's car (p1) needs nothing: its suit and helmet stripes take the car's paint and follow a repaint. Cars with other ids (quick race fillers) also show the player design in their own paint, which reads as a team mate; give them a rival id if you prefer.

Far cars on rails (`race/rail_car.gd` `setup()`, after `_look = CarModel.look_of(body)`):

```gdscript
	if _look != null: preload("res://games/unleashed/driver/driver.gd").attach(null, _look, str(_look.get_meta("car_id", car_model)), driver_name.to_lower())
```

It shows the still silhouette (the look's "far" role), which costs about 350 triangles and nothing per frame. The meta or `who` is checked twice a second, so setting it after the car is built is fine.

## 3. `garage/garage_stage.gd`, in `_make_unit()` (one line)

After `turn.add_child(look)`:

```gdscript
	preload("res://games/unleashed/driver/driver.gd").attach(null, look, str(look.get_meta("car_id", id)))
```

With no car the driver sits still and breathes. The mirrored floor copy can stay without one (its far level would only add a silhouette).

## Optional

- Story intros or photo mode that make a look with `CarLook.make` can call the same `attach(null, look, look_id, who)`.
- `Driver.of(look)` returns the driver; `set_design(who)` changes it live.

## Glass

All nine fitted cars show the driver through their glass from the chase camera, the front and the side with today's values; the numbers are in the report of `tests/driver_test.gd` (`see_through`) and in `fit_check.gd`'s output. See FITTING.md for the value to change if a new car's glass hides the driver.
