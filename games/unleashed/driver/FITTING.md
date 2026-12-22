# Fitting the driver to a car

A car gets a driver when `driver/seats.json` has an entry for its look id. Fitting a new car takes a few minutes. Paths below are from the Godot project root (U); `G` is `games/unleashed`.

## What an entry says

```json
"new_car": {"hip": [-0.32, 0.45, 0.25], "size": 0.9, "recline": 6, "wheel": [0, 0, 0], "seat": false}
```

- `hip`: the hip point in look space (metres, nose to -Z, ground at y = 0, the car 4.2 m long). The driver sits on the left, so x is negative, about the middle of the left seat.
- `size`: the figure's scale (0.8 to 0.95; small cars want less).
- `recline`: extra lean back in degrees on top of the modelled 23. Low roofs want more (the skiff lies back 22).
- `wheel`: moves the steering wheel (the hands follow it) if it sits in the dash or too far away.
- `seat`: true draws the stand in bucket seat, for a cabin that has none.
- `"driver": false` for a car with no cabin at all.

## Steps

1. **Let the search find a start** (about a minute):
   `Godot --headless --path . --script res://G/driver/fit_check.gd -- --auto new_car`
   It guesses the hip from the left half of the cabin's seat, then tries sizes from large to small and recline from upright to lying, and prints the first entry that fits. Paste it into `seats.json`.
2. **Check it** (seconds):
   `Godot --headless --path . --script res://G/driver/fit_check.gd -- new_car`
   One line per car: `ok` or `POKE`, the tightest point and its gap, and how much of the helmet shows through the glass from the chase camera, the front and the side (1 clear, 0 hidden). Every point that touches or pokes through is named, with the millimetres to move.
3. **Look at it** (a minute, needs a window):
   `Godot --path . --resolution 1280x720 --script res://G/driver/driver_capture.gd -- new_car chase side fit_new_car`
   Pictures land in `build-driver/`. Check that the helmet sits under the roof with a hand's gap, the back is against the seat back, the bottom is on the cushion (not floating, not sunk in) and the hands are on the wheel in front of the dash. Move `hip` in steps of 0.02 and run step 2 again.
4. **Run the test**: `tools/verify.sh driver_test`. Add the car id to `FITTED` in `tests/driver_test.gd` so its fit stays checked.

## What the check tests

- The helmet, neck, chest, shoulders, elbows and hands keep 12 mm from every surface of the body mesh (paint, glass, roof lining, door cards, dash). The knees, feet and wheel only need to stay inside the outer skin (paint and glass), since they sit under the dash. The cabin insert (seats, console) is not tested.
- The helmet has roof or canopy above it.
- The checks use the car's camera level of detail as it is today, so run step 2 again after a car's body is rebuilt.

## When the glass hides the driver

The see numbers come from the car's glass material (look data `slot_files.glass`, default `materials/car/glass.tres`): each sheet the sight line crosses lets through `1 - opacity`, where opacity runs from `opacity_facing` looking straight through to `opacity_grazing` edge on (`fresnel_power` sets how fast). The canopy is two sheets (inside and out), so a sight line through a windscreen crosses two to four. Below 0.3 from a view the driver reads only as a dark shape. To fix one car without touching the others, give it its own glass file in its look data (`"slot_files": {"glass": "glass_<id>.tres"}`, a copy of `glass.tres`) and lower `opacity_grazing` first (0.95 to about 0.8), then `opacity_facing` (0.3 to about 0.2). The owner of `cars/` makes that change.
