extends SceneTree
## Owner tool: sets the admin code. Run once, then keep the code to yourself:
##   godot --headless --path <project> --script res://games/unleashed/admin/set_code.gd -- 123456
## Writes res://games/unleashed/admin/data/admin_code.json with a random salt and the
## salted SHA-256 of the code (the code itself is never stored). Lives in admin/, so it
## is left out of a release too.

const Core := preload("res://games/unleashed/admin/admin_core.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not Core.valid_code_shape(args[0]):
		print("usage: --script res://games/unleashed/admin/set_code.gd -- <6 digits>")
		quit(1)
		return
	var crypto := Crypto.new()
	var salt := crypto.generate_random_bytes(16).hex_encode()
	var f := FileAccess.open(Core.CODE_FILE, FileAccess.WRITE)
	if f == null:
		print("cannot write %s" % Core.CODE_FILE)
		quit(1)
		return
	f.store_string(JSON.stringify({"salt": salt, "hash": Core.hash_code(salt, args[0])}, "\t") + "\n")
	f.close()
	print("admin code set")
	quit(0)
