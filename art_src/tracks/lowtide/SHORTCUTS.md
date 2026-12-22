# Lowtide Quarter: the hidden shortcuts

Two ways off the lap, chosen from the real layout (`layout.py`, the design in
`research/street-circuit.md`), built by `shortcuts.py` inside the one command
rebuild (`rebuild.sh`), listed in `track.json` under `"shortcuts"` and checked
by `tests/shortcut_test.gd`. Lap distances s are from the start line; the lap
is 3,159.8 m and the benchmark lap about 87.5 s (Blade).

Rules they follow: each saves real but modest time and carries a risk that can
cost more; each is hidden from the racing line at speed and readable to a
player who looks; neither skips a Supply Gate (790, 1250, 1900, 2260, 2890);
both keep the lap's checkpoints in order (a car inside one stands for a lap
distance, see Race rules below).

## Works Tunnel (wheels and hover)

- **Where:** off the right of the road at s 2398, where Harbour Park ends and
  T10 bends left; the gap in the barrier runs s 2438 to 2466. 227 m later it
  rejoins the Yard run through a gap in the cutting wall at s 2639 to 2653,
  just before the lap's own underpass (s 2690). It replaces 270 m of lap:
  T10, T11, the Park exit and T12.
- **Size:** 8 m carriageway with 0.5 m gutters between walls; 115 m under a
  roof (u 78 to 193 along it) with 5.6 m clear to the ceiling (the chase
  camera rides about 2.4 m up).
- **Gain:** designed 1.2 to 2.5 s; measured gate to gate with the benchmark
  autopilot on its centre line against the lap's centre line: Blade 1.93 s,
  Skiff 2.19 s.
- **Risk:** you commit at about 200 km/h on the outside of a fast left with
  the gap opening beside you; the first 40 m under the roof are dark; the way
  out is a blind 28 m radius right hander under braking from top speed, then
  a merge across the right side of the Yard run into the underpass. A wall
  touch in there costs more than the tunnel gives.
- **Hidden:** the gap lies on the outside of T10, across the road from the
  racing line (on the left here); behind it an unmarked works access (no paint) runs to a concrete
  podium whose mouth stands dark and half shuttered (3.3 m clear) under a
  painted WORKS ENTRANCE sign, so from the road it reads as a loading bay.
  Lights (LED strips every 4 m, EXIT signs, chevrons on the bend out) begin
  40 m inside. The floor is the place's wet asphalt.
- **Hover:** allowed. Hover ride height (0.55 m) is far below the ceiling; the
  roof is solid collision and listed in the shortcut's own `low_roofs` (its
  u span) so Updraft stays off under it. The lap's top level `low_roofs`
  keeps its one entry (the underpass), which the lap test requires.

## Boating Pond (hover only)

- **Where:** off the left (inside) of the Waterfront at s 2000, before T9; the
  gap in the inside barrier runs s 2050 to 2076. 131 m across the corner of
  Harbour Park and its boating pond, back onto Harbour Park through a gap at
  s 2126 to 2136, rejoining at s 2152, before the road climbs onto the deck.
  It replaces 152 m of lap and the 65 km/h T9.
- **Size:** 7 m gravel path between stone walls with a clipped hedge, 56 m of
  it across open water marked by white hover posts.
- **Gain:** designed 1.0 to 2.5 s; measured: Skiff 1.08 s.
- **Risk:** hover grip is 0.9 on the gravel and 0.8 on the water (DESIGN 4C);
  the way out is a 28 m radius left hander onto a road that starts to climb,
  merging across cars coming out of T9. Taken badly it is slower than T9.
- **Why hover only:** it crosses water, which wrecks a wheeled car (the
  surface table) and which the hover lane rule already reserves for hover
  cars. A wheeled car that goes in is out of bounds and is put back.
- **Hidden:** the gap opens in the inside barrier where drivers are braking
  for T9 and looking at its apex and chevrons; the pond sits below its stone
  rim and the hedge, unlit, and the white posts start once you are through.

## Neither is on the Sprint

The Sprint runs s 80 to 2050. The Works Tunnel lies after its finish; the
Boating Pond's gap opens at s 2050, the finish line itself. Both work in the
Circuit (forwards). In reverse they would be entered from their exits; the
reverse layout is not built yet, so they are not offered there.

## Race rules (`race/race_manager.gd`)

Each shortcut in track.json carries `lap_s`: the lap distance each of its
centre points stands for (its projection on the lap where it runs beside it,
then an even share of the span it replaces). A car beyond the barrier line (1.7 m
past the road's edge) and inside a shortcut's walls takes that distance, so checkpoints,
laps, wrong way, the Reset button, wreck recovery and places all work inside
it; a car put back inside a shortcut is put back on the shortcut's own line.
Anywhere else the old rules hold: a jump of more than 12 m is refused. A car
whose drive type a shortcut does not allow is out of bounds in it.

## For the other owners

- **Opponents** (`ai/driver.gd`, `ai/field.gd`): each shortcut carries
  `centre` (its line), `speed_kmh` and `hover_speed_kmh` (a profile per
  point), `lap_s`, `respawns`, `drive_types` and `ai` {`min_difficulty`:
  "pro", `take_rate` {rookie 0, pro 0.2, legend 0.6}}. Wiring, in order:
  1. field.gd `setup()`: `cuts = TrackLoader.read_json("res://games/unleashed/tracks/%s/track.json" % track_id).get("shortcuts", [])`
     and give each driver the list.
  2. driver.gd, where a lap is counted (`_laps_seen = done`): for each cut,
     `plan[cut.id] = drive_type in cut.drive_types and RANK[difficulty] >= RANK[cut.ai.min_difficulty] and _rng.randf() < cut.ai.take_rate[difficulty]`.
  3. driver.gd `_drive()`: when `plan[cut.id]` and `s` is within 30 m before
     `entry_s`, steer at the cut's centre point `look` metres ahead of the
     nearest one and want `speed_kmh[k] / 3.6` times its pace; set `s` from
     `lap_s[k]` so progress and the stall clock carry on; leave at `exit_s`.
  4. driver.gd respawn: inside a cut, use its nearest `respawns` entry behind.
- **Map** (`race/race_map.gd`): draw each shortcut's `centre` (x, z) only when
  the profile's `shortcuts_found` holds its `map_found_key`
  (`shortcuts_found/lowtide/works_tunnel`, `.../boating_pond`): in `bind()`
  collect them, in `_draw()` one `draw_polyline` per found cut, dashed or
  fainter than the lap.
- **Save** (menu and save owners): store `shortcuts_found` as a list of those
  keys in the profile; set a key when a human car finishes a shortcut (its
  race distance passes the cut's `exit_s` while the race manager holds it in
  `_in_cut`).
