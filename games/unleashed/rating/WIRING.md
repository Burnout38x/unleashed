# Rating, upgrades and race ratings: wiring (DESIGN.md 4D)

Files that are not this slice's, with the exact lines they need. Everything else is in place:
`rating/` (the model), `economy/` (buying, `race_stats`, `car_rating`), `progress/profile.gd` (`upgrades` key,
old saves load with every car at stage 0), `story/` and `ui/story/` (fixed difficulty, race rating card),
`ui/menus/screens/garage.gd` (rating and Upgrades tab).

## 1. race/ : the player's car races with its upgrades (Balanced ignores them)

Where the race builds the player's car stats from the roster (the one place `Roster.car_stats(id)` or
`EventRules.stats_for(id, ...)` is turned into the car's exports), wrap the result:

```gdscript
# economy = the shared Economy (Economy.shared()); base = Roster.car_stats(car_id) (or the event rules' stats)
var stats: Dictionary = economy.race_stats(car_id, base, config.get("balanced", false))
```

`race_stats` returns `base` unchanged when `balanced` is true or `base.balanced` is true (versus/balanced.gd marks
its stats), when the car has no upgrades, and for a loaner (pass the loaner's stats and `economy.race_stats(...)` only
for the player's own cars: a loaner has no upgrades, so call it only when `not slot.loaner`). It scales
`top_speed`, `launch_acceleration`, `tyre_grip`, `brake_deceleration` (and `drift_tyre_grip`, `offroad_grip`) and sets
`upgraded: true`. Mass is untouched. Rival and other human slots in Versus use the same call for their own garage
cars (My garage setup) and skip it for Balanced.

## 2. ai/ : opponents are set to the race's rating, never to the player's car

Story configs now carry `race_rating` and `opponent_rating` (same number); career events get it from
`Rating.race_for_event(event_id)`. For every AI slot, replace the opponent car's four banded stats:

```gdscript
const Rating := preload("res://games/unleashed/rating/rating.gd")
if int(config.get("opponent_rating", 0)) > 0:
	var s: Dictionary = Rating.opponent_stats(car_id, int(config["opponent_rating"]))   # roster names: top_kmh, launch, grip, brake
	stats["top_speed"] = float(s["top_kmh"]) / 3.6
	stats["launch_acceleration"] = float(s["launch"])
	stats["tyre_grip"] = float(s["grip"])
	stats["brake_deceleration"] = float(s["brake"])
```

The opponent keeps its own car, skills and driver; only its pace is moved so its benchmark lap equals the race's
rating. `tuning.json` difficulty bands (Rookie, Pro, Legend) still shape how the driver drives. Quick race and
Versus have no `opponent_rating` and keep their own difficulty choice.

## 3. ui/menus/screens/career.gd : fixed difficulty and the rating beside the car

Remove the difficulty choice from the event card; read the fixed values and show the verdict:

```gdscript
const Rating := preload("res://games/unleashed/rating/rating.gd")
var race: Dictionary = Rating.race_for_event(event_id)            # {rating, difficulty}; e.g. "d1e1"
var difficulty: String = str(race.get("difficulty", "pro"))       # replaces the picker's value
var mine: int = Data.economy().car_rating(car_id)                 # the chosen car, with its upgrades
var v: Dictionary = Rating.compare(mine, int(race["rating"]))     # {tone, words, colour, symbol, diff}
# Next step under the words:
var step: Dictionary = Rating.next_step(car_id, Data.economy().upgrade_stages(car_id), int(race["rating"]), owned_ratings)
# owned_ratings: {car_id: Data.economy().car_rating(car_id)} for the owned cars that fit the event's cap
```

Draw it as `ui/story/story_screen.gd` `_fill_rating` does: "Race" and "Your car" numbers (headline), the car number and the words in
`v.colour`, a white check or warning icon (icons may not be tinted), the `step.text` line, and "Difficulty X, set by the race."
Put `"race_rating"`, `"opponent_rating"` (= `race.rating`), `"difficulty"` (= `race.difficulty`) in the config handed to `race.gd`.

## 4. ui/results.gd, race set up, rival card, versus

Show the rating wherever a car is shown: `Data.economy().car_rating(car_id)` (or `Rating.rating(car_id, stages)`), one whole number.
Quick race and Versus keep the difficulty choice.

## 5. Colours

`style/tokens.gd` now has `RATING_GREEN`, `RATING_AMBER` and `RATING_RED` (checked for contrast; green is about twice as bright as red for
colour blind players); `rating/rating.json` `colours` names them. The words and a symbol always accompany the colour.

## 6. Data you may want to know

- `rating/rating.json`: rating formula, the four parts' effect on stats, the verdict words and the 40 point amber band.
- `rating/races.json`: fixed difficulty and recommended rating for the 40 story missions and 30 career events.
- `rating/scales.json`: baked per car upgrade scale (after changing cars.json, levels.json, balance.json or the shape in
  rating.json run `godot --headless --path <project> --script res://games/unleashed/rating/bake_scales.gd`; `tests/rating_test.gd` fails on a stale table).
- `economy/data/prices.json` `upgrades`: prices and the pace arithmetic.

## 7. Places: only finished ones are offered

`story/place_ready.gd` is the one rule (`PlaceReady.track(id)` / `in_dir(dir)`: track.json exists and does not say `"unfinished": true`).
Story uses it. Every other list comes from `Data.tracks()` in `ui/menus/game_data.gd` (Quick race, Time attack, Versus, Local, Career,
race_hooks, Daily Run, Odyssey trials). Change its test line (line 241) to:

```gdscript
const PlaceReady := preload("res://games/unleashed/story/place_ready.gd")
		if PlaceReady.in_dir(TRACKS_DIR + "/" + dir):
			out.append(dir)
```

and make any place list that does not go through `Data.tracks()` (daily/, versus/, race/, ai/) call `PlaceReady.track(id)` before offering a place.
