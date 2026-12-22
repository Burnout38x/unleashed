# Home screen: lines for the integration builder

`ui/menus/screens/main_menu.gd` is the home screen now (ui/home/ holds its parts). The Daily Run entry opens through
`ui/versus/screen_host.gd`, so it works before `"daily"` is registered. When convenient add to `ui/menus/menu_app.gd` `SCREENS`:

```gdscript
	"daily": "res://games/unleashed/daily/daily_screen.gd",
```

## Coins and Embers on every screen (ui/menus/screen.gd or menu_app.gd)

`ui/home/wallet_chip.gd` is the one control (coin and Ember icons with numbers, hides without the economy). Home already
shows it in its header. For every other screen add it once to the header in `make_page()` (screen.gd), after the titles:

```gdscript
const WalletChip := preload("res://games/unleashed/ui/home/wallet_chip.gd")
	...
	var chip := WalletChip.new()
	header.add_child(chip)
```

and call `chip.refresh()` in a screen's `refresh()` (or find it by name `Wallet`). Screens that already print the coins in a subtitle
(shop, garage) can drop that text.

## Menu test steps changed (tests/menu_test.gd)

- `_focus_to`: goes down or up first as before; level with the target, or after visiting the same control twice, it goes sideways (the home has two columns and the car between them).
- `_phone_sideways`: "the main menu shows at least 4 whole rows" and its dense row check are replaced by "every entry is whole on screen at once" (`_whole_entries`) and the no-ellipsis check.
- `_walk` and `_home_checks` (new) use the same tile names: `Tile_career`, `Tile_story`, `Tile_quick_race`, `Tile_versus`, `Tile_time_attack`, `Tile_garage`, `Tile_shop`, `Tile_settings`, `Tile_test_drive`, `Tile_daily`, `Tile_continue`, `Car`.
