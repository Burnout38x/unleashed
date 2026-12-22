# Wiring for the rivals slice (S5)

Everything below is for the lead. The rules, records and screens are finished and tested without these lines.

## ui/menus/menu_app.gd
1. Add to `SCREENS` (after "story"):
   `"rivals": "res://games/unleashed/rivals/ui/rival_screen.gd",`
2. Handle the two requests the screen sends through `action_requested`:
   - `"rival_intro_done" {driver, district}`: the intro was accepted, start the race already set up.
   - `"race" {config}`: a Grudge match sprint (race config, `event_type` "grudge", `grid` 2). Run it with `Race.start(config)`.
3. Open: `app.open("rivals", {"page": "intro"|"record"|"offer", "district": n, "car": player_car, "difficulty": d})`.
   Add a "Rivals" row to the career screen that opens `record`, and a "Grudge match" row that opens `offer` (only when
   `rivals.offer(district)` is not empty).

## race/race.gd and race/race_manager.gd
- At the green light, for a career or story race: `var t = RaceTracker.new(); t.arm(driver_ids)` (ids of the AI slots).
- At the finish (once): `rivals.apply_race(t.summary()); t.disarm()`. It adds the grudge changes and takedown counts to `profile.data["rivals"]`.
- Career events: set the race config `"rival": rivals.rival_for(district)` (race.gd already puts that driver first, at the cap, `is_rival`).
  The finale of each district uses the same driver; the 5 s intro shows `RivalView.intro_card(rivals.info(id, district), narrow)`
  and calls `rivals.announce(district)` (emits `rival_named`).

## ui/results.gd and economy/
- Takedown pay: where `economy.earn_takedown(rival_flag, ...)` is called, use
  `rivals.takedown_pay(victim_id, district, difficulty, ctx)`; it passes the Rival flag (80 coins, 4 Embers, double 40 and 2).
- Grudge match won (best of 3, `GrudgeMatch` from `rivals.begin_match(district)`): call `rivals.settle(driver)`, not
  `economy.earn_grudge_win` directly. It pays 500 coins and 15 Embers, grants `rival_paint_<driver>`, resets the score and
  emits `grudge_settled` only the first time for that driver.
- economy/economy.gd `settle_grudge` (used by story bosses) emits `grudge_settled` on every settling. The unlock tracker counts a
  driver once, so Halo is safe; if you want the bus clean too, change in `settle_grudge`:
  `var first := int(rec.get("settled", 0)) == 0` before the increment, and `if first: Events.bus().grudge_settled.emit(driver)`.

## Save defaults and ai/
- No save change: records live in the existing `rivals` section of the profile ({grudge, takedowns_for, takedowns_against, settled}).
- No ai change: `ai/field.gd` already takes `{"rival": true}` and `ai/driver.gd` `is_rival` handles the Pro and Legend aim-first rule.

## quality/allow.json
- No new names: the ten driver names are already listed.
