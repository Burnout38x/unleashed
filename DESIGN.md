# Unleashed: design

The one design document. It merges three lens papers (`design/fun.md`, `design/components.md`, `design/look.md`), the owner's decisions in `anyplay/DECISIONS.md` and the driving prototype that already exists. Where they disagreed, this file decides (section 12). Numbers marked **(est.)** have not been measured.

Paths: the Godot project is `code/games/unleashed/`; game files live under `res://games/unleashed/`, written below as `G/` (on disk `code/games/unleashed/games/unleashed/`). Tests run with `godot --headless --path code/games/unleashed --script res://games/unleashed/tests/<name>.gd` and end with one line, `<NAME> PASS <n> checks` or `<NAME> FAIL <reason>`, like the existing `tests/drive_test.gd`.

## What changed in this revision

- **Cars have levels:** Common, Rare, Epic, Legendary, Odyssey. Levels replace the old Street, Sport and Hyper classes everywhere (event limits, prices, tuning costs, stat ranges). One level step is worth at most 2% of lap time (section 4A).
- **Futuristic roster of 16 original cars**, 12 on wheels and 4 hover cars (section 4A). The six old archetype names are kept for the Common and Rare cars.
- **Hover cars** are a variant of the existing car script, not a second system: the same four rays become hover pads with longer reach and their own grip, drift and surface numbers (section 4C).
- **Skills:** Epic and Legendary cars have one, Odyssey cars two. Every skill runs on the Charge meter: triggered skills spend a cell, passive skills change how Charge is earned or used. Ten skills at launch, two held back (section 4B).
- **Three ways to get a car:** bought (coins plus an Ember licence), unlock only (four named conditions), Odyssey (only from Odyssey Windows, a seeded challenge calendar that works offline) (sections 6 and 6A).
- **Events have a level cap and a drive rule**; opponents are set by the event, never by what you own; bringing a lower car pays an Underdog bonus (section 5).
- **Economy and progression rewritten** as one connected loop with prices, earn rates, a worked example for hours 1, 5 and 20, and a map of the game that checks for dead ends (sections 3, 6, 6B).
- **Look:** near-future places and cars, level shown by light geometry on track and by colour in menus (section 7).
- **Six places, 36 track variants:** each place has a Circuit and a Sprint layout. Saltline, Kiln and Terrace are joined by Spire Heights, Vault Line and Mirefield (section 7).
- **Story mode:** "The Ten Seats", 5 chapters and 40 missions that grow out of the rivals and grudges. It has chase, escape, takedown target, time gate, escort and boss missions, told through in-engine scenes, radio text and stills (section 5A).
- **Versus, local and online:** quick play against computer drivers with full setup; split screen for up to 4 players on Mac and PC and 2 on tablets; online is marked "coming soon" but designed now (server authoritative, serialisable state, bots that take over dropped humans) so nothing built today blocks it (section 5B).
- **Premium game:** Unleashed is sold for a price. The recommendation is that nothing that touches performance is sold, and the coin purchase path is built but switched off (section 6).
- **Quality bar:** a concrete "professionally made" standard with consistency rules, checklists per screen and per track, a rule that every generated asset is restyled, and review gates (section 7A).
- **Apex graphics tier** for the strongest graphics cards (4K, high refresh), with a real non ray traced path today and a ray traced path that switches on only if the spike proves it (section 7).
- **Packs:** phone base about 350 MB (ceiling 500 MB). Desktop base about 1.4 GB, about 5 GB with the High Detail pack, and further optional packs on laptops and Windows PCs. The launcher needs signed multi-pack support (section 10).
- **Build plan:** new slices S16 to S27, a launcher task L1, and a list of follow-ups for the slices already running (section 11).

- **Balance pass (2026-12-14):** the data files are the source of truth for every number, and where a table below disagrees with them the data wins until the table is rewritten. Changed by the balance pass, with the reasons and before and after tables in `research/balance-pass.md`: car stats in section 4A (`roster/cars.json`; level steps now 1.97, 1.87, 1.84 and 0.91% of lap time, ladder 6.9%); place pay 690, 520, 400, 320, 250, 195, 150, 115; district multipliers 1.0, 1.55, 1.65, 1.7, 1.75; career star 200 coins; story first win 800 times the district multiplier; Underdog bonus 15% a level up to 30%; Overdrive 1.85 s a cell (Rank III 1.95 s); Slingshot plus 20 km/h and plus 24%. Embers do not scale with difficulty: they are the grind only gate, so a Rookie player is never slowed on it and Legend's extra reward is in coins. The test `tests/balance_test.gd` now fails if a later data change breaks these rules.
- **Hover pace (2026-12-14):** the hover grip and brake scales in `roster/levels.json` are now 0.92 and 0.88 (were 0.77 and 0.83), the lowest at which every hover car laps within 1.5% of its level's wheeled cars using its own lane and within 3% without it; hover grip stays below wheels and no hover car beats every wheeled car of its level. Section 4A's "times 0.77" and the 4C table are superseded by the data.
- **Seventh place (2026-12-14):** Lowtide Quarter, a night city street circuit, is being built from `research/street-circuit.md` at the owner's request for real streets; places are now seven and variants 42.

## 1. What it is

Unleashed is an original arcade racer for phones, Mac and PC, built to be played in 3 to 15 minute bursts. It is set a little ahead of now: low, light-seamed cars on wheels and on hover pads race through real-looking places that have grown a little further into the future. You drift, draft and scrape past rivals to fill a Charge meter, spend it as boost or as your car's skill, or hold it until it is full and **Unleash**: four seconds in which you are faster and anything you touch is wrecked. The drivers you race are named, remember who wrecked whom, and come back for you. Cars climb five levels from Common to Odyssey; the rarest can only be earned, never bought. People play it for three feelings: speed earned by skill, a clean drift through a bend, and revenge on the car that took you out last lap. The garage gives a fourth: a car you earned.

It is a paid game and must look and feel like one: a career, a story campaign against the ten rival drivers, quick versus races against computer drivers, split screen with friends, and online play later. Phones get a 350 MB game that looks clean and runs smoothly. The strongest PCs get an optional high detail download that aims at photographic realism.

## 2. Pillars

| Pillar | Rules in | Rules out |
|---|---|---|
| **Earned speed** | Every speed gain in a race comes from a skill act: drift, slipstream, near miss, takedown. Charge and Unleash sit at the centre; car skills spend Charge, they do not bypass it. | Speed for money, opponents that break physics to catch up, random speed gifts at the front. |
| **Every race is a story with a Rival** | Named drivers, grudges that carry between races, revenge payouts, a results replay of your best takedown. | A faceless pack; scenes that take control away mid race. |
| **Real world, graphic power** | Physically lit cars, roads and props in a near-future world; power and information drawn as flat light. Invented brands, lived-in places. | Shimmer, grain or noise; any real car shape, badge, brand or anything copied from another game. |
| **Smooth everywhere, set your own way** | The game's own graphics menu, automatic resolution, tiers up to Apex, haptics and trigger settings. | Any feature that cannot hold the frame rate on a Helio G99 class phone unless it is optional and off there. |
| **Made with care** | One design language for type, icons, materials and light; every asset is checked against the quality bar (section 7A) before it ships. | Placeholder text, mismatched art, generic stock looks, invented-looking lettering, clipping, floating props, anything that reads as unreviewed generated work. |
| **A fair grind with a ladder worth climbing** | Embers earned only by driving; coins earned and, later, bought; the best cars earned by feats and challenges. A higher level is better but never decisive. | Selling speed, loot boxes, energy timers, random car drops, any car or skill sold for money. |

## 3. Core loop

- **30 seconds:** drift through a bend to fill Charge; pick a line (slipstream a rival, take a Supply Gate, or on a hover car the water lane); spend a cell on boost or your car's skill, or save for Unleash; make contact: a takedown pays, a wreck costs about 3 s and you are driving again.
- **5 minutes:** a 5 s intro names this race's Rival and the event's limits ("Epic or below, any drive"); three laps (or the Knockout countdown); results show place, stars, coins, Embers, mastery for the car you drove, progress toward any unlock, a replay of your best takedown and one tip ("lost 2.1 s braking in sector 2").
- **1 hour:** clear most of a district (6 events, about 35 minutes), buy and license a car or a tuning slider, open the next district and its higher level cap, settle a grudge, replay an event for its third star or a medal.
- **Beside the career:** each story chapter (8 missions, about 40 minutes) opens with the matching district and ends with a boss rival. Versus is for a quick race on any track you like, and local play is for friends on the sofa.
- **Across weeks:** level up mastery on the cars you love to open their skill ranks; chase the four unlock-only cars; when an Odyssey Window opens (7 days every 4 weeks), drive its five trials to earn an Odyssey car.

Every one of these feeds another; section 6B is the map that proves there are no dead ends.

## 4. Driving, Charge and Unleash

**Physics (decided):** a rigid body held up by four ray suspensions with a custom tyre model, as in the prototype (`G/scripts/car.gd`). Same code for player and opponents, and for wheeled and hover cars (hover is a set of different numbers and two code branches in the same step, section 4C). Far opponents switch to "rail mode" (moved along the racing line at their speed profile) when more than 120 m (est.) from the player. Physics ticks at 60 Hz on every device; the game sets this on entry and restores it on exit. Impacts are measured the prototype's way: the change of velocity along a contact normal between two steps (`impacted(strength)` in m/s), because contact impulses are not reported by every physics engine.

**Prototype values kept, changed or added.** Prototype values are for the starter car, Blade; other cars set their own in `cars/<id>.json`, inside their level's band (section 4A).

| Rule | Prototype | Design | Change? |
|---|---|---|---|
| Top speed | 60 m/s (216 km/h) | Blade 60 m/s. Level bands: Common 200 to 216 km/h, Rare 212 to 226, Epic 222 to 236, Legendary 232 to 246, Odyssey 240 to 252 | Keep for Blade; bands new |
| Launch, brake, coast | 12, 18, 2 m/s² | same for Blade; bands in section 4A | Keep |
| Steering lock, fade, counter steer | 32 to 6.5 degrees over 50 m/s; assist 0.6, limit 22 | same; counter steer is part of the car, not an assist | Keep |
| Grip, downforce, suspension, mass | 1.5, 0.55, 0.5; 26,000 N/m, 3,200; 1,200 kg | same for Blade; hover values in section 4C | Keep |
| Drift entry | Drift button + steer over 25% above 12 m/s, or lift off with steer 85% above 14 m/s | same (lens asked for 70 km/h; the prototype's lower entry lets hairpins be drifted) | Keep |
| Drift angle held | 18 to 42 degrees | same | Keep |
| Drift ends | below 7 degrees or 8 m/s | same | Keep |
| Drift speed loss | drag 9 m/s² × sin(angle), drive keep 0.8 | tune so a 30 degree drift at full throttle loses at most 3% speed a second and a full drift through the hairpin beats braking | Tune |
| Meter | one meter 0 to 1 | **Charge: 3 cells** (0 to 3) on every car of every level | Change |
| Drift fill | 0.3 a second above 14 m/s and 10 degrees | 0.4 cell a second at 10 to 30 degrees, 0.6 at 30 degrees or more; only above 14 m/s and only while the path turns at least 0.15 rad/s (est.), so weaving on a straight earns nothing | Change |
| Clean exit | none | slide under 5 degrees within 0.4 s of a drift ending: +0.2 cell | Add |
| Near miss | none | passing a car within 1 m above 120 km/h: +0.25 cell | Add |
| Slipstream | none | within 18 m behind and 3 m to the side of a car for 0.8 s: +0.4 cell a second and +4% top speed (est.) | Add |
| Takedown | none | +1 cell | Add |
| Boost | spends 0.5 meter a second; top 75 m/s (+25%); usable in a drift | spends 0.5 cell a second (1 cell per 2 s); top speed × 1.2 (72 m/s for Blade); **not while drifting**; kick 3 m/s and push 11 m/s² kept | Change |
| Skill | none | a triggered skill spends 1 cell at once and has a cooldown; passive skills change the numbers in this table for that car only (section 4B) | Add |
| Unleash | none | with 3 full cells, press Boost and Drift together (touch: an Unleash button appears). 4 s; top speed × 1.3; any contact with a car is a takedown of that car; immune to gadgets and to skill marks; Charge cannot fill; triggered skills cannot be used; empties the meter | Add |

Unleash's "three times the mass" is a contact rule, not a mass change, so handling does not change mid move.

**Collisions:** side contact above 25 km/h of relative speed shoves the lighter car (real physics, masses differ by car; hover cars are lighter and take 15% more shove, section 4C). A rival is taken down when it hits a wall with a velocity change of 13 m/s or more (est.; tuned so 60 km/h into a wall counts), spins past 120 degrees, enters water on wheels, or is touched by a car in Unleash or by a car whose Ion Lance has marked it. The player gets the credit if they touched that rival in the last 2 s or their gadget or skill caused it. **You wreck** when a contact within 40 degrees of your nose changes your velocity by 18 m/s or more (est.; tuned so 85 km/h head on wrecks and 70 km/h does not), or when your wheeled car enters water. Wall grinding only scrubs speed.

**Recovery (replaces the prototype's reset to the last checkpoint):** after a wreck, or a manual reset, the car is placed 30 m back on the racing line at 60% of the line's speed there, ghosted (cannot collide) for 1.5 s, with 0.5 cell of "Second Wind". Skill cooldowns keep running. Total cost about 3 s. Opponents use the identical rule, without the camera.

**Assists** are separate toggles from difficulty: Steering help (up to 15% steer away from a wall within 2 m), Auto brake (up to 40% brake to the line's speed before a bend when you are not braking), Auto accelerate (default on phones).

**Car control contract** (S2 owns `car.gd`; everyone else uses only this): public `throttle`, `brake`, `steer`, `handbrake` (the Drift button), `boosting`, `unleash_pressed`, `skill_pressed`, `input_enabled` (false = driven by code); read-only `charge` (0 to 3), `drifting`, `slide_angle`, `speed`, `unleashed`, `drive_type` (`"wheels"` or `"hover"`), `level` (0 Common to 4 Odyssey), `surface` (name of the surface under the car); methods `spend_charge(cells) -> bool` and `add_charge(cells, source)`; a `rules` dictionary of Charge numbers (defaults equal the table above) that the skills component may change for this car; contact numbers `contact_mass_mult` (1.0) and `wreck_threshold` (18.0) that skills may change for a time; `ghost_until` (time until which the car does not collide with cars); signals `impacted`, `landed`, `boost_started`. The skills component (S18) owns the skill logic and calls only this contract.

## 4A. Car levels and the roster

**The ladder:** Common, Rare, Epic, Legendary, Odyssey. Five levels, no more: each one has a clear job (Common learn, Rare choose a style, Epic gain a skill, Legendary the top of what can be bought or unlocked, Odyssey earned only through challenges, two skills). A sixth level would split the field so finely that event caps stop meaning anything.

**What a level means in numbers.** Every car's stats sit inside its level's band. The band is set by a benchmark: the S2 autopilot drives a clean lap of Saltline Causeway forward with no Charge use and no skill, and the lap time must land inside the level's target.

| Level | Cars | Top speed km/h | Launch m/s² | Tyre grip (wheels; hover × 0.77) | Brake m/s² | Benchmark lap against Common | Skills | Tuning slider (Embers each) |
|---|---|---|---|---|---|---|---|---|
| Common | 4 | 200 to 216 | 11.0 to 12.0 | 1.40 to 1.50 | 17 to 18 | 100% | 0 | 40 |
| Rare | 4 | 212 to 226 | 11.5 to 12.5 | 1.45 to 1.55 | 17.5 to 18.5 | 98% ±0.5 | 0 | 70 |
| Epic | 4 | 222 to 236 | 12.0 to 13.0 | 1.50 to 1.60 | 18 to 19 | 96% ±0.5 | 1 | 110 |
| Legendary | 2 | 232 to 246 | 12.5 to 13.5 | 1.55 to 1.65 | 18.5 to 19.5 | 94.5% ±0.5 | 1 | 160 |
| Odyssey | 2 | 240 to 252 | 13.0 to 14.0 | 1.58 to 1.68 | 19 to 20 | 93.5% ±0.5 | 2 | 160 |

Mass is not banded (1,000 to 1,700 kg); it sets the car's role in contact. Every car has the same 3 Charge cells.

**Why these numbers keep races winnable from below.** One level step is worth at most 2% of lap time (about 1.6 s on a 80 s lap). A skill is capped at 1.5% more on the benchmark with best use, a pair at 2.5% (section 4B). So the whole ladder, Common to Odyssey with skills, spans at most about 9%. Against that: good Charge play (three boosts and one Unleash a lap) is worth about 6 to 8% (est.), and the difficulty bands already span 12% (section 5). In practice: a skilled player one level down beats Pro opponents; two levels down beats Rookie; nobody wins at Legend two levels down. Events cap the level so a car above the event is not allowed (section 5), and going below the cap pays the Underdog bonus, so lower cars stay worth driving all game.

**How a level looks.** On track, level is shown by light geometry, all white, so it stays inside the "only ember, teal and white" rule: Common has the nose light blade and tail ember slit only; Rare adds two sill seams; Epic adds lit rings on the wheel covers or hover pads; Legendary adds a roof spine line, and its boost ribbon is 30% wider; Odyssey adds a slow pulse that travels the seams every 2 s, and its tail slit is split in two (two skills). Opponent nameplates show the level as 1 to 5 white pips. In menus and the garage each level has a colour (Common slate, Rare cobalt, Epic violet, Legendary gold, Odyssey a white that shifts through ember and teal), used only on badges, cards and the garage's showroom light. In the garage each level also has its own entrance: Common and Rare roll in under plain light; Epic and up get a 2 s light sweep; Odyssey cars lower from the ceiling rig on first reveal.

**How a level is obtained:** Common: starter and bought. Rare: three bought, one unlock only. Epic: two bought, two unlock only. Legendary: one bought, one unlock only. Odyssey: only from Odyssey Windows. Details in section 6.

**The roster (16 cars at launch).** All original. None has a grille, round twin lamps, a maker's intake or a badge. Every car has one light blade across its nose, an ember slit across its tail, and one hard crease. Wheels are enclosed in covers with lit rims or blade skirts; hover cars have four visible pad pods.

| # | Car | Level | Drive | Archetype | Top km/h | Launch | Grip | Mass kg | Skills | Route | Look in one line |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Blade | Common | Wheels | Balanced coupe | 216 | 12.0 | 1.50 | 1,200 | none | Starter | low canopy coupe, the full width nose blade the brand is known for |
| 2 | Pip | Common | Wheels | Tiny, nimble | 204 | 12.0 | 1.48 | 1,050 | none | Bought | bubble canopy two seater, short as a hatch, wheel rings pushed to the corners |
| 3 | Bruiser | Common | Wheels | Heavy rammer | 205 | 11.0 | 1.42 | 1,600 | none | Bought | armoured wedge with a bull plate under the blade, six flat panels |
| 4 | Ridge | Common | Wheels | All terrain (off-road grip 0.85, section 4C) | 208 | 11.5 | 1.45 | 1,350 | none | Bought | raised wedge on exposed long-travel arms, a single roof light strip |
| 5 | Vapor | Rare | Wheels | Top speed | 226 | 11.8 | 1.46 | 1,150 | none | Bought | long dart with faired rear wheels and a needle tail |
| 6 | Arc | Rare | Wheels | Grip, track | 214 | 12.4 | 1.55 | 1,100 | none | Bought | wide, low, open cockpit under a halo hoop wing |
| 7 | Skiff | Rare | Hover | Entry hover | 218 | 12.0 | 1.15 | 950 | none | Bought | flat glass-topped teardrop on four round pad pods |
| 8 | Rook | Rare | Wheels | Rammer | 214 | 12.0 | 1.48 | 1,550 | none | Unlock: Knockout feat | slab-sided armoured shuttle with tread-patterned wheel covers |
| 9 | Lumen | Epic | Wheels | Drifter (drift grip 0.24) | 228 | 12.5 | 1.54 | 1,150 | Afterglow | Bought | swept coupe with a long rear deck, seams curling over the arches |
| 10 | Mantis | Epic | Hover | Agile hover | 230 | 12.8 | 1.20 | 980 | Phase Step | Bought | narrow body on four forward-swept pad arms, insect stance |
| 11 | Wraith | Epic | Wheels | Late braker | 234 | 12.6 | 1.56 | 1,150 | Late Apex | Unlock: career | black glass wedge on blade wheels, one thin seam |
| 12 | Cinder | Epic | Wheels | Heavy tank | 224 | 12.0 | 1.52 | 1,700 | Bulwark | Unlock: mastery | wide armoured hull of dark heat-scarred plates |
| 13 | Tempest | Legendary | Wheels | Top speed | 246 | 13.2 | 1.58 | 1,200 | Overdrive | Bought | long cab-forward hyper with a split tail and twin fins |
| 14 | Halo | Legendary | Hover | Flying hover | 240 | 13.0 | 1.26 | 1,000 | Updraft | Unlock: rivals | saucer-flat body with a ring pod circling the tail |
| 15 | Meridian | Odyssey | Wheels | Hunter | 250 | 13.6 | 1.64 | 1,250 | Echo Charge, Ion Lance | Odyssey | long low wedge with one seam from nose to tail, wheels behind blade skirts |
| 16 | Zenith | Odyssey | Hover | Drafter | 248 | 13.8 | 1.28 | 1,000 | Ghostline, Slingshot | Odyssey | thin tall fin over a flat glass hull, pads as four open rings |

Stats here are starting values; S16's benchmark test moves each car inside its band until its lap lands on target. Car names are checked against real models and trademarks before release.

## 4B. Skills

**How skills plug into Charge.** There is one meter. A **triggered** skill costs 1 Charge cell, paid at once, and then has a cooldown; it competes with boost (1 cell = 2 s of boost) and with saving for Unleash. A **passive** skill changes one of the Charge or contact numbers in section 4's table for that car; no passive makes Charge from nothing, it only improves a skill act the driver already performed. During Unleash, triggered skills are locked and passives still apply. Every car has at most one triggered skill, so there is one Skill button.

**Ranks.** Each skill has Rank I (on the car), Rank II (needs mastery level 5 on that car and 250 Embers) and Rank III (needs mastery 10 and 600 Embers). Rank II cuts a triggered skill's cooldown by 15% or raises a passive's number halfway to Rank III. Rank III values are below. Ranks are never sold for money or coins.

**Tells.** Every triggered skill shows a 0.2 s white glyph over the car before it acts, for the player and for opponents alike, and plays its own short sound. A skill's ready state shows as a full Skill button with a white ring; cooldown runs as a closing ring.

**Families** (used for the Odyssey pairing rules): Charge (changes how Charge is earned or spent), Movement (changes where the car can go), Contact (changes what happens on contact).

| Skill | Car | Kind, family | Effect (Rank I; Rank III) | Cost, cooldown | Counterplay | How opponents use it | On screen |
|---|---|---|---|---|---|---|---|
| **Afterglow** | Lumen | Passive, Charge | Clean drift exit pays +0.35 cell instead of +0.2 (Rank III +0.45) | none | Any contact or gadget hit during the drift voids the clean exit; Cold Patches at exits | Drifters (Tallis) chain clean exits and hold cells for Unleash | Exit ribbon snaps off in a white flare; the cell chime adds a note |
| **Late Apex** | Wraith | Passive, Movement | Above 120 km/h brakes 15% harder (18 to 20.7 m/s²); passing a car within 60 m of a braking point pays +0.25 cell (Rank III 20%, +0.35) | none | Cover the inside line into braking zones; gives nothing on fast sweepers | Late brakers (Corvo) dive inside at every heavy braking zone | Twin white brake bars; "+Outbrake" on the HUD |
| **Phase Step** | Mantis | Triggered, Movement | Sidesteps 4 m in 0.25 s toward the steer (left if straight) and is ghosted for 0.4 s: no contact with cars or gadgets; walls stay solid (Rank III cooldown 10 s) | 1 cell, 12 s | Cannot take down or be taken down while ghosted, so it only escapes; a step into a wall is wasted; a Magnet Mine already stuck stays stuck | Dodgers (Wren) step out of Static Nets, mines and rammers | White afterimage left at the start point; car turns translucent |
| **Bulwark** | Cinder | Triggered, Contact | For 3 s: counts as 1.6 × its mass in shoves, wreck threshold 18 to 26 m/s, immune to Pulse Ram and Tow Line (Rank III 3.5 s) | 1 cell, 15 s | Back off for 3 s; contact is still not a takedown (only Unleash or Ion Lance make it one); Static Net and Cold Patch still work | Rammers (Vex, Brask) trigger it when side by side | White hexagon plates flick over the flanks; a heavy thud |
| **Overdrive** | Tempest | Passive, Charge | Boost top speed × 1.24 instead of × 1.2, but a cell lasts 1.7 s of boost instead of 2 (Rank III × 1.25, 1.8 s) | none | It burns cells fast, so it Unleashes less often; cars drafting a boosting Tempest fill slipstream 50% faster | Saves boost for long straights | Teal boost ribbon 40% longer and forked |
| **Updraft** | Halo | Triggered, Movement | Pads surge: lifts 2.5 m for 1.2 s at current speed with 40% steering; clears cars, ground gadgets (Cold Patch, laid mines), kerbs and the one marked Updraft gap per place (Rank III cooldown 12 s) | 1 cell, 15 s | Static Net and Pulse Ram still hit it; cannot take down or be taken down in the air; the landing spot shows a white ring 0.4 s early and a rival can sit on it; disabled under roofs | Uses it over traps and on the Updraft gap | Pads flare white; a ring on the road below |
| **Echo Charge** | Meridian | Passive, Charge | When its Unleash ends, 0.5 cell returns; each takedown during that Unleash returns 0.25 more, to at most 1 cell (Rank III 0.75 base, same cap) | none | Stay away from it during Unleash, as from any Unleash; deny it takedowns | Hunts takedowns during Unleash at Pro and Legend | Tail slits glow ember as the cell refills |
| **Ion Lance** | Meridian | Triggered, Contact | A white line scans 60 m ahead, 3 m wide, in 0.3 s; the first car hit is marked for 3 s; Meridian's next contact with that car in those 3 s is a takedown (Rank III cooldown 17 s) | 1 cell, 20 s | The marked car gets an ember outline and a warning tone: brake, swerve, Phase Step, drop a Decoy (it takes the lance) or Unleash (immune); misses through walls; a miss still costs the cell | Hunters at Pro and Legend; Rookie opponents never aim it at the player | The scan line, the target's ember outline and a countdown pip |
| **Ghostline** | Zenith | Passive, Charge | Slipstream reaches 26 m behind and 4 m to the side (from 18 and 3) and fills +0.55 cell a second (from 0.4) (Rank III 30 m, +0.6) | none | Weave to break the draft; worth nothing while leading | Sits in the draft of the leader | Slipstream streaks start earlier and run longer |
| **Slingshot** | Zenith | Triggered, Movement | Usable within 1.5 s of leaving a slipstream: +12 km/h at once and +8% top speed for 2.5 s; not while boosting (boost may follow) (Rank III 3 s) | 1 cell, 18 s | Deny the draft; the glyph tell lets the car ahead block; useless when leading | Pulls out of the draft on straights to pass | Teal slingshot arc from the car ahead to Zenith's nose |
| **Static Skin** (held back) | next Odyssey car | Passive, Contact | Absorbs the first gadget hit each lap | none | Hit it twice; skills still work on it | Leaders | White shell flicker |
| **Rebound** (held back) | next Odyssey car | Passive, Movement | Recovery places it 20 m back at 70% line speed instead of 30 m at 60% | none | Make it crash less | Aggressive drivers | Brighter respawn trail |

Static Skin and Rebound are designed and balanced on paper but ship with the first Odyssey car added after launch; they are in `skills/skills.json` with `"enabled": false` so nothing earned points at them.

**Odyssey pairs.** An Odyssey car pairs one passive with one triggered skill, from different families, and never two Charge family skills. That gives one button and two different jobs. Meridian (Echo Charge, Charge + Ion Lance, Contact) is a hunter: it Unleashes slightly more often and can make one takedown outside Unleash, but each needs contact a rival can see coming. Zenith (Ghostline, Charge + Slingshot, Movement) is a chaser: strong behind, almost nothing in the lead, which works against runaway wins. Banned pairs and why: Overdrive with Echo Charge (a boost and refill loop), Bulwark with Ion Lance (a hunter that cannot be stopped), Phase Step with Updraft (two buttons), Ghostline with Afterglow (Charge from everywhere). A pair is accepted only if the benchmark lap gain is at most 2.5% and, in a 20 race AI simulation, its takedowns per race are at most 1.3 times the field average.

**Fairness rules for skills.**
- **Time attack:** skills off for medals ("Pure", the default and the only board that pays). An "Open" board keeps a skills-on best time per variant, with no medals, no payout and no ghost slot.
- **Circuit, Knockout, Grudge, daily challenges, Odyssey trials:** skills on.
- **Daily Run:** a loaner car of the day for everyone, so everyone has the same skill.
- **Opponents by difficulty:** Rookie uses a triggered skill on 50% of chances with 1 s hesitation and never aims a Contact skill at the player; Pro 80% with 0.4 s; Legend every good chance with 0.2 s, and plans cells around Unleash. Opponents pay the same cells and cooldowns as the player.
- **Caps:** one skill at most 1.5% of benchmark lap time, a pair at most 2.5%; no skill changes top speed outside boost or Slingshot; every triggered skill has a tell; Unleash beats every skill mark.

## 4C. Hover cars

**What they are:** four hover cars (Skiff, Mantis, Halo, Zenith), one at each level from Rare up. They float on four pads, slide more, hold drift angles more easily, ignore bumps and cross water, but brake less hard and lose shoving matches. They drive the same Charge rules as wheeled cars.

**Handling numbers, on top of the ray suspension.** Values for Skiff; other hover cars scale inside their level band.

| Number | Wheels (Blade) | Hover (Skiff) | Effect |
|---|---|---|---|
| Ray reach (rest length + wheel radius, or hover height + pad reach) | 0.45 + 0.36 = 0.81 m | 0.70 + 0.60 = 1.30 m | rides 0.55 m above the road (wheeled clearance 0.15 m) |
| Spring, damping | 26,000 N/m, 3,200 | 15,000 N/m, 2,400 | soft float, bumps up to 0.4 m absorbed without leaving the ground |
| Lateral grip (`tyre_grip`, `grip_stiffness`) | 1.50, 0.55 | 1.15, 0.40 | slides earlier in fast bends |
| Drift entry speed, drift grip, drift drag | 12 m/s, 0.20, 9 m/s² | 9 m/s, 0.28, 5.5 m/s² | easier to start, loses less speed |
| Full drift angle, drift yaw response | 42 degrees, 9 | 48 degrees, 11 | holds bigger angles, turns in quicker |
| Brake | 18 m/s² | 15 m/s² (air brakes) | brakes about 6 m earlier from 200 km/h |
| Downforce at top speed | 0.5 | 0.25 (ground effect) | less grip at top speed |
| Air gravity | 1.4 | 1.1 | about 20% longer on the same jump, lands without a bounce |
| Shove received | 1.0 | 1.15 and lighter mass (950 to 1,000 kg) | loses side checks |
| Drive force applied | at each contact patch | at the centre of mass height | no pitch under throttle |
| Off the edge of a drop | falls | pads reach 1.3 m, so 0.3 s longer before falling | small mercy, not flight |

**Surfaces** (from collision mesh material names; Ridge has its own off-road row):

| Surface | Wheels grip × / drag m/s² | Ridge | Hover grip × / drag |
|---|---|---|---|
| `road_` | 1.0 / 0 | 1.0 / 0 | 1.0 / 0 |
| `kerb_` | 0.95 / 0, a bump | same | 1.0 / 0, no bump |
| `gravel_` | 0.7 / 3 | 0.85 / 1.5 | 0.9 / 0.5 |
| `grass_` | 0.6 / 4 | 0.8 / 2 | 0.9 / 1 |
| `water_` | wreck (reset) | wreck | 0.8 / 0 |

**Better and worse.** Better than wheeled: bumpy and off-road sections, water lanes, long sweeping drifts (more Charge from drifting), jumps, Supply Gates placed on rough ground. Worse: heavy braking zones, tight chicanes, top speed bends, side checks and Pulse Ram, Knockout pack fights. Wheeled cars are the safer choice in Knockout and at Kiln; hover shines at Saltline and Terrace.

**Collisions and takedowns.** Same wreck threshold (18 m/s) and same takedown rules. A wheeled car shoved into a water lane is wrecked (a takedown for whoever touched it in the last 2 s), so hover cars fighting near water have a weapon wheeled cars lack; wheeled cars win shoving everywhere else.

**How tracks account for them.** Each place has at least one hover lane (water or rough ground a wheeled car cannot use) and at least one wheeled sector (a hard braking chicane on high grip asphalt). A hover lane may gain at most 0.8 s a lap against the road line; the Updraft gap (Halo only) at most 0.5 s. Hover lanes are listed in `track.json` (`hover_lanes`), are in bounds for hover cars only, and are marked by lines of white light posts that a wheeled driver reads as a wall. Events can require a drive type ("Hover only", "Wheels only"); if you own no car that fits, you get a loaner (section 5).

**Look and sound.** No wheels: four pad pods with a white emissive ring underneath that lights the road (physical light, so it shows on wet asphalt); pads tilt with steering; dust, spray or rain is blown outward under the car (particles, Medium tier and up; Low shows a static light pool). No heat shimmer or screen distortion. Sound: a turbine whine pitched by speed, a low hum pitched by pad compression, and an air shear hiss instead of tyre squeal in drifts; a soft pressure thump on landing.

**What the physics code must add (still one car script).** In `car.gd`: an export `drive_type` (`"wheels"` or `"hover"`) and an export group "Hover" (hover height, pad reach, hover grip scale, shove scale); in the suspension step, use hover reach for the ray length when hovering, apply drive force at the centre of mass height, skip the per-wheel brake split, and multiply lateral grip and add drag by the surface under each ray (surface name read from the collider's material and looked up in `hover/surfaces.json`, which covers wheels too); a water check that wrecks wheeled cars; side shove scale in the contact rule. The pad maths lives in `hover/hover_pads.gd` (S17), a helper the car calls from its suspension step, so S2 adds only the hook. Same four rays, so the physics cost does not change.

## 4D. Car rating, upgrades and the driver (the owner's call, 2026-12-15)

**Upgrades make a car better; tuning only trades.** Every car has four parts: Engine, Tyres, Brakes and Body, each with five stages. Stage 0 is the car as sold. All four at stage 5 is "Fully upgraded" and takes about 3.5% off the benchmark lap: a fully upgraded car sits close to a stock car two levels up, so a favourite early car stays useful without replacing the ladder. Each stage costs coins and, from stage 3, Embers; prices rise with the stage and the car's level and live in `economy/data/prices.json`. Upgrades are never sold for real money. Tuning sliders stay as they are.

**Car rating.** One whole number from 100 to 999, worked out from the car's benchmark lap with its current upgrades (`balance/`), never typed in by hand. Faster car, higher number. Shown wherever a car is shown: garage, race set up, rival card, versus, results.

**Race rating.** Every story mission and career event has a fixed difficulty and a recommended rating. **The player cannot change the difficulty in Story or Career**; Quick race and Versus keep the choice. The opponents are set to the race's rating, never to the player's car, so upgrading always helps.

**What the player sees before a race:** the race's rating, their car's rating beside it, and the difference in words as well as colour, so nobody depends on colour alone:
| Your car against the race | Colour | Words |
|---|---|---|
| at or above | green | "Ready" |
| up to 40 below | amber | "Harder in this car" |
| more than 40 below | red | "Much harder in this car" |
Below the recommended rating the race can still be started and still be won. Under the words, one useful next step: "Upgrade" when stages are left, with the rating it could reach; when the car is fully upgraded, "Fully upgraded: choose a stronger car", with the cars they own that fit.

**Someone is driving.** Every car with a cabin shows a driver: race suit, gloves, closed helmet with a dark visor, so no face is needed. Hands turn the wheel with the steering, the head looks into the bend and toward a close rival, the body leans with braking and cornering and jolts on a hit. The player's suit and helmet take their car's colours; each of the ten drivers has their own helmet. Cars with black glass show at least a silhouette. The driver costs little: fewer triangles and no animation on distant cars.

## 5. Rivals, modes and difficulty

**Roster:** ten invented drivers in `rivals/roster.json`, each with a name, a style, short text lines (no voice at first) and a **signature car per level**, so the drivers grow with the career and you see unlock-only and Odyssey cars in their hands before you can earn them:

| Driver | Style | Common | Rare | Epic | Legendary | Odyssey |
|---|---|---|---|---|---|---|
| Vex | Rammer | Bruiser | Rook | Cinder | Tempest | Meridian |
| Sable | Blocker | Blade | Arc | Wraith | Tempest | Meridian |
| Kite | Slipstreamer | Pip | Vapor | Lumen | Tempest | Zenith |
| Marrow | Gadget user | Pip | Skiff | Mantis | Halo | Zenith |
| Tallis | Drifter | Blade | Arc | Lumen | Tempest | Meridian |
| Dune | Dirt specialist | Ridge | Skiff | Mantis | Halo | Zenith |
| Wren | Dodger | Pip | Skiff | Mantis | Halo | Zenith |
| Brask | Rammer | Bruiser | Rook | Cinder | Tempest | Meridian |
| Ilse | Clean racer | Blade | Arc | Wraith | Tempest | Meridian |
| Corvo | Late braker | Blade | Vapor | Wraith | Tempest | Meridian |

Names are checked against real public figures before release.

**Grudge rules:** each driver holds a grudge score from 0 to 100 against you. +25 when they take you down, +15 when you take them down, +5 when they finish directly ahead of you, −10 for each race you share without contact. In each district, the driver with the highest score of 50 or more is **your Rival**, named in the 5 s intro with your record ("Vex 3, you 1"). At Pro and Legend your Rival aims at you first (side checks, gadgets, Contact skills) and drives at the top of its difficulty band, never beyond. Taking your Rival down pays double coins and Embers. Beating them in a Grudge match settles it: their score drops to 0, you win their paint scheme (never sold), and the settled count rises; five different drivers settled unlocks Halo. A settled driver can build a new grudge; settling them again pays but does not count twice toward Halo.

**Event rules.** Every event has three settings, shown on its card and in the intro:
- **Level cap:** the highest level allowed. You may bring any car at or below it.
- **Drive rule:** Any, Wheels only or Hover only.
- **Skills:** on, except Time attack medals (Pure).

The opponents are set by the event, never by what you own: the field drives the cap level and one level below, using each driver's signature car (on phones 6 cars: 3 at the cap, 2 one below, plus your Rival at the cap). **Underdog bonus:** +25% coins and Embers for each level your car is below the cap, at most +50%. **Loaner:** if you own no car that meets an event's rules, the event offers a loaner one level below the cap of the right drive type; a loaner pays × 0.8, earns no mastery and no Underdog bonus.

**Career:** 5 districts of 6 events (3 Circuit, 1 Knockout, 1 Time attack, 1 finale Circuit against that district's Rival), up to 3 stars each, 90 in all. A district opens at 10 stars from the one before. Caps: District 1 Common, 2 Rare, 3 Epic, 4 Legendary, 5 Odyssey. From District 2 each district has one Hover only and one Wheels only event. Winning a district's finale "clears" it.

**Modes:**
- **Circuit:** 3 laps, gadgets on. Grid: 6 cars on phones, 12 on Mac and PC. Star 1: finish in the top half of the grid (clears the event). Star 2: win. Star 3: the event objective ("2 takedowns", "no wrecks", "beat your Rival", "win with a car below the cap").
- **Knockout:** 6 cars on every device, 5 laps. Each time the leader completes a lap, last place is out; that car sees a warning 3 s before. Win by being the last car left.
- **Time attack:** solo, 3 laps, no gadgets, start with 1 cell, skills off for medals. Race your best ghost and the next medal's ghost: Bronze, Silver, Gold, Unleashed (the developer's time, set with a car at the cap). No fail state. The Open board is described in section 4B.
- **Grudge:** best of 3 short sprints, you against your Rival, one to one, on existing tracks, at the district's cap.
- **Daily Run:** one event built from the date, works offline, pays once a day, driven in a loaner car of the day (any car from Common to Legendary, including unlock-only cars, as a taste).
- **Odyssey trial:** the events of an open Odyssey Window (section 6A).
- **Story missions:** chase, escape, takedown targets, time gates, escort, drift trials and boss rivals (section 5A).
- **Versus:** any of the race modes above as a quick race with full setup against computer drivers (section 5B).
- **Local:** split screen with 2 to 4 people on one device (section 5B).
- **Online:** shown as "Coming soon"; designed in section 5B.

**Career, story and versus compared:** the career is the main ladder (stars, districts, level caps, the best payouts). The story is a fixed sequence of hand-made missions with bosses and scenes. Versus is free choice, with half pay and no progress apart from mastery and feats.

**Gadgets** come from Supply Gates (two per lap, four canisters each). You hold one at a time. Odds depend on place as a share of the grid: leaders get defence, the middle attack, the back catch up. Nothing hits the leader from across the track. Gadgets and skills meet as the skill table says: a Decoy takes an Ion Lance, a ghosted Phase Step passes through mines and nets, Updraft clears ground gadgets but not Static Net, Bulwark ignores Pulse Ram and Tow Line.

| Gadget | Effect | Counter | Grid share |
|---|---|---|---|
| Cold Patch | 6 m frost puddle, 60% less grip for 1.2 s (hover cars 40% less) | Cross without steering | front 40% |
| Magnet Mine | arms after 1 s, sticks to next car, spins it 2 s later | Steer sharply 3 times, or touch a car to pass it on | front 50% |
| Static Net | forward, 120 m; first car hit loses 35% speed for 2 s | Swerve; boosting through halves it | middle 35 to 75% |
| Pulse Ram | 8 m shockwave shoves cars sideways | Hold brake to take half | middle 35 to 90% |
| Tow Line | hooks a car up to 40 m ahead: pulls you 1.5 s, slows them 10% | Drift past 25 degrees | back 50% |
| Decoy | a copy of your car for 4 s that draws mines, nets, Ion Lances and rivals | It shimmers and casts no shadow | 25 to 75% |
| Spare Cell | +1 Charge cell | none | back 40% |

**Difficulty** (`ai/tuning.json`):

| | Rookie | Pro | Legend |
|---|---|---|---|
| Pace against a clean reference lap in its own car | 88 to 92% | 97 to 100% | 102 to 104% |
| Mistakes | 1 per 40 s | 1 per 90 s | 1 per 180 s |
| Aggression | never targets you | side checks you | hunts takedowns, drops Cold Patches at corner entries |
| Skill use | 50% of chances, 1 s late, no Contact skills at you | 80%, 0.4 s late | every good chance, 0.2 s late |
| Catch up | ±6% of pace | ±3% | only slows drivers more than 8 s ahead, by up to 3% |
| Assists on by default | Steering help, Auto brake | Steering help | none |
| Payout multiplier | × 0.8 | × 1 | × 1.3 |
| Counts for Odyssey trials and the Rook feat | no | yes | yes |

Catch up only changes line choice and braking margin; no opponent ever exceeds its car's top speed or grip. The player's help is visible: gate odds, slipstream, Second Wind, Underdog bonus.

## 5A. Story mode: The Ten Seats

**Premise (original, one paragraph):** the city's night circuit is run by ten drivers, each holding a Seat: the right to choose where and when the circuit races. You are a nobody who takes Vex down in a street race you were never invited to. The win earns you a grudge, a crew radio and a way in. To take a Seat, you beat its holder on their own ground. Nobody dies and nobody is a gangster. It is a sports rivalry with pride on the line and a city that watches. The finale is a race for the tenth Seat against the driver who held it longest.

**Prologue: "The borrowed night"** (the owner's idea, 2026-12-15: let a new player taste a top car and a grand track first, then return to normal with a story that leads there). First launch only, about four minutes, built in `prologue/`:
1. *Who you are.* You work nights at the garage that looks after the Seat holders' cars: you wash them, warm them up and drive them to the grid. You never race them. A short scene at the garage, with the crew chief (Marrow) on the radio.
2. *Why you drive.* Tonight a holder has not shown up, and the circuit does not run with an empty grid slot. Marrow: take one to the line and keep it clean. You choose one of three real cars: Lumen (Epic), Tempest (Legendary) or Meridian (Odyssey), each shown in 3D with one line on how it drives.
3. *The race.* Two laps of Lowtide at night against Seat holders, Sable ahead. The radio teaches one thing at a time, when it is needed: steer and brake, drift for Charge, boost, then Unleash on the last lap. No scripted loss and no scripted wreck: the player can win, and the ending answers the place they earned.
4. *Why it ends.* The holder's car goes back on its stand before dawn. The city saw the drive, and Vex did too: a car washer in a borrowed seat. Vex says: do it in your own car, if you have one. You do: Blade, the Common car in the corner of the same garage.
5. *Where it leads.* Vex races at Saltline tomorrow. Nobody invites you. That is chapter 1, mission 1, "Uninvited", and the game carries on there directly.
The borrowed car earns no coins and stays locked, shown in the garage as "Driven once". Any button held for 0.5 s skips a scene; "Skip the prologue" leads to the same last scene, so the story still makes sense. It can be replayed from Story.

**Structure:** 5 chapters, matching the 5 districts and their level caps, with 8 missions each (40 in all, 6 required and 2 optional per chapter). Every mission has 3 stars. Each chapter centres on two of the ten drivers, whose grudge scores the story drives:

| Chapter | Cap | Places | Drivers | Boss |
|---|---|---|---|---|
| 1 Uninvited | Common | Saltline, Kiln | Vex, Wren | Vex |
| 2 Crew | Rare | Kiln, Terrace | Marrow, Dune | Marrow |
| 3 Heat | Epic | Spire Heights, Saltline | Kite, Tallis | Tallis |
| 4 Seats | Legendary | Vault Line, Terrace | Brask, Corvo, Ilse | Corvo |
| 5 The Tenth | Odyssey (loaners provided) | Mirefield, Spire Heights | Sable, all ten | Sable |

**Mission types** (each built from the race rules plus one objective script):

| Type | Goal | Fail | Stars 2 and 3 |
|---|---|---|---|
| Race | finish first | not first | margin, no wrecks |
| Chase | take down one target car before the end of the Sprint layout | the target finishes | time left, takedown during Unleash |
| Escape | reach the end of the Sprint ahead of 3 hunters, or survive 90 s | wrecked twice, or a hunter passes you at the line | no wrecks, a Charge goal |
| Takedown targets | take down 4 marked cars within 3 laps | time runs out | fewer laps, each with a different cause |
| Time gates | reach each gate before its timer runs out; each gate adds time | the timer reaches 0 | seconds left |
| Escort | keep a slow crew pod (a rail car, 80% pace) unwrecked to the finish while hunters attack it; your contacts shove the hunters | the pod is taken down 3 times | pod undamaged, hunters taken down |
| Drift trial | fill 9 cells from drifting in one lap | lap ends | 12 cells, all exits clean |
| Boss | best of 3 against the chapter boss in their signature car; the boss uses its skill at Legend timing and has one scripted move per heat (a gadget it always holds, a shortcut it always takes) | lose 2 heats | win 2 to 0, takedown the boss |

**Unlocking:** chapter `n` opens when career district `n` opens. Inside a chapter, missions open in order. The 2 optional missions open after the third mission, and the boss opens after the 6 required ones. Every mission offers a loaner when you own no car that meets its cap and drive rule (section 5). Each mission has a fixed difficulty and a recommended rating that the player cannot change (section 4D); payouts use that difficulty's multiplier.

**What it pays and feeds:** missions pay like a Circuit win of the same district on first completion (600 × the district multiplier), plus 150 coins and 5 Embers per new star; replays pay half. Beating a boss settles that driver's grudge (it counts toward Halo, section 6) and grants their paint. Beating the chapter 5 boss grants the "Tenth Seat" light blade tint, a cosmetic that is never sold. Missions count toward mastery and toward feats; Knockout wins do not, because missions are not Knockouts. Story scenes introduce each skill: the first time a mission uses a car with a skill, a 10 s prompt shows it.

**Telling it cheaply but well:**
- **In-engine scenes** (5 to 20 s) use only cars, places and light: no human faces or bodies to animate. Drivers are shown by their car, its light blade and how it moves. That costs nothing extra to make and stays within the "no faces" art scope.
- **Radio lines as text:** before and during missions, short lines (at most 12 words) appear beside a driver portrait. Two to six lines per mission, never during a hard braking zone.
- **Stills:** one painted still per chapter intro and per boss win (10 in all), made in the game's own style and checked against the quality bar.
- **Skippable:** every scene, after the first viewing with any button and always with a 0.5 s hold. Radio text can be switched to "Off" or "Before race only". Nothing in the story is required to understand the career.

## 5B. Versus, local play and online

**Versus (quick play against computer drivers):** full setup on one screen with sensible defaults, ready to race in two taps.
- **Mode:** Circuit, Knockout, Time attack, Grudge sprint, Takedown targets.
- **Track:** any place, layout, direction and light you have raced once in career or story. All 36 variants are in every base pack; optional packs only add detail.
- **Field:** 1 to 11 opponents (phones 5), drivers random or chosen, and their cars' level.
- **Cars:** "My garage" (your owned cars, every rule as in career) or "Showroom" (any car, including locked ones, to try; pays nothing).
- **Fairness setting:** Open (cars as they are), Capped (a level cap, as in career) or Balanced (every car's stats scaled to the Epic band, the same as the benchmark lap; skills kept).
- **Skills:** on or off. **Gadgets:** on or off. **Difficulty:** Rookie, Pro or Legend. **Laps:** 1 to 10.
- **Pay:** My garage with no Balanced setting pays half of the career payout and gives mastery and feats (Rook's Knockout wins count at Pro or Legend). Showroom and Balanced pay nothing. No stars.
- **Quick race pay (set until the owner says otherwise):** a Quick race in your own car pays like Versus "My garage", half of the career payout with mastery and feats and no stars, from 3 laps up (Knockout always); a shorter one, or one in a borrowed car, pays nothing, so repeating the easiest Quick race never out-earns the career per minute.

**Local play (split screen):**

| Device | Players | Tier used | Cars in race | Frame target |
|---|---|---|---|---|
| Phone | 1 (no split screen: views would be too small to read) | — | — | — |
| Tablet, 8 inches or more, Medium-class chip | 2, side by side in landscape | Low | 6 | 60, with Auto resolution per view |
| Mac and PC | 2 | High | 8 | 60 |
| Mac and PC | 3 or 4 (quarters; with 3, the fourth quarter shows the race map) | Medium | 8 | 60 |

- **What is reduced in split screen:** one shadow cascade per view, probes only for reflections, particles at half, draw distance one step nearer, no takedown inset, no slow motion on wrecks or photo finishes (one player cannot slow the others; the wreck camera still orbits at real speed during the reset), loose parts at the Low cap, opponents beyond 80 m on rails.
- **Input:** a join screen where each player presses a button on their device. Gamepads: one per player, any mix. Keyboard: up to two players (left set WASD, Q, E, Space, Shift; right set arrows and the keys next to them, set in settings). Touch: the tablet owner plays by touch on their half and a second player uses a gamepad. Each player keeps their own assists and trigger settings for the session.
- **Cars and fairness:** guest players drive from the host's garage. The default is Balanced with skills on; Open and Capped are offered. A catch up handicap (Off, Light, Strong) gives trailing humans the Rookie catch up rule. Computer drivers fill the rest of the grid.
- **Pay:** local races pay nothing and count no feats, so local play cannot be used to farm, but the host's car gains mastery.
- **Same room play on separate devices:** not at launch. It is the online system on a local network (discovery instead of matchmaking), so it arrives with online for little extra work.

**Online (shown in the game as "Coming soon", designed now):**
- **Approach:** a server-authoritative simulation with client prediction for your own car and interpolation for the others. Lockstep determinism is ruled out because the engine's physics is not deterministic across phones, Macs and PCs. The server (later, a headless build of the same game) runs the same race code. Clients send inputs and receive snapshots at 20 Hz. The local car is reconciled to the server by replaying stored inputs.
- **What must be serialisable today:** each car's input per tick (throttle, brake, steer, handbrake, boost, unleash, skill, gadget) as one small structure. Each car's state: transform, velocities, Charge, boosting, drift state and angle, Unleash timer, skill cooldown and active effect, ghost timer, damage stage, lap and progress `s`. The race state: phase, timers, places, Knockout eliminations, gates and gadgets in the world (kind, position, owner, timer), and the race's random seed. Everything random draws from the race's seeded random number generator, never from a global one or the wall clock.
- **Bots fill in:** a lobby that is not full when the countdown starts fills its empty slots with the ten rival drivers at the lobby's chosen difficulty. If a human drops mid race, the same driver controller from `ai/` takes over that car where it is, with its Charge, damage and place intact, and its nameplate shows a small bot mark. If the human returns within 30 s, they take it back. Bot-driven results pay the human nothing.
- **Lobby and matchmaking outline:** private lobbies by 6-character code. Public matchmaking by bracket: level cap (or Balanced), skills on or off, region. 2 to 12 seats (phones 6). Profiles with `flags.admin_used` or `flags.clock_jump` are matched only with each other. Online uses Capped or Balanced only, never Open.
- **What must be true of today's code so online can be added later:** see the follow-ups in section 11. In short, cars are driven only by the input structure, car and race state can be saved and restored in one call, no gameplay runs outside the physics tick, car ids are slots (`p1` to `p4` and driver ids), not one hard-coded `"player"`, and any car can switch between human and AI control mid race.

## 6. Economy and progression

**Two resources:**
- **Coins:** earned by racing, daily challenges and Odyssey trials. Later they can also be bought with real money. Spent on the coin price of bought cars and on cosmetics.
- **Embers:** the grind-only resource. Earned only by driving; never sold, never granted by any purchase, never converted from coins. Spent on car licences, tuning sliders, skill ranks and Forged finishes.

Two more things are earned only by play and spent automatically: **mastery** (per car, levels 1 to 10, from driving that car) and **stars** (per event). Neither can be bought.

**Mastery:** a car earns mastery points when you drive it: 1 per Charge cell filled, 3 per takedown, 5 per podium, 2 per lap. Levels at 40, 100, 180, 280, 400, 540, 700, 880, 1,050 and 1,200 points; level 10 takes about 3.5 hours in one car (est.). Each level gives a cosmetic for that car (decals at 2, 4, 6; light tints at 3, 7; a mastery wrap at 10). Mastery 5 and 10 open skill Ranks II and III. Three cars at mastery 10 unlock Cinder. Loaners earn no mastery.

**The three routes to a car.** Every car is on exactly one route.

| Route | Cars | What it takes |
|---|---|---|
| **Bought** | Pip, Bruiser, Ridge, Vapor, Arc, Skiff, Lumen, Mantis, Tempest (Blade is the free starter) | Coin price plus an Ember licence, both in the table below. Money can only ever pay the coin half. |
| **Unlock only** (cannot be bought with anything) | Rook: **win 5 Knockout events at Pro or Legend** (mode feat). Wraith: **win the District 4 finale** (career). Cinder: **reach mastery 10 with any 3 cars** (mastery). Halo: **settle grudges with 5 different drivers** (rivals). | The condition only; no coins or Embers. The garage shows progress ("Knockout wins 3 of 5"). |
| **Odyssey** | Meridian, Zenith | Finish all five trials of that car's Odyssey Window (section 6A). Never sold, never unlocked any other way. |

**Prices** (coins, Ember licence):

| Car | Level | Coins | Embers |
|---|---|---|---|
| Blade | Common | starter | none |
| Pip | Common | 4,000 | 60 |
| Bruiser, Ridge | Common | 5,000 each | 80 each |
| Vapor | Rare | 10,000 | 180 |
| Arc | Rare | 11,000 | 200 |
| Skiff | Rare | 12,000 | 220 |
| Lumen | Epic | 22,000 | 450 |
| Mantis | Epic | 24,000 | 500 |
| Tempest | Legendary | 50,000 | 1,200 |
| All bought cars | | 143,000 | 2,970 |

**Other sinks:**

| Item | Coins | Embers | Other gate |
|---|---|---|---|
| Tuning: each car's 3 trade-off sliders (grip against drift, top speed against acceleration, weight against agility; each ±3%, never beyond the level band) | none | per slider: Common 40, Rare 70, Epic 110, Legendary 160, Odyssey 160 | own the car |
| Skill Rank II, Rank III | none | 250, 600 | mastery 5, 10 on that car |
| Paints, wraps, light blade tints, horns, drift ribbon shapes (about 160 items) | 300 to 5,000 (about 240,000 in all) | none | none |
| Forged finishes (40 metal and glass finishes) | none | 300 each | the car at mastery 3 |
| Mastery cosmetics, Rival paints, Odyssey paints | not sold | not sold | earned only |

Totals: all licences 2,970 Embers, all tuning 4,560, all skill ranks 8,500, all Forged finishes 12,000: about 28,000 Embers in all, so Embers keep a use for about 100 hours of play.

**Earning:**

| Source | Coins | Embers |
|---|---|---|
| Circuit place 1 to 8+ | 600, 450, 350, 280, 220, 170, 130, 100 (12-car grid: places 9 to 12 pay 100) | podium +3 |
| District multiplier | District 1 × 1.0, 2 × 1.15, 3 × 1.3, 4 × 1.45, 5 × 1.6 | same |
| Difficulty multiplier | Rookie × 0.8, Pro × 1, Legend × 1.3 | same |
| Underdog bonus | +25% per level below the cap, at most +50% | same |
| Loaner | × 0.8, no Underdog bonus | same |
| Takedown | 40 (Rival 80) | 2 (Rival 4) |
| Full Charge cell earned by drifting | none | 1 (at most 12 a race) |
| Each new star (first time) | 150 | 5 |
| Time attack medal (first time, Pure) | Bronze 150, Silver 250, Gold 400, Unleashed 800 | 5, 10, 15, 30 |
| Daily challenge (3 a day, built from the date; some ask for a level, a drive type or an underdog win) | 200 each | 5 each |
| Daily Run | 500 once a day | 10 |
| Grudge win | 500 | 15 |
| Odyssey trial (each of 5) | 1,000 | 25 |
| All five trials | the Odyssey car | 100 |
| All five trials again for a car you own | 5,000 and an Odyssey paint | 150 |
| Story mission (first completion) | 600 × district multiplier, plus 150 a new star | 5 a new star, boss win 20 |
| Story mission replay | half | half |
| Versus, My garage | half of the career payout | half |
| Versus Showroom or Balanced, local play | none | none |

**A 20 minute session** (about four events plus menus, est.): 3,500 to 4,700 coins and 60 to 100 Embers for a new player at Pro in District 1; about 5,000 coins and 100 Embers in District 4.

**A new player at Pro, worked through** (est., to be checked by S8's simulated sessions):

| Point | Earned so far | Owns | Unlocked and progress |
|---|---|---|---|
| **1 hour** | about 11,000 coins, 230 Embers (including one day's dailies and Daily Run) | Blade, Pip, Ridge; one tuning slider on Blade; about 2,000 coins and 50 Embers left | District 1 at 15 stars, District 2 (Rare cap) open and raced as an underdog for +25%; Blade mastery 4; first Rival named; has driven a Rare and an Epic as Daily Run loaners |
| **5 hours** | about 65,000 coins, 1,250 Embers | plus Bruiser, Vapor, Skiff, Lumen (58,000 coins and 1,070 Embers spent on cars), three tuning sliders, a few paints | Districts 1 to 3 cleared, District 4 open; Rook unlocked or close (about hour 4 to 6); one grudge settled (Rival paint); Blade mastery 8, Lumen 2; Odyssey trials now open to them |
| **20 hours** | about 300,000 coins, 5,600 Embers | every bought car including Tempest (about hour 12), plus Rook, Wraith (District 4 finale, about hour 10 to 12) and Cinder (third car at mastery 10, about hour 15 to 18); tuning on 5 cars; Afterglow at Rank III, Phase Step at Rank II; about 120,000 coins of cosmetics | District 5 under way; 3 of 5 grudges settled toward Halo; one Odyssey car if a window opened during their weeks of play and they drove its five trials, the other still to come |

**A paid game: what it may still sell.** Unleashed is sold for a one-time price, so the player has already paid. Anything sold afterwards must feel like more game, not like getting back what the price should have included. The owner's earlier decision stands: coins can be bought later, Embers never. My recommendation, for the owner to decide:
- **The launch price buys everything in the launch game:** all 16 cars are reachable by play, all places, story, versus and local play. Suggested price range is 14.99 to 24.99 in US dollars on desktop and 4.99 to 9.99 on phones (the owner sets it).
- **The coin purchase path is built (the admin "simulate store purchase" already tests it) but switched off at launch.** In a paid game, selling coins reads as double charging, and reviews punish it. Switch it on only if the owner decides to, and then only as a small "time saver" with a visible cap (at most 20,000 coins a week).
- **Sell later:** cosmetic packs (paints, wraps, horns, light tints made for the pack, never the earned ones) and expansions (a new place with its story chapter and 2 new cars, each with its own coin and Ember licence or unlock condition, so expansion cars are still earned). A soundtrack and art book pack on desktop.
- **Never sell:** see the next paragraph.

**What real money could buy later (if the owner switches it on):** coin packs and cosmetic bundles only. Coins pay only the coin half of a bought car, so money can shorten the coin wait but never the Ember licence. Real money can never buy Embers, licences, tuning, skills, skill ranks, mastery, stars, medals, district unlocks, event skips, unlock-only cars, Odyssey cars, Odyssey trials, Charge or gadgets. Races stay fair: performance comes from car level (capped by the event and gated by Embers, feats or trials), tuning (Embers), skills (on cars that cannot be bought with money) and the driver.

**Hidden admin bypass** (`G/admin/`):
- **Opening:** in Settings, About, tap the build line 7 times within 4 s (gamepad: hold both shoulder buttons and Select for 3 s; keyboard: Ctrl+Shift+F12), then enter a 6 digit code. Only a salted SHA-256 hash of the code is stored; the owner chooses the code.
- **Powers:** grant coins (1,000, 10,000, 100,000 or any amount); grant Embers (test only); own any item through the same purchase function the shop uses, at no cost; **grant any car**, including unlock-only and Odyssey cars, through the same grant function unlocks and trials use; set mastery per car; set skill rank per car; set unlock progress counters; **open any Odyssey Window now** for any Odyssey car, for 7 days or until closed; mark any trial done; set a clock offset in days for testing the calendar; reset the calendar; "simulate store purchase" of a coin pack, which runs the future real-money grant path with no payment; set stars and district unlocks; reset Rival grudges; reset the game (two confirmations; clears Unleashed's save slots, and settings only if ticked).
- **Audit:** every admin action goes in the profile's ledger with source `admin` and sets `flags.admin_used`, so future leaderboards can ignore that profile.
- **Public release:** the release export preset excludes `admin/*`; the game loads admin code by path only if the file exists; `tests/release_check.gd` fails if any admin file is in the exported pack. It must be removed this way, or locked behind a server check, before any public release.

## 6A. Challenge calendar and Odyssey Windows

**Schedule.** Time is counted in whole UTC days from a fixed start day in `calendar/odyssey.json` (default Monday 4 January 2027). Every 91 days is a cycle, four a year: the owner wants Odyssey events to be really rare (2026-12-15). Days 0 to 6 of a cycle are an **Odyssey Window**; window number `n` features Odyssey car `n mod 2` (Meridian, then Zenith), so each car returns about every 26 weeks. Days 26 and 27 of every cycle, under three weeks after the window closes, are its **Encore**: a player who has finished at least 3 of either car's 5 trials may finish the rest. The schedule needs no server: every device computes the same windows from the date. Adding Odyssey cars later only changes the list in `odyssey.json`.

**Who can enter:** a player who has cleared District 3, so trials never meet someone who has not had the chance to own an Epic car.

**What the trials ask** (5 per car, at Pro or Legend; the track variant of each comes from a seed of the window number, so each return feels different):

| Trial | Meridian (the hunter) | Zenith (the chaser) |
|---|---|---|
| 1 | Win an Epic cap Circuit with 3 takedowns | Win an Epic cap Circuit after being last at the end of lap 1 |
| 2 | Win a Knockout at Legendary cap | Fill 6 cells from slipstream in one Legendary cap Circuit and finish on the podium |
| 3 | Gold in a Pure Time attack | Gold in a Pure Time attack on a variant with a hover lane |
| 4 | Win a Grudge match against your current Rival | Win a Hover only event at Legendary cap |
| 5 | The Odyssey race: drive a Meridian loaner against a Legend field and finish first | The same with a Zenith loaner |

Trial 5 gives every player a drive of the car before they own it. Each trial pays as in the earning table; finishing all five grants the car.

**Missing one.** Finished trials are kept per car, not per window: if a window closes with 3 of 5 done, the Encore later in that cycle or the car's next window (about 26 weeks later) needs only the other 2. No trial ever has to be redone, and a player can never lose an Odyssey car once earned.

**Clock cheating.** The profile keeps `last_seen_day`, the latest day the game has seen. If the device clock goes back, the game treats today as `last_seen_day`: no window reopens and no daily pays twice. If the clock goes forward, the game accepts it: windows and dailies move with it. This is tolerated on purpose: Unleashed is single player with no leaderboards yet, every trial still has to be driven, and the most a forward jump can gain is daily payouts sooner (1,100 coins and 25 Embers a day) and Odyssey windows sooner. A forward jump of 3 days or more inside one play session (detected against the session's own running time) sets `flags.clock_jump` for any future leaderboard. When a server exists, server time replaces the device date and nothing else in this design changes.

**Admin:** opens any window now, marks trials done, grants either Odyssey car, shifts the clock by days, resets the calendar (section 6).

## 6B. Map of the game

| System | Takes in | Gives out | The outputs are used by |
|---|---|---|---|
| Driving (Charge, Unleash) | input, the car's stats and skills | cells, boosts, takedowns, drift cells, near misses | races, Embers, mastery, skills |
| Car skills | Charge cells, the car, ranks | changed Charge and contact rules, escapes, takedowns | races, opponents |
| Races and modes | a car that fits the event, difficulty | place, stars, medals, coins, Embers, mastery, grudge changes, feat counts | wallet, career, rivals, unlocks |
| Career | stars, finale wins | districts and higher level caps, Wraith, Odyssey entry | races, garage, calendar |
| Rivals and grudges | contacts and finishes | Rival payouts × 2, Grudge matches, paints, settled count | wallet, cosmetics, Halo |
| Difficulty | the player's choice | opponent pace and skill use, payout multiplier, counts for Rook and trials | races, wallet, unlocks |
| Coins | races, dailies, trials, (later money) | coin half of bought cars, cosmetics | garage, cosmetics |
| Embers | driving only | licences, tuning, skill ranks, Forged finishes | garage, tuning, skills, cosmetics |
| Mastery | driving one car | cosmetics, skill rank gates, Cinder | skills, garage |
| Unlock tracker | events from races, career, rivals, mastery | Rook, Wraith, Cinder, Halo | garage |
| Challenge calendar | the date, District 3 cleared | trials, coins, Embers, Meridian, Zenith, Odyssey paints | garage, wallet |
| Daily challenges and Daily Run | the date | coins, Embers, a loaner taste of a better car | wallet, desire for cars |
| Story | career district open, cars or loaners | coins, Embers, stars, settled grudges (Halo), boss paints, the Tenth Seat tint, mastery | wallet, rivals, unlocks, cosmetics |
| Versus | owned cars or the Showroom | half pay, mastery and feats (My garage only); a free try of any car | wallet, unlocks, desire for cars |
| Local play | the host's garage, guests' devices | host mastery only | garage |
| Online (later) | Capped or Balanced cars, lobby | to be set when it ships; bots fill seats | none yet |
| Packs | downloads through the launcher | higher detail, extra scenes, later places | look, tracks |
| Garage and cars | purchases, unlocks, trials, admin | the car you race; its level, drive type, skills | races |
| Tuning | Embers | trade-offs inside the level band | races |
| Cosmetics | coins, Embers, mastery, rivals, trials | looks only | the player's pride |
| Admin | the code | anything, flagged in the ledger | testing |
| Real money (later) | money | coins and cosmetic bundles | wallet |

**Nothing earned without a use:** coins (cars, then about 240,000 of cosmetics), Embers (about 28,000 of sinks), mastery (cosmetics, ranks, Cinder; it stops at 10), stars (districts; the last ones are completion), medals (pay once), grudges (payouts, paints, Halo; new grudges keep forming), trial rewards (the car, then repeat paints and coins), Odyssey cars and every other car (each is best in some event: caps, drive rules and modes ask for different cars). The two held-back skills are on no car and cannot be earned until their car ships.

**Nothing needed that cannot be earned:** every bought car's coins and Embers come from races; every unlock condition is reachable at Pro with cars you can own (Knockouts in every district, a finale in District 4, any 3 cars to mastery 10, 10 drivers who all build grudges at any difficulty); every Odyssey car comes back every 8 weeks with progress kept; every event that needs a car you lack offers a loaner.

## 7. Look

**Identity:** a real world, a little ahead of now, caught at the edge of the day (low sun, wet night, morning mist) with a graphic layer of pure light over it: drift Charge glows ember orange, boost burns ion teal, both drawn as flat sharp ribbons. Every car has one light blade across its nose and an ember slit across its tail, so it reads as Unleashed in silhouette. Tracks are lived-in places with invented brands and clutter. Clean edges beat extra effects at every tier. The identity is kept for the futuristic turn because it already fits it: near-future cars are where seams of light belong, and keeping the places physical stops "future" from becoming a neon void that dates as fast as it impresses.

**The rule:** anything that exists in the world is physical (real materials, lit by the scene, including hover pad glow and car seam lights, which light the road); anything that is information or game power is graphic (unlit, flat, no shadows, only ember, teal and white). Level colours appear only in menus and the garage (section 4A). Smoke, spray and sparks are physical in shape, brightened for readability.

**Places and tracks.** There are six places at launch, each a near-future version of a real kind of place. Each place has two layouts: a **Circuit** (3 to 4.5 km, raced forwards and in reverse) and a **Sprint** (1.8 to 2.5 km point to point, used by Grudge, Chase and Escape). Each has a signature light and an alternate light. That makes 6 variants per place (Circuit forwards and reverse in two lights, Sprint in two lights) and **36 variants** in all. Every place has one hover lane (at most 0.8 s faster than the road line), one wheeled sector (a hard braking chicane on high grip asphalt), and one Updraft gap (at most 0.5 s), except where noted.

| Build order | Place | Identity and signature feature | Signature light, alternate | Layout character | Hover and wheels |
|---|---|---|---|---|---|
| 1 | **Saltline Causeway** | a coastal causeway over salt flats with maglev pylons; pink brine pools mirror the sky; turbine shadows sweep the road | golden hour; overcast noon | fast and open, long sweepers, one hairpin | brine pool hover lane; Updraft gap over a brine inlet; wheeled hairpin |
| 2 | **Kiln District** | an industrial district of stacked kilns and automated cranes; a kiln door floods a corner with orange on lap two | night rain; dry dusk | tight 90 degree corners, a chicane, alleys | gravel yard hover lane; wheeled chicane; Updraft gap over a loading pit; no Updraft in the covered sections |
| 3 | **Terrace Pass** | mountain terraces with wind masts; a gondola's shadow crosses your bonnet | morning mist; clear late afternoon | elevation, switchbacks, blind crests | rough terrace cut for hover; wheeled switchbacks |
| 4 | **Spire Heights** | a vertical city: parking spirals, sky bridges and jumps between decks | blue hour with lit towers; hazy midday | ramps, spirals and jumps, with drops on the sides | jumps favour hover (floatier, softer landings); spirals favour wheels; Updraft gap between two decks |
| 5 | **Vault Line** | a freight tunnel network under the city with open-air cuttings and an unused maglev guideway | tunnel light strips and sodium; a "power cut" variant lit only by cars and emergency lamps | long straights, fast tunnel sweepers, junction braking zones | the dry guideway is the hover lane; junctions favour wheels; Updraft only in the cuttings |
| 6 | **Mirefield** | a reclaimed wetland with boardwalk roads, reed beds and floating solar arrays | storm afternoon with lightning; still dawn | flowing, narrow, with water on both sides | the most hover friendly place (water channels), so its wheeled sectors are the strongest anywhere; wheeled cars pushed off the boardwalk are wrecked |

Saltline, Kiln and Terrace are being built now (S13). Spire Heights, Vault Line and Mirefield follow in that order (S27). A seventh place is the first expansion. Light traffic (8 to 12 near-future cars and delivery pods) appears in some Saltline, Kiln and Spire Heights events, never in Time attack or story Escort missions.

**Cars:** sixteen original near-future designs (section 4A): canopies instead of separate windscreens, enclosed wheels with lit rims or blade skirts, hover pods with ring lights, flat panels with one hard crease, a nose blade instead of headlight eyes. Never a grille, twin round lamps or any maker's intakes or badge. Each car is compared side by side with the ten closest real cars and concept cars before it ships. The prototype's `G/models/car.glb` and the launcher card car resemble real cars and are placeholders to be replaced. **Where car models come from (owner's rule, 2026-12-14):** a base mesh may be generated with Higgsfield or taken from a free model, then finished in Blender with the shared car materials. A free model is used only if its own page shows a licence that allows selling it inside a game and changing it (public domain, or attribution with the credit added to `CREDITS.md`), and its credit line is kept. **Replicas of real cars (owner's rule, 2026-12-14, later the same day):** a free model that copies a real car may be used as long as the car is called something else. Whatever its source, such a car ships with no maker's name, model name, badge, logo or lettering anywhere on it, in its file names or in any text. The owner chose exact copies (2026-12-14): the shape is kept as the model has it; only names, badges, logos and lettering are removed. Keel's caution stands on record: a new name does not remove a maker's rights in the shape of a car, so a lawyer should look before the game is sold (INTAKE item 28). Every car, whatever its source, still has to match its look line in section 4A and pass the side by side check.

**The garage:** a dark showroom with a turntable, a wet floor reflecting the car, and a ceiling light rig that takes the level colour. Cards show level badge, drive type, stats as bars against the level band, skills with a 6 s looping clip, mastery, tuning, and for locked cars the route and progress ("Settle 5 grudges: 3 of 5", "Odyssey Window opens in 9 days"). Swiping between cars swaps them on the turntable in under 1 s.

**The game's graphics menu** (its own, stored per game through `kit/game_settings.gd`; the launcher's `graphics_tier` and `resolution_scale` keys are ignored):

| Option | Choices | Phone low (G99 class) | Phone high | Mac and PC |
|---|---|---|---|---|
| Preset | Low, Medium, High, Ultra (desktop), Apex (desktop, shown only on capable hardware with the High Detail pack), Custom | Low | Medium | High (Apex on capable hardware) |
| Display resolution | up to the display's own, including 1440p, 4K and ultrawide | device | device | display's own |
| Resolution scale | Auto, then 50 to 100% (desktop also 125, 150, 200%) | Auto (about 70% on a 1080p phone) | Auto | Auto (100%) |
| Upscaler (desktop) | Off, FSR 2 Quality, Balanced, Performance | hidden | hidden | Off, or FSR 2 Quality at 4K |
| Frame rate target | 30, 60, 90, 120, 144, 165, 240, Unlimited (only rates the display supports) | 60 | 60 | display rate |
| Shadows | Off, Low, Medium, High, Very high (Apex) | Low (car only, one 1024 cascade) | Medium | High |
| Lighting | Baked, Baked plus (SSAO, desktop), Dynamic (desktop) | Baked | Baked | Baked plus |
| Reflections | Probes, Screen space (desktop), Enhanced (desktop and Apex) | Probes | Probes | Screen space |
| Anti aliasing | Off, FXAA, MSAA 2x, MSAA 4x, TAA with FSR 2 (desktop) | MSAA 4x | MSAA 4x | MSAA 4x |
| Effects | Low, Medium, High | Low | Medium | High |
| Textures | Half, Full | Full with 4 GB RAM or more | Full | Full |
| Draw distance | Near, Far, Very far | Near | Far | Far |
| Motion blur | Off, Light (world only, never cars) | Off | Off | Light |
| Ray traced reflections and shadows | On, Off | hidden | hidden | hidden until proven |

Auto resolution lowers the scale (floor 50%) when the target is missed for 3 s and raises it again when there is headroom. If the floor still misses for 10 s the game offers, never forces, a 30 frame target. **Ray tracing, honestly:** the engine's stable release has no ready-made ray traced effects, only a low level interface on which they could be built. A spike is running now to find out what can really be delivered. Until it passes on real hardware, nothing in the menus is called ray tracing, the row stays hidden, and Ultra and Apex offer "Enhanced reflections" (the non ray traced path below). If the spike passes, the row appears on Forward+ only when the graphics card reports support, and only for what the spike proved (reflections first, then shadows). Old prototype keys (`quality`, `resolution_scale`, `shadows`, `anti_aliasing`, `fps_cap`) are read once as fallbacks for the new `gfx_*` keys.

**Tiers (short):**

| | Low (phone, Compatibility) | Medium (phone) | High (desktop, Forward+) | Ultra (desktop) | **Apex** (desktop, High Detail pack) |
|---|---|---|---|---|---|
| Lighting | lightmaps, one sun | plus 4 live lamps near the car | plus SSAO, haze | SDFGI, SSIL, volumetric fog | SDFGI at its highest cascade and probe quality, SSIL high, high-resolution baked lightmaps blended with it, volumetric fog with fine froxels and lit by every lamp, live lights on every car |
| Shadows | baked, car 1024 | 2048, 2 cascades | 4096, 4 cascades | soft, contact shadows | 8192 sun, 4 cascades, soft shadows at the highest filter quality, contact shadows, shadow-casting car lights; ray traced shadows only if the spike proves them |
| Reflections | 2 baked probes a sector | probes | plus SSR | plus SDFGI ("Enhanced reflections") | SSR at full resolution, real-time probes updated around the player, SDFGI reflections, wet-road roughness detail; ray traced reflections only if the spike proves them |
| Geometry | race LOD | race LOD | high LOD | high LOD | hero LOD for cars (section 10), dense props, mesh detail on kerbs, rails and foliage |
| Textures car / props | 512 / 256 | 1024 / 512 | 2048 / 1024 | 4096 / 2048 | 4096 with 8192 paint flake and decal detail / 4096 hero props, 2048 others |
| Particles smoke / sparks | 64 / 32 | 160 / 64 | 600 / 200 | 1,500 / 400 | 4,000 / 1,000, lit and shadowed |
| Hover pads | static light pool | pool plus blown particles | plus a small live light per pod on the player car | same | live lights on every hover car |
| Effects | basic | basic | depth of field in scenes | plus light rain streaks on the car body | plus water spray volumes, heat-faded brake glow, depth of field in photo mode; still no screen distortion |
| Draw distance | 250 m | 400 m | 900 m | 1,500 m | 2,500 m with far detail |
| Resolution target | Auto | Auto | 1080p to 1440p at 60 or more | 1440p at 60 to 120 | 4K at 60 (native or FSR 2 Quality), or 1440p at 120 to 165 |

**Apex hardware assumed:** a graphics card of the RTX 4070 or RX 7800 XT class or above, with at least 12 GB of video memory, 32 GB of system memory, and the game on an SSD. The game offers Apex only when the card reports at least 10 GB and the High Detail pack is installed; otherwise Ultra is the top. Apple silicon Max and Ultra chips get Ultra until measured. **What Apex is today:** a complete look with no ray tracing (the engine's best global light, 8K shadows, volumetrics and high detail assets). Ray tracing, if the spike passes, is an addition to it, not what it relies on.

**No artifacts:** mipmaps and 4x anisotropic filtering everywhere, a roughness limiter on paint and wet asphalt, no fine noise in albedo (asphalt detail in a distance-faded detail map), no SSAO on phones, dithered sky gradients, a 32 step grade, road lines and seam lights as soft-edged geometry, alpha to coverage on thin props, no screen distortion effects, and exposure calibrated so phone and desktop match within 5% on a grey card scene. Phone store shots come from a real phone.

## 7A. The quality bar: professionally made

"Professionally made, not AI slop" means a stranger looking at any screenshot sees one team's deliberate choices and nothing unreviewed. Builders are held to the rules below, and a slice is not done until its gate passes.

**One design language (the files that define it live in `G/style/`, owned by S24):**
- **Type:** two typefaces only, the launcher's two shipped open-licence fonts (one display, one text). A type scale of 6 sizes (12, 14, 17, 22, 30, 44 points at 1x), two weights each. Numbers in races use tabular figures. No other font anywhere, including on signs in the world.
- **Spacing and layout:** an 8 point grid (4 for fine adjustment), safe-area margins of 24 points on phones and 48 on desktop, one corner radius (8) for panels and one (999) for pills.
- **Icons:** one set, drawn for the game on a 24 point grid with 2 point strokes and square ends. White on dark and dark on white only. No mixed icon packs and no emoji.
- **Colour:** world colour comes from light and materials. Interface colours are white, near-black, ember, teal and the five level colours (section 4A). Nothing else.
- **Motion:** one easing family (a fast-out, slow-in curve). Menu transitions are 180 to 280 ms. Every press gives feedback within 50 ms. Nothing pops in without a transition.
- **Materials and light:** one physically based material library (`G/style/materials/`) of painted metal, glass, rubber, carbon, concrete, asphalt wet and dry, painted lines, foliage and water. Every asset uses it or a documented child of it. One sun and sky setup per light, set by S14, not per asset.
- **Sound:** one mix reference and loudness target (about -16 LUFS on phones, -14 to -18 on desktop), one interface sound family.

**Never acceptable (any one is a failed check):** placeholder or lorem text; "TODO" or debug text; stretched, smeared or low-resolution textures (the texel density on track props stays within ±25% of 1024 texels per metre at High); two art styles in one view; a generic stock look (default skyboxes, the engine's default materials, untouched marketplace props); lettering that is unreadable, misspelt or looks invented on signs, decals and billboards (every word in the world is real, intended text set in the game's fonts); props floating above or sunk into the ground; clipping through cars, rails or walls; z-fighting; seams on terrain or roads; light leaks in corners; flickering shadows; lighting that does not match the place's light; mismatched scale (doors 2.1 m, kerbs 0.15 m); repeated tiling visible from the race line; interface text that overflows, truncates mid-word or overlaps; any car part or logo that resembles a real brand.

**Generated assets are always restyled.** Any model, texture, image, still or sound made with a generator is a draft. Before use it is: retopologised or cleaned to the budget; re-materialed with the game's material library; re-lit in the game's light; given the game's light blade and crease language (cars) or invented brand set (props and signs, with all lettering replaced by real text in the game's fonts); checked side by side with an existing approved asset in the same view; and listed in `CREDITS.md` with its source and licence terms checked. A generated asset that cannot be brought into the language is replaced, not shipped.

**Polish checklist, per screen** (every menu, HUD and results screen, at phone portrait where used, phone landscape, tablet and desktop 16:9 and 21:9): aligned to the grid; type only from the scale; every string real and final, in the right case; every state designed (empty, loading, error, locked, new); focus order and focus highlight work on gamepad and keyboard; touch targets at least 48 dp; transitions present and under 280 ms; nothing overlaps the safe area; numbers do not jitter; text fits in the longest expected string; screenshot looks finished at 100% and at 50% size.

**Polish checklist, per track** (at three camera points per sector, in both lights, on Low and on the highest tier): no floating or sunk props; no clipping, z-fighting, seams, light leaks or shadow flicker; every sign readable and real; texel density in range; no visible tiling from the race line; the signature feature reads within 3 s of first sight; the place has at least one memorable detail per sector (a prop group, a light event, a sound); collision matches what you see (no invisible walls, no props you can drive through unless meant to break); the hover lane and wheeled sector are readable at speed; frame budget met at its busiest point.

**Review gates:**
1. **The builder** attaches screenshots from fixed camera points (`tests/screenshots.gd` takes them headless where possible), plus phone captures, and ticks the checklist line by line in the slice's report.
2. **An independent critic pass:** a reviewer who did not build the slice scores the unlabelled screenshots against the checklist and the "never acceptable" list. On Claude's side this is a separate critic agent given only the images and the checklist, not the builder's notes. A score below the bar returns the slice with the failing items listed.
3. **Side by side:** every new car, place sector or screen is shown next to one already approved asset. If it looks like it came from a different game, it fails.
4. **The owner** judges the items in the "Only the owner judges" column on his own phone and desktop.

**Close to triple A, honestly.** A solo founder with AI builders will not match a 300-person studio's content volume. The bar that can be reached is an AA-sized game with AAA-quality moments: a small number of places and cars, each finished to a very high standard. The things that make a game look expensive are not the number of assets. They are lighting, materials, camera, motion, sound and polish. Unleashed has no human characters to animate, which removes the most expensive and most easily "uncanny" part of a realistic game. **Effort goes, in this order, to what buys the most visible quality first:**
1. Lighting and grading of one place (Saltline) at Low and at Apex, until a screenshot passes for a high-end game.
2. One hero car (Blade) with the car paint, glass and light blade materials finished. Every other car reuses them.
3. Camera and speed feel: the chase camera's lag, field of view widening with speed, the subtle shake, motion blur on the world at High and up.
4. Sound: engine layers, tyre and hover sounds, the Charge chimes, and the mix.
5. Interface motion and the garage.
6. Only then breadth: more cars, more places, more missions.

**Asset sources that can reach the bar:** hand-finished models built in Blender from a shared kit of car parts (pods, blades, canopies, wheel covers) in the car language; generated models only as a starting point, then restyled as above; public domain and CC0 scans and textures (for example Poly Haven's HDRIs, rock, ground and foliage scans) for the natural world; invented brands and signs designed once in the game's fonts and reused across places. Every source passes the same review gate.

## 8. Crashes, scenes, sound and hands

**Crash moments:**
- **Your wreck:** the world slows to 0.3 times for 1.5 s while the camera orbits 40 degrees around the impact; it plays during your reset, so it costs no extra race time; any input skips it. Everyone slows together, so nobody gains.
- **Your takedown of a rival:** a picture-in-picture inset (30% of the screen, 1.5 s, real speed, a second camera on the wrecked car) while you keep full control. At most one every 8 s, none in the last 15 s (those go to the results replay). Medium tier and up; Low shows a takedown banner instead.
- **Photo finish:** gap under 0.3 s: 0.8 s of slow motion after the line.
- **Damage:** stage 1 scuffs and chips (paint mask); stage 2 dents (prebuilt blend shapes per panel) and cracked canopy; stage 3 bumper, bonnet, wing, mirror, wheel covers or a hover pod's shroud detach from a capped pool. The light blade flickers after a nose hit; a hit pod's ring flickers. By default damage is mostly visual with a mild handling pull, fully repaired on respawn; a "Realistic damage" switch (off by default) lets damage cost up to 10% top speed.
- **Scenes,** all live in the engine with your own car and damage: Rival intro 5 s, district unlock 10 to 15 s, finale 30 s, car unlock or Odyssey car earned 8 s in the garage. After the first viewing any button skips; holding a button 0.5 s always skips. Setting: Crash camera Full, Inset only, Off.

**Sound:** layered engine loops pitched by revs (the nearest four engines play on phones), hover turbines and hum for hover cars, tyre squeal pitched by slide angle (air shear hiss on hover), a rising chime as each Charge cell fills, a low drop and an opening music filter on Unleash, a short signature sound for each skill's tell and effect, a crunch and a short sting on takedowns. Music has a race layer and an intensity layer driven by place and Charge. Buses Music, Effects, Engine and Interface are created on entry and removed on exit. Every sound is original (made with the owner's sound tools) or CC0, with a line in `CREDITS.md`. Test: with the display hidden, a player can tell a good drift by ear and hands.

**Through the hands:**
- **Controller rumble:** low rumble rising with speed, 10 to 25% (hover cars a smoother 8 to 18% with no road texture); drift a 30% high buzz plus a 60 ms pulse per filled cell; boost a 120 ms punch at 70%; skill used a 90 ms double pulse at 50%; marked by an Ion Lance a 3 s slow pulse at 30%; Unleash an 80% punch then pulses with the engine; contact up to 100% for 250 ms by strength; wreck 100% for 400 ms then silence; gadget pickup a double tick.
- **Phone:** short taps for a filled cell, pickup, skill used, takedown and the Knockout warning; heavy patterns for a wreck and for Unleash; never a constant buzz.
- **Settings:** vibration 0 to 100%; haptics Off, Light, Full (the launcher's `vibration` switch turns all off); trigger dead zone 0 to 20% (default 6%, the prototype's value), curve linear, progressive or sharp, full power at 70 to 100% of travel (default from the launcher's `trigger_sensitivity`). Push-back resistance on PlayStation triggers is not exposed by the engine; it is a later native spike.
- **Phone controls:** auto accelerate on, steering by touch on the left half (tilt optional), Brake, Drift, Boost and Gadget on the right at 64 dp or more, a Skill button of 64 dp (shown only on cars with a triggered skill) left of Gadget with its cooldown ring, an Unleash button of 72 dp appearing above Boost when Charge is full, every target at least 48 dp with 8 dp gaps inside the safe area. Gamepad: Skill on the right shoulder; keyboard: E.

## 9. Components and architecture

**Components** (folder under `G/`): car `scripts/car.gd` with stats in `cars/<id>.json` (keys equal the car's export names, plus `level`, `drive_type`, `skills`); hover pads `hover/` (`hover_pads.gd`, `surfaces.json`); Charge `charge/`; skills `skills/` (`skills.json` with every number in section 4B, `skill_runner.gd` that attaches to a car and changes its `rules`, `kinds/<skill>.gd`), `ui/skill_button.gd`; roster and levels `roster/` (`cars.json` with level, drive type, route, prices and skills per car; `levels.json` with the bands; `unlocks.json` with the four conditions); unlock tracker `unlocks/` (listens to the event bus, counts feats, grants through S8's grant function); challenge calendar `calendar/` (`schedule.gd` pure date maths, `odyssey.json`, `trials.gd`), `ui/odyssey/`; garage `garage/` (showroom scene, turntable, reveal), `ui/garage/`; input and touch `scripts/input_setup.gd`, `scripts/touch_controls.gd` (actions registered in code, removed on exit); camera `scripts/chase_camera.gd` (moved to the display frame with physics interpolation on, so 90 and 120 Hz screens do not judder; raises itself by the car's `ride_height()` so hover cars frame the same); track `track/` plus the grey `scripts/track.gd`; race and modes `race/`; opponents `ai/`; rivals `rivals/`; gadgets `gadgets/` (shape casts, never rigid bodies); damage and crash camera `damage/`, `crash/`; effects `fx/` (pooled; skid marks as one ribbon mesh); sound `audio/`; economy and save `economy/`, `progress/`, `admin/`; menus `main.gd`, `ui/`, `settings/`; rendering tiers `render/`; haptics `haptics/`; ghost and Daily Run `ghost/`, `daily/`; shared core `core/events.gd` (event bus), `core/session_state.gd`, `core/data.gd` (JSON by path, whole numbers back to int); story `story/` (`chapters.json`, `missions/<id>.json`, `objectives/<type>.gd`, `radio/<chapter>.json`, `stills/`), `ui/story/`; versus and local `versus/` (setup, Balanced stat scaling), `local/` (join screen, device assignment, split screen viewports and tier overrides), `ui/versus/`; online readiness `net/` (input structure, snapshot format, record and replay, bot takeover; no networking code yet); style and quality `style/` (fonts, type scale, icons, materials, interface sounds), `quality/` (checklists, the critic brief); packs `packs/` (asks the launcher which packs are installed and picks asset paths and the top tier from that).

**Menu map:** Title, then Home, which shows the current car in the garage light and has these entries: **Career** (districts, events), **Story** (chapters, missions), **Versus** (setup, race), **Local** (join screen, setup, race), **Online** ("Coming soon" tile with a short description and nothing behind it), **Odyssey** (shown when a window or Encore is open, otherwise a countdown on the Home screen), **Garage** (cars, tuning, skills and ranks, cosmetics), **Shop** (bought cars, cosmetics; the coin store stays hidden while switched off), **Settings** (graphics, controls, haptics, sound, accessibility, packs: shows installed packs and opens the launcher's pack screen), **About** (credits, the hidden admin gesture). Every screen returns to Home with Back or B or Escape.

**Race states:** Menu, Loading (track, shader warm-up, cars pooled), Intro (skippable), Grid, Countdown, Racing; Racing to and from Paused; Racing, Crash scene, Respawn, Racing (player only); Racing, Eliminated, Spectate, Results (Knockout); Racing, Finishing (others finish or time out after 20 s), Results, then Restart, Next or Menu. Leaving to the launcher always runs `session_state.restore()`.

**Event bus signals** (`core/events.gd`; car ids are a human slot `"p1"` to `"p4"`, with `"player"` kept as another name for `"p1"` for code already written, or a driver id): `race_state(state)`, `lap(car, lap, time)`, `position_changed(car, place)`, `drift_started(car)`, `drift_ended(car, clean)`, `cell_filled(car, cells)`, `boost(car, on)`, `unleash(car, on)`, `near_miss(car, other)`, `slipstream(car, on)`, `contact(a, b, strength, point)`, `takedown(attacker, victim, cause)`, `wreck(car, point, strength)`, `respawned(car)`, `gadget_picked(car, kind)`, `gadget_used(car, kind)`, `gadget_hit(kind, from, to)`, `knockout_warning(car)`, `eliminated(car)`, `finished(car, place, time)`, `rival_named(driver)`, `wallet_changed(coins, embers, source)`, and new: `skill_used(car, skill)`, `skill_ready(car, skill)`, `skill_mark(attacker, victim, on)`, `event_result(event_id, mode, difficulty, place, car_id, cap)`, `grudge_settled(driver)`, `mastery_level(car_id, level)`, `car_granted(car_id, route)`, `trial_completed(car_id, trial)`, `odyssey_window(car_id, open)`, `objective(mission_id, state, progress)`, `mission_result(mission_id, stars)`, `control_changed(car, controller)` (human, ai or remote).

**Track API** (S3 owns): `length`, `point_at(s)`, `tangent_at(s)`, `width_at(s)`, `nearest_s(pos, hint_s)`, `speed_at(s, drive_type)`, `race_offset_at(s)`, `spawn(i)`, `surface_height(pos)`, `surface_at(pos)`, `in_bounds(pos, drive_type)`, `checkpoint_s`, `gate_s`, `hover_lanes`. Real tracks: Blender to `tracks/<id>/track.glb` (collision meshes with the `-colonly` suffix, surface in material names `road_`, `kerb_`, `grass_`, `gravel_`, `water_`, empties `spawn_00..11`, `gate_00..`, `cam_00..`, an edge loop `line_centre`, optional `line_race` and `line_hover`) plus `track.json`: `{format, id, length_m, centre: [[x,y,z,width]] every 2 m, race, hover_race, speed_kmh, checkpoints, spawns: [[x,y,z,yaw]], gates, cams, blocked_shortcuts: [[s0,s1]], hover_lanes: [[s0,s1,side]], updraft_gap: [s0,s1], traffic}`, written by an import tool; the speed profile comes from curvature, one per drive type.

**Game against shared kit:** today the kit has `saves.gd`, `settings.gd`, `game_settings.gd` and `perf.gd`. The game reaches them by path at runtime and falls back to memory when run alone (the prototype's `settings_store.gd` pattern, no file links). Everything new (session state, haptics, damage, perf tiers, ghost recorder, calendar) is written in the game first and promoted to the kit by a launcher task once a second game needs it, so game builders never edit launcher files. Pack contract (`launcher/core/pack_loader.gd`): every file under `res://games/unleashed/`, entry `main.tscn` whose root has `anyplay_game_id()`, input defined in code, scripts referenced by path with `preload`, never `class_name`, no native code in the pack.

**Native code:** none until measurement. First candidates: the car step for many cars, then the AI line search.

**Save data** (through `kit/saves.gd`: zstd JSON, 256 KB a slot, 32 slots, 2 MB a game):

| Slot | Contents | Size (est.) |
|---|---|---|
| `profile` | format, wallet (coins, Embers), ledger (last 50 entries), cars (16 entries: owned, route, licence, tuning 3, mastery points, skill ranks, cosmetics equipped), cosmetics owned (bit set), career stars and best places per event (30), story (stars per mission, 40 × 2 bits, chapter and scene-seen flags), best times (24 Circuit variants × Pure and Open, plus Circuit and Knockout per difficulty, 12 Sprint variants), unlock counters (Knockout wins, finale flags, settled drivers set), rivals (grudge, takedowns each way, settled), calendar (`last_seen_day`, trials done per Odyssey car as 5 bits, Encore use), daily (date, done), last versus and local setups, stats, flags (`admin_used`, `clock_jump`), last choices | 18 KB JSON, about 6 KB stored; self-limit 64 KB |
| `ghost-<place>-<dir>-<light>` × 24 | best Pure Circuit lap at 10 Hz, 12 bytes a sample, quantised | under 16 KB each |
| `ghost-daily` | today's best | under 16 KB |
| Total | 26 slots | about 410 KB of 2 MB |

Online and local play add nothing to the save: guests use the host's profile, and online identity will live on the server.

Settings are not save slots: about 37 keys in `user://game_settings/unleashed.json` (limit 64 keys, 16 KB), including Skill button position and the haptics for skills.

## 10. Budgets

All estimates until measured with `kit/perf.gd` in the 15th minute of play (phones throttle).

| | Low (G99 phone) | Medium (newer phone) | High (desktop) | Ultra (desktop) | Apex (desktop) |
|---|---|---|---|---|---|
| Frame rate target | 60 with Auto resolution; 30 offered if missed | 60 | display rate, 60 minimum | 60 | 4K at 60 or 1440p at 120 to 165 |
| Cars in a Circuit (Knockout 6) | 6 (3 near cars on full physics, the rest on rails) | 6 | 12 | 12 | 12 |
| Draw calls | 120 | 200 | 1,500 | 2,500 | 4,000 (props instanced) |
| Triangles on screen | 150 k | 300 k | 1.2 M | 3 M | 8 to 12 M |
| Car triangles (hover cars the same; no wheels, four pods) | 15 k | 30 k | 80 k | 150 k | 250 k |
| Garage and photo car (one car only) | 30 k | 60 k | 150 k | 150 k | 400 k |
| Texture memory | 150 MB | 250 MB | 1 GB | 1.5 GB | 6 to 8 GB |
| Loose parts | 6 | 12 | 48 | 48 | 64 |
| Skills running at once | 6 (one per car; data only, no extra physics) | 6 | 12 | 12 | 12 |
| Frame split at 60 (ms) | physics 3.5, AI, skills and race 1.6, effects and sound 1, render submit 5, slack 5.6 | same | physics 3, AI 1.6, effects 1, submit 4 | same | same CPU split; the graphics card carries the rest |

**Top tier assets** (High Detail pack): each car has a 250 k triangle race model and a 400 k garage and photo model. The body uses 4096 albedo, normal and packed roughness and metal maps, the underside and cabin 2048, and paint flake and decals come from an 8192 atlas in the Photo pack. On tracks, hero props (the gondola, kilns, cranes, pylons) have 50 to 150 k triangles and 4096 textures, ordinary props 5 to 30 k and 2048, roads 4096 tiling with a 2048 detail map and decals for wear, wet patches and skid marks, and natural ground uses 4096 scans. The lower tiers use the same assets' lower levels of detail and mip levels, so there is one asset per thing, never a separate cheap version that looks different.

**Opponent cars (owner's rule, 2026-12-14): the other racers drive the game's own photoreal cars, toned down.** Every car in a race, the player's, a bot's, a second human's and a far car on rails, shows the roster model of its car id through one shared loader (`cars/car_look.gd`, S12; until S12 lands, every car shows Blade's model from `models/car.glb`). A car built from boxes or cylinders, a stand-in or a separate cheap model never appears in a race the player can reach; it is allowed only in headless tests. What "toned down" means for a car that is not the camera's own car:

| | The camera's car | Other cars within 40 m | Other cars beyond 40 m, and cars on rails |
|---|---|---|---|
| Model | the tier's car triangles (table above) | one level of detail lower | the lowest level of detail of the same model |
| Materials | full paint, glass and light blade | the same materials, no paint flake layer, no cabin detail | the same materials, textures one mip lower |
| Lights | light geometry glows; one real light at High and above | glow only, no real light | glow only |
| Shadow | full | full at Medium and above, a soft blob at Low | a soft blob |
| Effects (boost ribbon, sparks, smoke, skill visuals) | full | half the particle count; skill tells always shown in full, because they are gameplay | ribbon and tell only |
| Wheels and suspension | physical | physical | wheels spin and the body leans from the rail's speed and curve, no physics |
| Loose parts and damage | full for the tier | at most half the tier's loose parts between all other cars | damage state shown, no loose parts |

In split screen every human's car is a camera's car. The check for this rule (in S12's test and the race test): in a race scene no car's body is a primitive mesh, and every car's model path comes from the shared loader. Toned down never changes how an opponent drives; that is set only by difficulty (section 5).

**Split screen** (per view, on top of the tier table): 2 views on a tablet: Low, 6 cars, Auto resolution with a 45% floor, frame split physics 3.5, render submit 2.5 per view. 2 views on desktop: High, 8 cars, 1,000 draw calls a view. 3 or 4 views on desktop: Medium settings, 8 cars, 600 draw calls a view, shadows one cascade, probes only. Opponents beyond 80 m from every human go on rails.

**Downloads and packs.** The game ships as a base pack per platform plus optional packs, all installed through the launcher.

| Pack | Devices | Contents | Size (est.) |
|---|---|---|---|
| **Phone base** | Android and iOS phones and tablets | 6 places at phone detail (compressed lightmaps, one shared prop atlas) 205 MB; 16 cars at 4 MB (512 textures, shared trim sheet) 64 MB; garage 6 MB; sound 34 MB; story stills and text 8 MB; interface, fonts and code 18 MB | **about 335 MB; ceiling 500 MB** |
| Phone detail (optional) | Medium-class phones and tablets | 1024 car textures and sharper lightmaps | about 150 MB (phone total stays under 500 MB) |
| **Desktop base** | Mac, Windows, Linux | 6 places at High detail with 2048 textures and High lightmaps 720 MB; 16 cars at 2048 290 MB; garage 40 MB; full quality sound 120 MB; story stills 30 MB; interface, fonts and code 60 MB | **about 1.3 GB** |
| **High Detail** (optional, needed for Apex) | desktops and laptops with 8 GB or more of video memory | 4096 car textures and hero models about 1.0 GB; 4096 hero props, ground scans and high resolution lightmaps for 6 places about 2.1 GB; garage hero set 0.1 GB; Apex effects data 0.1 GB | about 3.3 GB |
| **Scenes** (optional) | desktop | pre-rendered 4K intro film and chapter openings (the in-engine scenes still play without it) | about 0.4 GB |
| **Expected desktop total with High Detail** | | | **about 5 GB** |

**Beyond 5 GB on laptops and Windows PCs** (optional, each shown with what it buys):
- **Photo pack, about +2 GB:** 8192 paint flake, decal and cabin textures and 400 k models for the garage, photo mode and replays. It buys sharp detail closer than 1 m from the camera, and nothing at race distance.
- **Fine light pack, about +1.5 GB:** baked lighting at twice the resolution for High and Ultra. It buys crisper contact shadows and corner light on laptops that cannot afford the live global light.
- **Studio sound pack, about +0.6 GB:** lossless engine recordings, longer non-repeating ambience and the full soundtrack. It buys less audible looping on good headphones.
- **Each later place, about +0.8 GB on desktop** with High Detail (about +60 MB on phones).

So each extra gigabyte beyond 5 buys close-up detail (Photo, about 2 GB), lighting sharpness without the live global light (Fine light, 1.5 GB), sound depth (0.6 GB) or new content (places, 0.8 GB each). None of them change gameplay, and none is needed to look good.

**When an optional pack is absent:** the game uses the base assets, which pass the quality bar on their own. Ultra is the top preset, in-engine scenes replace the films, and garage and photo mode use the race models. Settings, Packs lists each pack with its size and what it adds, and links to the launcher. There is no nagging and no missing content. **What the launcher must support:** several packs per game, each signed and listed in the game's manifest (id, platform, size, hash, depends on, minimum tier); download with pause and resume (byte ranges); a choice of packs at install and later; removing a pack without touching saves; checking signatures before mounting; and a call the game can make to ask which packs are installed and where (task L1 in section 11). Phone and desktop packs are separate because their texture formats differ. **Saves:** under 450 KB total.

## 11. Build plan

Slice one (driving feel: one car, grey track, chase camera, touch buttons, graphics panel, `drive_test.gd`) exists. **Running now** from the previous version of this document: S2, S3, S4, S8, S9, S13 (S0 lands first). Their names and folders stay as they are; each gets a short follow-up listed below. **Can start now:** S16, S19, S20, S21's data and objective scripts, S22's menus, S24, S26 against a stub, L1 in the launcher, and the pure maths and tests of S17 and S18 against the car control contract (section 4), plus S5's headless rules, S7, S10, S11, S12, S14. **After the S2, S3 and S4 follow-ups:** S22's races and S23. **After S13's first place passes the quality bar:** S27 and S25. Every slice also passes the review gates in section 7A. **After S2 and its follow-up:** S17 and S18 integration, then S6. **After S3 and S4:** S5's race integration, S19's trial races. **Last:** S15. Shared files have one owner: `car.gd` and `drive_test.gd` S2, `core/` S0, track API and `scripts/track.gd` S3, `main.gd` S9, `scripts/chase_camera.gd` S17, `CREDITS.md` gets appended lines from any slice.

| Slice | The player can | Owns | Depends | Automated check | Only the owner judges |
|---|---|---|---|---|---|
| **S0 Foundation** | nothing new | `core/`, `tests/run_all.gd`, `tests/foundation_test.gd` | S1 | entering and leaving the game restores tick rate, time scale, physics interpolation, input actions, audio buses and frame cap exactly | none |
| **S2 Charge and Unleash** | fill 3 cells by drifting, draft and near-miss a dummy car, boost per cell, Unleash | `scripts/car.gd`, `charge/`, `ui/charge_meter.gd`, `tests/charge_test.gd`, `drive_test.gd`, `tune_drift.gd`, `autopilot.gd` | S1 | 20 degree drift fills 1 cell in 2.5 s ±10%; weaving on a straight fills 0; boost spends 1 cell per 2 s and tops out at 1.2× ±3%; no boost while drifting; Unleash only at 3 cells, lasts 4 s, empties; 30 degree drift loses at most 3% a second; old drive checks pass | good drift by sound and rumble alone; first Unleash gets a reaction; drift beats braking at the hairpin |
| **S3 Race rules and modes** | race Circuit, Knockout and Time attack on the grey track against simple rail cars; countdown, results, wreck recovery | `race/`, `track/`, `scripts/track.gd`, `scripts/hud.gd`, `ui/race_hud.gd`, `ui/results.gd`, `tests/race_test.gd` | S1, S0 | bot laps count; reversing never adds a lap; shortcut refused; Knockout removes last place at each leader lap; finish timeout 20 s; recovery 30 m back, ghosted 1.5 s; wreck plus reset at most 3.5 s | Knockout tension; resets feel fair |
| **S4 Opponents** | race 5 or 11 AI cars at three difficulties | `ai/`, `tests/ai_test.gd`, `tests/bench_cars.gd` | S1 (uses the track API names; reads the grey track's centre samples until S3 lands) | 12 bots finish 10 laps, none stuck over 5 s; pace bands within the table; no bot exceeds its car's top speed; benchmark: 6 cars plus AI under 5 ms a frame on the G99 | believable mistakes, contact fair from both sides |
| **S5 Rivals and grudges** | meet a named Rival in their level's signature car, see the record, take revenge, play a Grudge match | `rivals/`, `tests/rival_test.gd` | rules now; race use after S3, S4, S8 | grudge arithmetic; Rival choice per district; double payout; settling resets to 0, grants the paint and emits `grudge_settled` once per driver; signature car per cap | does the grudge feel personal |
| **S6 Gadgets** | grab gadgets at Supply Gates and use all seven | `gadgets/`, `ui/gadget_slot.gd`, `tests/gadget_test.gd` | S2, S3, S18 | each effect and counter in a test scene; odds match grid share; Unleash immunity; each gadget against each skill as in section 5; hover Cold Patch 40% | balance, chaos without unfairness |
| **S7 Crashes and damage** | see dents, parts fly, the wreck replay, the takedown inset, photo finish | `damage/`, `crash/`, `fx/`, `tests/crash_test.gd` | S1, S0 | time scale returns to 1 after every scene and on exit; loose parts never over the tier cap; known impact gives known damage on wheeled and hover bodies; any input skips; inset rate limits | exciting, never annoying |
| **S8 Economy, progression and admin** | earn coins and Embers, buy and license cars, unlock tuning, keep progress, use the admin panel | `economy/`, `progress/`, `admin/`, `tests/economy_test.gd`, `tests/save_test.gd`, `tests/release_check.gd` | S0 | every purchase path, including the simulated store, never adds Embers; a simulated 20 minute session lands in the ranges; save round trip, profile under 64 KB; admin actions logged; release pack has no admin files | pacing; admin opens on his phone |
| **S9 Menus and settings** | go from title to career, garage, shop, settings and back by touch, gamepad or keys | `main.gd`, `main.tscn`, `sandbox/` (the prototype scene moves here and `drive_test.gd` is pointed at it in the same change), `ui/menus/`, `settings/`, `scripts/graphics_panel.gd`, `scripts/settings_store.gd`, `tests/menu_test.gd` | S0 (S8 stubbed until ready) | every key persists through `game_settings.gd`; scripted walk through every screen on each input; targets at least 48 dp | menu look and flow |
| **S10 Hands** | feel rumble and phone haptics, set trigger curves, auto accelerate, tilt, Skill and Unleash buttons | `haptics/`, `scripts/input_setup.gd`, `scripts/touch_controls.gd`, `tests/input_test.gd` | S0 | logged calls at the right strengths, including skill and Ion Lance mark patterns and hover rumble; curve math; button sizes; Skill button hidden on cars without a triggered skill | feel on his controller and phone; steering at 30 frames on touch |
| **S11 Sound and music** | hear engines, hover turbines, tyres, Charge, skills, Unleash, crashes, music | `audio/` | S0 | voice cap; buses removed on exit; every file has a credits line; every skill has a tell sound | the mix; drift by ear |
| **S12 Cars** | drive sixteen original cars, twelve wheeled and four hover | `cars/`, `models/`, `art_src/cars/` | S1; stats from S16's bands | stats files valid and inside their level band; full throttle top speed within 3% per car; triangle counts per level of detail; download share 4 MB a car on phone, about 18 MB in the desktop base, about 60 MB in High Detail; hero models at 250 k and 400 k triangles pass the quality bar | originality against ten real and concept cars; each archetype's feel; level reads at a glance |
| **S13 Places** | race Saltline, Kiln and Terrace in 12 Circuit variants (Sprint layouts in its follow-up) | `tracks/`, `art_src/tracks/`, `tools/track_import/` (S27's three places live in their own folders under `tracks/`, built with this import tool) | format above; laps need S3, S4 | `track.json` valid and closed; length matches; 12 spawns; bots lap clean; draw calls and triangles at three camera points per tier; the per-track quality checklist passes | taste, props, the memorable detail |
| **S14 Rendering tiers** | choose tiers and see real lighting; Auto resolution holds the frame rate | `render/` (including `render/apex/`), `tracks/<id>/lighting/`, `tests/screenshots.gd`, `spikes/raytrace/` | S0; bakes after S13; Apex needs S26 | each graphics key reads back from the viewport; Auto lowers scale after 3 s over target; ray tracing row hidden when unsupported and named nowhere until the spike passes; Apex offered only with 10 GB of video memory and the High Detail pack; Apex holds 4K at 60 with FSR 2 Quality on the reference card at Saltline's busiest point; grey card brightness within 5%; hover pad light per tier; split screen overrides per view | stunning, no shimmer or noise on his phone |
| **S15 Ghost, Daily Run, speed pass** | race ghosts and the Daily Run in its loaner car; the full game on his phone | `ghost/`, `daily/`, `tests/perf_run.gd` | all | 15 minute phone run: worst 1% under 20 ms at 60, draw calls in budget; ghost round trip under 20 KB; Daily Run loaner the same for a given date | final approval |
| **S16 Levels, roster and unlocks** | see every car's level, band and route; unlock Rook, Wraith, Cinder and Halo by their conditions | `roster/` (`cars.json`, `levels.json`, `unlocks.json`), `unlocks/`, `tests/roster_test.gd`, `tests/unlock_test.gd` | S0; grants through S8's grant function (stub until its follow-up) | 16 cars, each on exactly one route; every stat inside its band; Odyssey cars and unlock-only cars have no price; each unlock fires from a scripted event stream and never from a purchase or a Rookie Knockout; benchmark laps per level on target ±0.5% (hover cars after S17) | is the ladder worth climbing |
| **S17 Hover variant** | drive a hover car on road, kerbs, grass, gravel and water | `hover/` (`hover_pads.gd`, `surfaces.json`, `test_course.tscn`), `scripts/chase_camera.gd`, `tests/hover_test.gd` | maths now; in the car after S2's follow-up | ride height 0.55 m ±0.05 at rest; a 0.4 m bump never lifts all four pads; water keeps a hover car's speed and wrecks a wheeled car; surface table values; drift fill rules identical to wheels; shove 1.15×; physics step cost within 5% of a wheeled car | does floating feel good and fast |
| **S18 Skills** | use the ten launch skills, see tells, ranks and cooldowns | `skills/`, `ui/skill_button.gd`, `tests/skill_test.gd`, `tests/skill_balance.gd` | maths now against the contract; in the car after S2's follow-up; opponents after S4's follow-up | every number in section 4B; cost and cooldown; 0.2 s tell; each counterplay case; locked during Unleash; Pure Time attack has no skills; single skill at most 1.5% and pair at most 2.5% on the benchmark; held-back skills disabled | is each skill fun to use and to face |
| **S19 Challenge calendar** | see the next Odyssey Window, drive five trials, earn an Odyssey car | `calendar/`, `ui/odyssey/`, `tests/calendar_test.gd` | S0 now (pure date maths); grants through S8; trial races through S3 | windows and Encores computed for 2 years of dates; backward clock opens nothing; forward jump flagged; progress kept per car across windows; car granted once, repeats pay the repeat reward; admin open and reset | does a window feel like an event |
| **S20 Garage presentation** | browse cars on the turntable with level, stats bars, skills, mastery and how to earn locked cars | `garage/`, `ui/garage/`, `tests/garage_test.gd` | S9's menu shell (entry point), S16 data (stub until ready), S12 models (placeholder until ready) | every car shows level badge, drive type, route and lock reason; bars match data; swap under 1 s and garage load under 1.5 s on the phone; targets at least 48 dp | looks premium |
| **S21 Story** | play The Ten Seats: 5 chapters, 40 missions, bosses, scenes, radio text, stills | `story/`, `ui/story/`, `tests/story_test.gd` | data and objective scripts now; missions run through S3's objective hook; bosses need S4 and S18 | every mission loads, can be won and lost by a scripted bot; stars and payouts match section 6; chapter opens with its district; boss win settles the grudge once; every scene skippable; no radio line over 12 words | is it worth playing for the story; do bosses feel like bosses |
| **S22 Versus and local** | set up a quick race and play split screen with friends | `versus/`, `local/`, `ui/versus/`, `tests/versus_test.gd`, `tests/local_test.gd` | menus now; races after S3, S4 and the S2 and S3 follow-ups for slots | every setup combination starts a race; Balanced scaling puts every car's benchmark lap within ±0.5% of the Epic target; pay rules (half, none); join screen assigns 4 gamepads and 2 keyboard sets; 2 and 4 view budgets met on the reference desktop and the 2 view budget on the reference tablet | sofa fun with two pads |
| **S23 Online readiness** | nothing visible; online can be added later without rewrites | `net/`, `tests/net_ready_test.gd` | the S2, S3 and S4 follow-ups | a race recorded as inputs replays to the same places on the same machine; car and race snapshot round trip restores identical state; an AI takes over a human car mid race and finishes; no gameplay code reads the wall clock or a global random generator | none |
| **S24 Style and quality bar** | sees one consistent design language everywhere | `style/`, `quality/`, `tests/style_check.gd` | now | only the two fonts and the type scale are used in every scene; no placeholder or debug text in any shipped string; icons only from the set; screenshots of every screen and track point exist for the critic pass | the bar itself, and sign off on each gate |
| **S25 Scenes and stills** | watches chapter openings, boss wins and car reveals | `scenes/`, `art_src/stills/` | S13 and S27 places, S12 cars, S21 script | every scene in engine runs within the tier budget and skips; the Scenes pack film matches its in-engine version | the scenes look made by one hand |
| **S26 Packs in the game** | installs, uses and removes optional packs; the game still looks right without them | `packs/`, `tests/packs_test.gd` | L1's call (stubbed until ready) | with no optional pack the game runs at Ultra with base assets; with High Detail it picks 4096 assets and offers Apex; removing a pack mid session falls back at the next load; no save is touched | the base looks good alone |
| **S27 More places** | races Spire Heights, Vault Line and Mirefield, each in 6 variants | `tracks/spire_heights/`, `tracks/vault_line/`, `tracks/mirefield/` and the same under `art_src/tracks/` | S13's import tool and its first place passing the quality bar | as S13, per place | as S13 |
| **L1 Launcher packs** (a launcher task, not a game slice) | downloads the game's packs with resume, chooses and removes them | in the launcher's own folders, owned by the launcher team | now | several signed packs per game from a manifest; pause and resume across restarts; a bad signature is refused; removal frees the space and keeps saves; the game's "installed packs" call answers | the install flow on his phone and Mac |

### Changes for slices already in progress

Each running slice finishes what it was given, then takes this small second task.

- **S2 Charge and Unleash** (`car.gd`):
  1. Add `spend_charge(cells) -> bool`, `add_charge(cells, source)` and a per-car `rules` dictionary holding the Charge numbers (clean exit bonus, slipstream range, side and fill, boost top multiplier, seconds per cell, Unleash refund), read every step; defaults equal today's values, so existing checks still pass.
  2. Add `skill_pressed` input, `contact_mass_mult`, `wreck_threshold`, `ghost_until` (ignored car contacts), and lock triggered skills during Unleash.
  3. Add `drive_type`, `level` and an export group "Hover"; in the suspension loop, branch to `hover/hover_pads.gd` for reach, drive force height and grip; look up the surface under each ray in `hover/surfaces.json` for grip and drag (wheels too); wreck a wheeled car that enters `water_`; read `surface`.
  4. Make `autopilot.gd` able to drive the benchmark lap for any car file, for S16.
  5. Add a hover car run to `drive_test.gd`.
  6. Online and local readiness: the car is driven only through one input structure (`apply_input(dict)` per physics tick, the same for keyboard, touch, AI and later the network); `snapshot() -> Dictionary` and `restore(dict)` cover the whole car state listed in section 5B; no use of the wall clock or the global random generator in the car step; nothing assumes there is one human car (no lookups of a single "player" node inside `car.gd`).
- **S3 Race rules and modes:**
  1. Event definitions gain `level_cap`, `drive_rule`, `skills` (`on`, `pure`) and an Odyssey trial type; reject a car above the cap; offer the loaner.
  2. Track API: `surface_at`, `in_bounds(pos, drive_type)`, `speed_at(s, drive_type)`, `hover_lanes`, `updraft_gap`, and the new `track.json` keys.
  3. Results show Underdog bonus, mastery gained and unlock progress, and emit `event_result`.
  4. HUD: Skill button state, cooldown ring, Ion Lance mark warning, level pips on nameplates.
  5. Time attack Open board alongside Pure.
  6. Story and versus: an objective hook (an objective script can subscribe to race events, add timers and gates, mark target cars and decide win or fail) and a Sprint (point to point) layout type.
  7. Slots: car ids `p1` to `p4` plus driver ids (`player` stays as another name for `p1`), one race authority node that owns all race state, a race seed for every random choice, `snapshot()` and `restore()` of the race state.
  8. HUD per viewport, so split screen can create 2 to 4 HUDs; no slow motion when more than one human is racing.
- **S4 Opponents:**
  1. Build the field from the event's cap (3 at the cap, 2 one below, the Rival at the cap) using each driver's signature car.
  2. Skill use by difficulty (section 5 table), with the same costs, cooldowns and tells; Rookie never aims Contact skills at the player.
  3. Hover cars follow `line_hover` and take hover lanes; wheeled cars never enter them.
  4. Add one hover car and one skill car to the 6-car G99 benchmark.
  5. The driver controller can be attached to or detached from any car at any moment mid race (bot takeover), producing the same input structure as a human, and emits `control_changed`.
  6. Story roles: hunter, target, escort pod and boss behaviours as small parameter sets on the same controller, not separate AI.
- **S8 Economy, progression and admin:**
  1. Car data fields: `level`, `drive_type`, `route` (`bought`, `unlock`, `odyssey`, `starter`), `unlock_id`, `skills`; replace Street, Sport and Hyper with levels; prices and licences from section 6.
  2. One `grant_car(car_id, route)` used by the shop, unlocks, trials and admin; unlock-only and Odyssey cars can never pass through the shop or the store path.
  3. Tuning prices by level; skill ranks (Embers plus mastery gate); Forged finishes; mastery points and levels per car.
  4. Payouts: district multiplier, Underdog bonus, loaner rate, trial rewards; ledger sources `trial`, `unlock`, `underdog`.
  5. Profile additions from section 9 (unlock counters, calendar, `clock_jump`), still under 64 KB.
  6. Admin: grant any car, set mastery and skill rank, set unlock counters, open an Odyssey Window, mark trials done, clock offset, reset calendar.
  7. Test: no store, shop or admin coin path ever adds Embers, ranks or an unlock-only or Odyssey car except the admin grant, which is flagged.
  8. Story and versus payouts (section 6), no pay for local, Showroom or Balanced; story progress in the profile; boss wins call the same grudge settling as Grudge matches.
  9. Premium: a `store_enabled` switch, off by default, that hides the coin store while keeping the simulated purchase path for admin tests.
- **S9 Menus and settings:**
  1. Leave a garage entry point that loads S20's `ui/garage/` (keep the current list as a fallback until S20 lands), with level badges on car cards.
  2. Shop lists only bought cars; locked cars elsewhere say how to earn them.
  3. An Odyssey Window entry on the main menu that loads `ui/odyssey/`, showing a countdown when closed.
  4. Event cards show level cap, drive rule and skills.
  5. Settings: Skill button position, and haptics for skills.
  6. The menu map in section 9: Story, Versus, Local (join screen hosted by S22), Online as a "Coming soon" tile with nothing behind it, and Settings, Packs (calls S26).
  7. Menu input that knows which device belongs to which player, so a guest's gamepad cannot drive player 1's menus during local play.
  8. Bring every screen to the section 7A style (type scale, icons, spacing, motion) and attach the per-screen checklist with screenshots.
- **S13 Places:**
  1. Add `water_` and `kerb_` materials, a hover lane per place (Saltline brine pools, Kiln gravel yard, Terrace rough cut) at most 0.8 s faster than the road line, one wheeled sector per place, and the Saltline Updraft gap at most 0.5 s faster.
  2. Export `line_hover`, `hover_lanes` and `updraft_gap`; light posts along hover lane edges.
  3. Near-future dressing: maglev pylons, kiln cranes, wind masts and near-future traffic, keeping invented brands.
  4. Low roofs (Kiln tunnels) flagged so Updraft is disabled there.
  5. A Sprint layout for each of the three places (1.8 to 2.5 km, point to point, both lights), used by Grudge and the story's Chase and Escape missions.
  6. Assets at the High Detail level (4096 hero props, high resolution lightmaps) exported into a separate pack folder, so the base pack holds only the base levels of detail.
  7. Pass the per-track quality checklist (section 7A) on Saltline first, before Kiln and Terrace are dressed.

S0 (closed or closing) needs one line added to `core/events.gd`: the new signals in section 9. If S0 has closed, the lead gives that line to S16 with S0's foundation test rerun.

**Launcher (running in parallel, not a game slice):** task L1 in the table above. The launcher's pack loader must accept several signed packs per game (manifest with id, platform, size, hash and dependencies), download with pause and resume, let the player choose packs at install and later, remove a pack without touching saves, refuse bad signatures, and answer the game's "which packs are installed and where" call. Until L1 lands, S26 works against a stub that reports only the base pack.

## 12. Conflicts resolved

| Conflict | Decision |
|---|---|
| Fun lens: never sell currency. Owner: coins can be bought later | Owner wins. Money buys coins and looks only; performance needs Embers, feats or trials, which money never buys |
| Cars per race: fun 8; components 6 phone, 12 desktop | Components' recommended answer (6 phone, 12 desktop); Knockout 6 everywhere; star 1 is "top half" so it means the same on both |
| Phone frame rate: components budget at 30; look recommends 60 | 60 with Auto resolution; 30 offered if missed; budgets rewritten for 60 |
| Download: look 200 MB; owner 500 MB is fine | Target 350 MB, ceiling 500 MB; 16 cars fit by sharing one trim sheet and shrinking lightmaps |
| Drift entry 70 km/h and 15 to 45 degrees (fun) against the prototype's 43 km/h and 18 to 42 | Keep the prototype; Charge fills only above 50 km/h and 10 degrees |
| Prototype boost meter (0 to 1, usable in a drift, +25%) | Replaced by 3 cells, no boost while drifting, +20% |
| Crash scene: components 3 cuts, look 15% speed, fun 0.3 times | One shot, 0.3 times for 1.5 s with a 40 degree orbit; takedown inset at real speed (a slow inset needs a replay system the phone budget cannot afford) |
| Contact impulses (components) against velocity change (prototype) | Prototype method |
| New shared modules in the launcher kit (components) | Built in the game first, promoted later; game builders never edit launcher files |
| Item boxes and roulette (components) against Supply Gates (fun) | Supply Gates and the fun gadget list |
| Catch up: components up to +8% top speed | Fun rule: line and braking only, never above the car's limits |
| Tracks: fun 4 layouts with day and night; look 3 themed places | Superseded by the owner's "different tracks": 6 places, each with a Circuit and a Sprint layout, both lights (36 variants); a seventh place is the first expansion |
| Resolution: look "50 to 100%, above Auto only"; prototype up to 200% | Auto default; phones 50 to 100%, desktop up to 200%; lower values kept as a battery saver |
| Unleash on touch: two finger tap (fun) | A button that appears when Charge is full |
| Reset: prototype last checkpoint, standing | Fun rule: 30 m back on the line at 60% of line speed, ghosted |
| Car levels (owner) against the old Street, Sport and Hyper classes (190 to 310 km/h) | Levels replace classes. The top speed spread shrinks to 200 to 252 km/h so the ladder spans at most about 9% of lap time and lower cars can still win |
| Higher levels are faster (owner) against "Earned speed" and "opponents never scale with what you own" | Events cap the level and set the field; your car only chooses where you sit inside that cap; going lower pays the Underdog bonus |
| Skills (owner) against "every speed gain comes from a skill act" | Every skill runs on the Charge meter: triggered skills spend a cell, passives only improve acts the driver performed. Caps 1.5% for one skill, 2.5% for a pair; every triggered skill has a tell and a counter; Unleash beats every mark |
| Skills against Time attack medals | Medals are Pure (skills off); an Open board keeps skills-on times without pay |
| Skills against difficulty (Rookie "never targets you") | Rookie opponents use skills slowly and never aim Contact skills at the player |
| Hover cars (owner) against one car system | Hover is a variant of `car.gd`: the same four rays with other numbers and a helper for pad maths; same physics cost |
| Odyssey challenges "once in a while" against no server | A seeded 28 day calendar from the device date; backward clock changes are ignored; forward jumps tolerated and flagged; progress kept per car so a miss never costs earned trials |
| Level colours against "only ember, teal and white" for information | On track level is shown by white light geometry and pips; colours appear only in menus and the garage |
| Unlock-only cars and Odyssey cars against "nothing needed that cannot be earned" for players who missed a window | Every Odyssey car returns every 8 weeks with an Encore in every cycle; loaners cover any event whose rules you cannot meet |
| Three places with 12 variants against the owner's "different tracks" | Six places with Circuit and Sprint layouts (36 variants); phone places shrink to about 34 MB each with compressed lightmaps and a shared prop atlas so the phone base stays near 335 MB |
| A paid game against coins sold for real money later (owner's earlier decision) | Both stand; the recommendation is that the coin store is built and switched off at launch, and that later sales are cosmetics and expansions. The owner decides |
| Phone download ceiling 500 MB against "up to 5 GB, more on laptops and Windows" | Separate packs: the phone base stays at about 335 MB; the desktop base is about 1.3 GB, about 5 GB with High Detail, and optional packs beyond that on laptops and Windows |
| "High level ray tracing mode" against an engine whose stable release has no ready-made ray traced effects | Apex is a complete non ray traced top tier today; ray tracing is added only for what the spike proves, and nothing is called ray tracing until then |
| Slow motion crash scenes against split screen | No slow motion with more than one human; the wreck camera orbit plays at real speed during the reset |
| Online play against physics that is not deterministic across devices | A server-authoritative design with prediction, not lockstep; today's code only has to be input-driven and snapshot-able |
| Bots filling seats (owner) against fair results | Bots use the ten rival drivers at the lobby's difficulty and pay the human nothing when they drive the human's car |
| Story with characters against art scope and "no AI slop" | No human faces or bodies: drivers are told through their cars, radio text and a few stills, all held to the quality bar |
| Local play pay against farming | Local pays nothing except the host's mastery |

## 13. Defaults taken (the owner can overrule any)

1. Shop sells nothing that makes a car faster: kept, refined by the owner's coin decision (section 6).
2. Street events have light traffic: yes, some Saltline and Kiln events, never Time attack.
3. Phones steer by touch with auto accelerate; tilt is an option.
4. "Trigger sensitivity" means dead zone, curve and travel now; push-back resistance is a later native spike.
5. Cars per race: 6 on phones, 12 on Mac and PC.
6. Crashes cost time, not progress: damage is mostly visual with a mild pull, repaired on respawn; "Realistic damage" off by default.
7. Ray tracing is hidden everywhere until proven; Ultra offers "Enhanced reflections".
8. Phones default to 60 frames with resolution lowering itself; 30 as a battery saver.
9. The coins and Embers split, the prices and the admin opening gesture are proposals.
10. Five levels: Common, Rare, Epic, Legendary, Odyssey. No sixth level.
11. 16 cars at launch (4, 4, 4, 2, 2), 4 of them hover; the six old names kept for Common and Rare cars.
12. One level step is worth at most 2% of lap time; one skill at most 1.5%, a pair 2.5%.
13. Skills are fixed to their car, not swappable; one triggered skill per car at most.
14. Skill ranks II and III cost Embers and need mastery 5 and 10; never coins or money.
15. Unlock conditions: Rook 5 Knockout wins at Pro or Legend; Wraith the District 4 finale; Cinder mastery 10 on 3 cars; Halo 5 grudges settled.
16. Odyssey Windows: 7 days every 28 days, the two Odyssey cars alternating, a 2 day Encore every cycle, District 3 cleared to enter, 5 trials at Pro or Legend.
17. Clock cheating forward is tolerated and flagged, not blocked, until there is a server.
18. Events cap the level and set the field; Underdog bonus +25% a level, at most +50%; loaners pay × 0.8.
19. Time attack medals are skills-off.
20. Daily Run uses a loaner car of the day, Common to Legendary.
21. Six places at launch with a Circuit and a Sprint each; the build order is Saltline, Kiln, Terrace, Spire Heights, Vault Line, Mirefield.
22. Story: 5 chapters of 8 missions, chapter n opens with district n, bosses settle grudges and count toward Halo, no human faces.
23. Versus pays half in My garage and nothing in Showroom or Balanced; Balanced scales every car to the Epic band.
24. Split screen: none on phones, 2 players on tablets, up to 4 on Mac and PC; guests drive the host's cars; local pays nothing but host mastery.
25. Same room play on separate devices waits for online.
26. Online: server authoritative, 20 Hz snapshots, bots take over dropped humans and return control within 30 s, Capped or Balanced only.
27. A one-time price (suggested 14.99 to 24.99 US dollars on desktop, 4.99 to 9.99 on phones), the coin store switched off at launch, later sales limited to cosmetics and expansions.
28. The top tier is named Apex and assumes an RTX 4070 or RX 7800 XT class card with 12 GB of video memory.
29. Pack sizes: phone base about 335 MB; desktop base about 1.3 GB; High Detail about 3.3 GB; Scenes about 0.4 GB; Photo, Fine light and Studio sound packs beyond 5 GB on laptops and Windows.
30. The quality bar's two typefaces are the launcher's two shipped fonts.

## 14. Open risks, ranked

| Risk | Cheapest proof |
|---|---|
| 1. Scope: 16 cars, 6 places, 40 missions, split screen and Apex for one founder with AI builders | Hold the order in section 7A (one place, one car, camera, sound first); time Saltline and Blade end to end; if a place takes more than 3 weeks, launch with 4 places and ship Vault Line and Mirefield as free updates; cut to 12 cars (one fewer per level from Common to Epic) if a finished car takes more than 2 days |
| 2. Six script-driven cars plus AI and skills at 60 frames on a G99 | S4's headless 6-car benchmark on the phone with `--perf`, with one hover car and one skill car, before any art |
| 3. Charge and Unleash may not be fun | Fun tests on the grey track with the owner after S2: drift by ear, first Unleash reaction, drift beats braking |
| 4. Looking generated or inconsistent (the owner's "not AI slop") | Run the section 7A critic pass on the first Saltline sector and the Home screen before any more art is made |
| 5. Levels and skills may make races feel bought or decided by the car | S16's benchmark laps per level and S18's balance test; then the owner races a Pro field one level up in a Common car and says whether he could win |
| 6. Today's code not ready for online (hidden global state, a single player assumption) | S23's record and replay and snapshot round trip tests as soon as the S2, S3 and S4 follow-ups land |
| 7. Hover handling may feel floaty or slow rather than fast | S17's test course on the phone with the owner, side by side with Blade, before any hover art |
| 8. Phone download over 350 MB with 16 cars and 6 places | Export the phone pack after the first four final cars and one place; measure the share per car |
| 9. Global engine state leaking into the launcher | S0's enter and leave snapshot test |
| 10. Apex not reaching "super realism" without ray tracing | Light Saltline at Apex with the High Detail assets and compare screenshots blind against two shipped racing games at the same time of day |
| 11. Shader compile stutter on phones the first time each material is seen | Count first-frame hitches on the phone with and without the loading warm-up, including the garage |
| 12. Lightmaps and probes in the phone renderer | Bake the grey track and load it on the phone |
| 13. Cars resembling real or concept cars; generator commercial terms unread | Side by side check against ten real and concept cars; read the generator's terms before any generated model ships |
| 14. Split screen budget on tablets | Run 2 views of Kiln in rain on the reference tablet with `--perf` |
| 15. Odyssey Windows too rare or too hard for a casual player | S19's two year date table plus S8's simulated player: a player who plays 3 days a week earns both Odyssey cars within 16 weeks |
| 16. Launcher pack download and signing on phones | L1's resume test on his phone over a dropped connection |
| 17. Admin bypass reaching a public build | `release_check.gd` on an exported pack |
| 18. Which physics engine the launcher actually runs | Print the setting inside the launcher; pin it |
| 19. Takedown inset (second camera) costs too much on Medium | Measure one inset on the phone with `--perf` |
| 20. Ray tracing unproven | The spike in S14; the menu row stays hidden until it passes |
| 21. Trigger push-back not available | Read the engine's input docs and try the owner's controller |
