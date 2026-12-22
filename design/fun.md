# Unleashed: fun and core loop

## 1. Purpose and player
Unleashed is for someone with 3 to 15 minutes who wants to feel fast, clever and a little dangerous. That might be a commute on a phone, the sofa with a PlayStation controller, or an evening at a PC. Players come for three feelings: speed earned by skill, a clean drift through a bend, and revenge on the car that wrecked them last lap. Each race tells one whole story: a start, a rival, a crash and a finish.

## 2. Core loop
**30 seconds**
1. Drift through a bend to fill Charge.
2. Choose a line: slipstream a rival or hit a pickup gate.
3. Spend Charge as boost, or save it for Unleash.
4. Collide. A takedown pays you; a wreck costs about 3 s and you are back in control.

**5 minutes**
1. A 5 s intro names this race's Rival.
2. Three laps, or the Knockout countdown.
3. Results: your position, your stars, a replay of your best takedown, and one tip ("lost 2.1 s braking in sector 2").

**1 hour**
1. Clear a district: 6 events, about 35 minutes.
2. Unlock a car, open a new district, settle a Rival grudge.
3. Replay an event for 3 stars or a medal.

## 3. Driving feel (starting values to tune in grey box)
- **Classes** (top speed shown): Street 190 to 220 km/h, Sport 230 to 260, Hyper 270 to 310.
- **Drift start**: press Drift while steering more than 20% at over 70 km/h. The rear lets go over 0.15 s.
- **Drift hold**: steering sets the angle between 15 and 45 degrees. The car loses only 3% of its speed a second, so a drift is never slower than braking.
- **Drift end**: release Drift, or the angle falls under 10 degrees, or speed drops under 50 km/h. Straighten within 0.4 s for a "clean exit" bonus of +0.2 cell.
- **Charge**: a meter of 3 cells.
  - Drifting fills 1 cell in 2.5 s, or in 1.7 s at 30 to 45 degrees.
  - A near miss within 1 m at over 120 km/h adds 0.25 cell.
  - Slipstream (within 18 m behind and 3 m to the side, for at least 0.8 s) adds 0.4 cell a second and cuts drag by 6%.
  - A takedown adds 1 cell.
- **Boost**: hold to use 1 cell every 2 s for +20% top speed. It does not work while drifting.
- **Unleash** (the signature move): when all 3 cells are full, press Boost and Drift together. For 4 s you get +30% speed, 3 times the mass in collisions (any contact is a takedown) and immunity to gadgets. It empties the meter.
- **Collisions**: side contact above 25 km/h of relative speed shoves the lighter car. A rival is taken down when it hits a wall at over 60 km/h, spins past 120 degrees, or is hit by a car in Unleash. You wreck when you hit something solid head on at over 85 km/h. Wall grinding only scrubs speed.
- **Recovery**: a 1.5 s crash camera that you can skip. You reset 30 m back on the racing line at 60% speed and are ghosted (cannot collide) for 1.5 s. You get 0.5 cell of "Second Wind". The total cost is about 3 s.
- **Skill gap**: good players chain tight drifts, slipstream before they boost, save Unleash for a pack or the final straight, and turn near misses into takedowns. New players boost the moment they can and brake where they should drift.

## 4. Pickups
**Supply Gates** appear twice a lap, each a row of 4 canisters. You hold one gadget at a time. What you get depends on your position: leaders get defence, the middle gets attack, and the back gets catch up. Nothing hits the leader from across the track.

| Name | Effect | Counter | Positions |
|---|---|---|---|
| Cold Patch | Drops a 6 m frost puddle: 60% less grip for 1.2 s | Cross it without steering | 1 to 3 |
| Magnet Mine | Dropped; arms after 1 s, sticks to the next car and spins it 2 s later | Steer sharply 3 times, or touch another car to pass it on | 1 to 4 |
| Static Net | Fired forward and travels 120 m: the first car hit loses 35% speed for 2 s | Swerve; boosting through it halves the effect | 3 to 6 |
| Pulse Ram | 8 m shockwave that shoves nearby cars sideways | Hold brake to brace and take half the shove | 3 to 7 |
| Tow Line | Hooks a car up to 40 m ahead: pulls you for 1.5 s and slows them 10% | Drift past 25 degrees to snap it | 4 to 8 |
| Decoy | A copy of your car for 4 s; mines, nets and rivals target it | The copy shimmers and casts no shadow | 2 to 6 |
| Spare Cell | +1 Charge cell | None | 5 to 8 |

## 5. Modes
- **Circuit**: 8 cars, 3 laps, gadgets on. Finishing in the top 3 clears the event and earns 1 star. A win earns a second star. An event objective (such as "2 takedowns" or "no wrecks") earns the third.
- **Knockout**: 6 cars, 5 laps. Each time the leader finishes a lap, the car in last place is out. Whoever is last sees a warning 3 s before. You win by being the last car left and fail if you are knocked out. This mode is about surviving and never wrecking late.
- **Time attack**: solo, 3 laps, no gadgets, starting with 1 cell. You race your best ghost and the ghost for the next medal: Bronze, Silver, Gold, and Unleashed (the developer's time). There is no fail state. This mode is about perfect lines.
- **Grudge** (proposed, built after the first three): best of 3 short sprints against your Rival, one to one. It turns the Rival system into a story moment and reuses existing tracks.

## 6. Difficulty
| | Rookie | Pro | Legend |
|---|---|---|---|
| Rival pace (against a clean line) | 88 to 92% | 97 to 100% | 102 to 104% |
| Rival mistakes | 1 per 40 s | 1 per 90 s | 1 per 180 s |
| Aggression | never targets you | side checks you | hunts takedowns, drops Cold Patches at corner entries |
| Rival catch up | ±6% | ±3% | only slows rivals far ahead; never exceeds the car's limits |
| Assists on by default | steering help, auto brake | steering help | none |

**Position on catch up**: keep it small and honest. When rivals break physics to catch up, skilled players feel cheated, and they are the ones still playing in the tenth hour. The player gets help only from things they can see: gate odds, slipstream and Second Wind. Assists are separate toggles from difficulty.

## 7. Progression
- **Career**: 5 districts of 6 events each, with up to 3 stars per event. A district opens at 10 stars from the one before. A good new player clears about 2 districts in the first hour.
- **Earning**: 400 to 1,200 credits a race. There are 6 cars in 3 classes, costing 4,000 to 20,000 credits, so early on a new car comes every 25 to 40 minutes. Each car has a Mastery level, raised by drifting and takedowns, that unlocks cosmetic trails and horns.
- **Tuning**: 3 sliders per car, each a trade off (grip against drift, top speed against acceleration). There is no stat grind.
- **Rivals**: the rival who takes you down most often in a district becomes your named Rival. Taking that rival down pays double, and beating them in Grudge wins their paint scheme.
- **Tenth hour**: Legend difficulty; 4 medals on every track in both directions; a Daily Run built from the date (works offline); car mastery; grudges.
- **Flag**: the shop must not sell credits, cars or tuning. It would break the pacing and make the game pay to win. Sell cosmetics only.

## 8. Crash moments and scenes
- **Your wreck**: a full-screen replay at 0.3 times speed for 1.5 s. It plays during your reset, so it costs no extra time. Any input skips it.
- **Your takedown of a rival**: a picture-in-picture inset covering 30% of the screen, for 1.5 s at 0.5 times speed. You keep driving at full speed. There is never a full-screen cut while you are in control. At most one inset every 8 s, and none in the last 15 s of a race; those go to the results screen.
- **Photo finish**: if the gap is under 0.3 s, a 0.8 s slow motion moment after the line.
- **Scenes**: a Rival intro (5 s), a district unlock (10 to 15 s), a finale (30 s). After the first viewing, any button skips them. Holding a button for 0.5 s always skips them.
- **Setting**: Crash camera Full, Inset only or Off.

## 9. Feel through the hands
- **Controller rumble**:
  - Low rumble that rises with speed, from 10% to 25% strength.
  - Drift: a 30% high-frequency buzz, plus a 60 ms pulse each time a cell fills.
  - Boost: a 120 ms punch at 70%.
  - Unleash: an 80% punch, then pulses in time with the engine.
  - Contact: strength matches the impact, up to 100% for 250 ms.
  - Wreck: 100% for 400 ms, then silence.
  - Pickup: a double tick.
- **Phone**: short haptic taps for a filled cell, a pickup, a takedown and the Knockout warning, and heavy patterns for a wreck and for Unleash. Never a constant buzz.
- **Trigger settings**:
  - Deadzone from 0 to 20%.
  - Curve: linear, progressive or sharp.
  - Full power reached at 70 to 100% of trigger travel.
  - On controllers with resistive triggers: brake resistance that rises as the wheels lock, and throttle resistance while drifting. The engine does not expose these, so they need native code; this is a risk for G9.
- Vibration strength 0 to 100%; haptics Off, Light or Full.

## 10. Missing or weak, ranked
1. **No signature hook**: "street plus kart chaos" describes a genre, not a game. Fix: Charge leading to Unleash, plus named Rivals. Every design decision should feed these two.
2. **Phone controls are undefined**: Fix: auto accelerate on, touch steering on the left (tilt optional), Drift, Boost and Gadget buttons on the right at least 64 dp, and Unleash on a two-finger tap.
3. **Crash scenes take control away**: Fix: the rules in section 8.
4. **Too much scope for one founder**: Fix: 4 track layouts, each run forwards and in reverse, by day and by night (16 variants), and 6 cars.
5. **No street feel**: Fix: light traffic (8 to 12 cars) in 2 street districts, which also feeds near misses.
6. **Knockout feels unfair after a late reset**: Fix: the 3 s warning, the ghost period, and identical reset rules for rivals.
7. **Few reasons to replay**: Fix: medals, the Daily Run and car mastery.

## 11. Fun tests (grey box: one car, one track)
1. With the HUD hidden, can testers tell a good drift from sound and rumble alone?
2. Do 4 out of 5 new testers start a drift on purpose within their first lap?
3. Is a full drift through the hairpin faster than braking through it?
4. By lap 3, do testers slipstream before boosting without being told?
5. Does the first Unleash make testers react out loud?
6. Is a wreck plus its reset 3.5 s or less, with no complaints about the time lost?
7. Do lap times still improve after 10 laps?
8. Capped at 30 fps on touch controls, is the car still easy to steer?
9. After 15 minutes, do testers ask for one more go without prompting?
10. Against one rival car on a fixed line, does contact feel fair from both sides?

## 12. Questions for James
1. May the shop sell anything that makes a car faster? Recommended: no. Cosmetics only.
2. Should street events have ordinary traffic? Recommended: yes, light traffic in 2 of 5 districts, never in Time attack.
3. Should phones steer by touch or by tilt by default? Recommended: touch with auto accelerate, tilt as an option.
