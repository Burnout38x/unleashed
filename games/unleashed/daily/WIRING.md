# S15 Daily Run: lines for the lead

## ui/menus/menu_app.gd, in SCREENS
```
	"daily": "res://games/unleashed/daily/daily_screen.gd",
```
(until then `ui/versus/screen_host.gd` opens it: `Host.open(app, "daily")`.)

## ui/menus/screens/main_menu.gd, in ENTRIES (the card tile; its status line can use `DailyRun.card`)
```
	["daily", "Daily Run", "One race a day in a loaner", "Today's race is the same for everyone. You drive a loaner car of the day, from Common to Legendary, and it pays once a day.", "calendar"],
```

## Pay: main.gd, in `start_race`, after `add_child(race)`
```
	if str(config.get("event_type", "")) == "daily" and race.get("manager") != null:
		race.get("manager").connect("results_ready", func(r: Dictionary) -> void:
				var paid: Dictionary = (load("res://games/unleashed/daily/daily_run.gd") as Script).call("settle", Data.economy(), config, r)
				last_daily_pay = paid)
```
and after the race, to show the result card: `menu.call("open", "daily", {"pay": last_daily_pay})` (with `var last_daily_pay := {}`
on main.gd). `settle` pays `economy.earn_daily_run(date)` once per date and only for a finished race.

## Clock rules
`DailyRun.today(profile.data["calendar"], DailyRun.now(), session)` goes through `calendar.gd` `observe`: a clock
turned back holds at the last day seen (no second pay), a jump forward is accepted and flagged `clock_jump`.
The menu screen takes `{"unix", "day", "profile"}` args for tests; with none it reads the real profile and clock.
Pass the same `session` dictionary the odyssey view passes, if there is one, so a forward jump is flagged.

## Daily ghost
`ghost/ghost_session.gd` uses the slot `ghost-daily` for `event_type: "daily"` automatically (lines in ghost/WIRING.md).
The slot is not cleared at midnight by itself: call `GhostStore.erase("ghost-daily")` when the day number changes.
