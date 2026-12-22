# Saltline Causeway: the hidden shortcuts

Two ways off the lap, chosen from the real layout (`layout.py`), built by
`shortcuts.py` inside the one command rebuild (`rebuild.sh`: Blender places
them in both scenes through `build_saltline.py`, then `python3 shortcuts.py
json` writes them into `track.json` under `"shortcuts"` after the shared
import tool has written that file fresh) and checked by
`tests/shortcut_test.gd` (`tools/verify.sh shortcut_test:saltline`). Lap
distances s are from the start line; the lap is 2,601 m.

Rules they follow: each saves real but modest time and carries a risk that can
cost more; each is hidden from the racing line at speed and readable to a
player who looks; neither skips a Supply Gate (460, 1400, 1632, 2278); both
keep the lap's checkpoints in order (a car inside one stands for a lap
distance, as on Lowtide).

Why these two corners: only a corner whose inside has room for a wider line
can be cut. The Brine S jinks only 8 m inside each bend, the Brine Hook's
infield is 24 m between barriers (a road cannot turn round in it) and T7 is a
40 degree bend; T1 (90 degrees at 100 km/h) and the Saltbowl's island (180
degrees round 330 m of land) are the two that pay.

## Service Tunnel (wheels and hover)

- **Where:** off the right of the start straight at s 36; the gap in the
  barrier runs s 64 to 88, just past the main grandstand's end. 216 m later it
  rejoins the causeway entry through a gap at s 220 to 256. It replaces 256 m
  of lap: the end of the straight, T1 Gantry and the causeway entry.
- **What it is:** the circuit's service road to the infield. It drops into a
  concrete cutting below the barrier line (the floor runs 1.7 m below a
  straight grade, 0.3 m above sea level at its lowest), passes 44 m under the T1 spectator bank in a box culvert, and
  climbs back up beside the causeway embankment.
- **Size:** 8 m carriageway with 0.5 m gutters between concrete walls
  (retaining walls with a 0.9 m parapet where the floor is below the ground);
  5.7 m clear to the culvert's ceiling (the chase camera rides about 2.4 m up).
- **Gain:** designed 1.0 to 2.5 s; measured gate to gate with the benchmark
  autopilot (see the table below).
- **Risk:** you commit at about 190 km/h across the road from the racing line
  with the braking point for T1 behind you; the cutting is a 73 m radius
  right hander between walls, dark for its first 10 m under the bank; the way
  out climbs onto the causeway entry across the line of cars coming out of T1.
  A wall touch in the cutting costs more than the tunnel gives.
- **Hidden:** the gap opens in the shadow of the grandstand's end wall while
  the racing line holds the left for T1; the cutting drops below the barrier
  line at once and the bank over the culvert reads as a spectator bank. The
  culvert's sodium lamps start 10 m in. Signs: KEEP CLEAR over each portal.
- **Inside:** worn concrete road and gutters, bare concrete walls, a haunched
  ceiling, sodium fittings every 4.5 m (phones 9 m; on desktop each is a real
  light, `dressing/cut_lights.gd`), a cable tray and two service pipes on
  brackets, EXIT signs, salt drifted against the walls, a works pipe bridge
  over the cutting each side of the bank.
- **Hover:** allowed; the roof is solid collision and listed in the
  shortcut's own `low_roofs`, so Updraft stays off under it.

## Salt Pans (hover only)

- **Where:** off the right (inside) of the causeway's exit at s 740, where the
  road banks into the Saltbowl; the gap in the inside barrier runs s 780 to
  806. 467 m across the island's old evaporation pans, back onto the Island
  run through a gap at s 1296 to 1322. It replaces 620 m of lap: the whole
  Saltbowl.
- **What it is:** an unmarked salt gravel path along the dykes of four old
  pans, straight over the brine of each (the brine is water: hover cars ride
  it at grip 0.8, a wheeled car is wrecked), between low concrete kerbs on the
  dry stretches. White hover posts with lamp tips mark the line once you are
  through.
- **Gain:** designed 1.0 to 2.5 s; measured below.
- **Risk:** the line is a 101 m radius U turn where the Saltbowl is 165 m and
  banked, so you carry less speed; over the brine there are no walls, only
  posts, and a car that slides wide off the line is out of bounds and put
  back. Taken badly it is slower than the Saltbowl.
- **Why hover only:** it crosses open brine four times.
- **Hidden:** the gap opens on the inside of a fast banked bend while the
  road falls away to the left; the pans lie below the barrier line and the
  posts start once you are through.

## Measured (benchmark autopilot, gate to gate, 60 m before the entry to 80 m after the exit)

| Shortcut | Blade (wheels) | Skiff (hover) | Frame share from the racing line |
| --- | --- | --- | --- |
| Service Tunnel | 1.94 s | 1.81 s | 7.8 % (at s 60, 4 m before the gap) |
| Salt Pans | not allowed | 1.19 s | 11.0 % (at s 776, 4 m before the gap) |

`track.json` `time_gain_s` holds these; the test compares within 0.35 s.

## Known weak points

- **Hidden from the racing line: fails the 5 % bar.** Saltline's racing line
  runs on the inside of T1 and of the Saltbowl, the side each shortcut must
  leave from (a corner can only be cut on its inside), so the last eyes of
  the check stand a few metres from each gap and see the run off and the
  first metres of the shortcut through it. From 20 m out both are under 4 %;
  the bar is broken only in the last 12 to 16 m. On Lowtide the gaps lie
  across the road from the line. No corner of this lap has an inside away
  from the racing line, so meeting the bar needs either a different racing
  line, a sharp peel off (which costs more than the shortcut gives), or a
  place specific bar decided by the lead.
- Computer hover cars lift to 105 km/h for the pans' gap (off the banking
  onto flat gravel they slid into the kerb wall at full pace).
- The tunnel's entry window opens 36 m past the start line, so on a standing
  start two computer cars can reach it together (the side by side check).
## Race rules, opponents, map, found flag

As on Lowtide (`art_src/tracks/lowtide/SHORTCUTS.md`, Race rules and For the
other owners): every rule reads the data alone. Each shortcut carries
`centre`, `lap_s`, `speed_kmh`, `hover_speed_kmh`, `respawns`, `drive_types`,
`ai` {`min_difficulty` pro, `take_rate` rookie 0, pro 0.2, legend 0.6},
`openings`, `low_roofs`, `water` (u spans over brine), `pans` and
`map_found_key` (`shortcuts_found/saltline/service_tunnel`, `.../salt_pans`).
The Service Tunnel also lists its `lamps`.

## What changed in the place

- `build_saltline.py`: the barrier (visual and collision) stops at each gap,
  with an end face on each run; the verge is left out where a shortcut runs;
  the near terrain's cells round each shortcut are replaced by a finer apron
  (`shortcuts.build_apron`) that meets the walls and forms the bank;
  `clear_of_track` keeps works buildings, heaps and silos off the shortcuts,
  and props, signs, fences and scrub polygons inside one are dropped
  (`shortcuts.install_hooks`); the island's pans join the place's pond list
  so the ground settles round them.
- The shortcuts' collision is convex pieces only (floors, walls, roof, brine),
  so the place's own trimesh collision changes only by the barrier taken out
  at the four gaps.
