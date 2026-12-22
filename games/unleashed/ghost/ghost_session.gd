extends Node
## Time attack ghosts for one race (DESIGN.md section 5): your best ghost and the next medal's ghost,
## see through and never in the way. Records the player's laps (recorder/recorder.gd), keeps the best
## on the Pure board (skills off) and saves it (ghost_store.gd), and runs the ghost laps beside the
## live lap: every ghost restarts when the player crosses the line, and waits on the line when it is done.
##
##   GhostSession.attach(race)        # Time attack and Daily Run races only; null otherwise
## config keys read: mode, track, player_car, skills, event_type ("daily" uses the slot "ghost-daily"),
## direction, light, "ghosts": false to switch off, "ghost_force": true for headless tests.

const Data := preload("res://games/unleashed/ghost/ghost_data.gd")
const Store := preload("res://games/unleashed/ghost/ghost_store.gd")
const Medal := preload("res://games/unleashed/ghost/medal_ghost.gd")
const Player := preload("res://games/unleashed/ghost/ghost_player.gd")
const Recorder := preload("res://games/unleashed/recorder/recorder.gd")

const COLOURS := {"best": Color(0.12, 0.88, 0.81), "bronze": Color(0.72, 0.5, 0.3), "silver": Color(0.85, 0.88, 0.92),
		"gold": Color(0.98, 0.78, 0.25), "unleashed": Color(1.0, 0.42, 0.1)}

var race: Node
var manager: Node
var recorder: Node
var key := ""
var board_pure := true
var best: Dictionary = {}
var medal := ""
var medal_ghost: Dictionary = {}
var players: Array = []
## Seconds the ghosts run ahead of the line (a test and capture knob; 0 in play).
var lead_s := 0.0
var saved: Array = []
var _lap_start := 0.0
var _last_laps := 0


static func wanted(config: Dictionary) -> bool:
	if not bool(config.get("ghosts", true)):
		return false
	if DisplayServer.get_name() == "headless" and not bool(config.get("ghost_force", false)):
		return false
	return str(config.get("mode", "")) == "time_attack" or str(config.get("event_type", "")) == "daily"


static func attach(race_node: Node) -> Node:
	var cfg: Dictionary = race_node.get("config")
	if not wanted(cfg):
		return null
	var s: Node = (load("res://games/unleashed/ghost/ghost_session.gd") as Script).new()
	s.set("race", race_node)
	race_node.add_child(s)
	return s


func _ready() -> void:
	name = "GhostSession"
	manager = race.get("manager")
	var cfg: Dictionary = race.get("config")
	board_pure = str(cfg.get("skills", "pure")) in ["pure", "off"]
	var track: Object = manager.get("track")
	key = "ghost-daily" if str(cfg.get("event_type", "")) == "daily" else Store.slot_key(str(track.get("track_id")), str(cfg.get("direction", "fwd")), str(cfg.get("light", "day")))
	if bool(cfg.get("ghost_force", false)):
		Store.memory_only = true
	var me: Variant = manager.get("player")
	var ids: Array = [me.id] if me != null else []
	recorder = Recorder.attach(race, {"ghost_ids": ids, "force": bool(cfg.get("ghost_force", false))})
	if recorder != null:
		recorder.connect("lap_recorded", _on_lap)
	best = Store.load_key(key)
	var times: Dictionary = manager.call("medal_times")
	var laps := maxi(int(manager.get("laps")), 1)
	var best_race := float(best.get("lap_time", 0.0)) * laps if not best.is_empty() else 0.0
	medal = Medal.next_medal(best_race, times) if str(cfg.get("mode", "")) == "time_attack" else ""
	if not best.is_empty():
		_add(best, "Best", COLOURS["best"])
	if not medal.is_empty():
		medal_ghost = Medal.build(track, float(times[medal]) / laps, key + "-" + medal, str(cfg.get("player_car", "blade")))
		_add(medal_ghost, Medal.NAMES[medal], COLOURS[medal])


func _add(rec: Dictionary, label: String, tint: Color) -> void:
	var p := Player.new()
	p.set("recording", rec)
	p.set("label", label)
	p.set("tint", tint)
	race.add_child(p)
	players.append(p)
	p.visible = false


func _on_lap(_id: String, lap_time: float, samples: PackedByteArray) -> void:
	if not board_pure:
		return
	var cfg: Dictionary = race.get("config")
	var rec := Data.make(key, str(cfg.get("player_car", "blade")), lap_time, samples)
	var r := Store.save_if_best(rec)
	if bool(r["saved"]):
		best = rec
		saved.append(r)


func _physics_process(_delta: float) -> void:
	if manager == null or str(manager.get("state")) != "Racing":
		return
	var me: Variant = manager.get("player")
	if me == null:
		return
	if int(me.laps_done) != _last_laps:
		_last_laps = int(me.laps_done)
		_lap_start = float(manager.get("clock"))
	var t := float(manager.get("clock")) - _lap_start + lead_s
	var pos: Variant = me.position() if me.node != null else null
	for p: Node3D in players:
		p.call("show_at", t, pos)
