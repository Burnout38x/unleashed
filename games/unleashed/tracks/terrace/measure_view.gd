extends SceneTree
## The renderer's own count of what the phone scene draws, woods and tufts
## included: Terrace Pass's track_low.glb with its place script (flora, mist),
## its morning light, and a camera at the same eyes track_terrace_test uses
## (every 20th centre point, 1.5 m up, looking 15 points ahead; and the cams).
##   godot --rendering-method gl_compatibility --resolution 1280x720 --path <project> \
##         --script res://games/unleashed/tracks/terrace/measure_view.gd [-- high]
## Prints the worst views by primitives and draw calls, and a last line
## MEASURE <renderer> <tier> worst <primitives> at <eye>, <draw calls> draws at <eye>.

const DIR := "res://games/unleashed/tracks/terrace/"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var tier := "high" if args.has("high") else "phone"
	var scene: Node3D = (load(DIR + ("track.glb" if tier == "high" else "track_low.glb")) as PackedScene).instantiate()
	root.add_child(scene)
	var place_gd: Script = load(DIR + "place.gd")
	var lighting: Node = place_gd.call("make_lighting", tier, "morning_mist")
	if lighting != null:
		root.add_child(lighting)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "track.json"))
	var pts: Array[Vector3] = []
	for c: Array in data["centre"]:
		pts.append(Vector3(c[0], c[1], c[2]))
	var n := pts.size()
	var length := float(data["length_m"])
	var eyes: Array = []
	for i in range(0, n, 20):
		eyes.append([pts[i] + Vector3.UP * 1.5, pts[(i + 15) % n] + Vector3.UP * 1.0, "s %.0f" % (i * length / n)])
	for c: Array in data["cams"]:
		eyes.append([Vector3(c[0], c[1], c[2]), pts[int(float(c[3]) / (length / n)) % n] + Vector3.UP, "cam s %.0f" % float(c[3])])
	var cam := Camera3D.new()
	cam.fov = 62.0
	cam.far = 4000.0
	root.add_child(cam)
	cam.current = true
	for _k in 20:
		await process_frame
	if args.has("noflora"):
		for f: Node in root.find_children("Flora", "", true, false):
			f.queue_free()
	if args.has("nomist"):
		for f: Node in root.find_children("Mist", "", true, false):
			(f as Node3D).visible = false
	await process_frame
	if args.has("gpu"):
		# GPU time with and without the woods, the same eyes, averaged
		var vp := root.get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp, true)
		var sel: Array = []
		for k in range(0, eyes.size(), maxi(1, eyes.size() / 24)):
			sel.append(eyes[k])
		var totals := [0.0, 0.0]
		for pass_ in 2:
			if pass_ == 1:
				for f: Node in root.find_children("Flora", "", true, false):
					f.queue_free()
				await process_frame
			var worst := 0.0
			for e: Array in sel:
				cam.global_transform = Transform3D(Basis.looking_at((e[1] as Vector3) - (e[0] as Vector3), Vector3.UP), e[0])
				for _k in 4:
					await process_frame
				var acc := 0.0
				for _k in 10:
					await RenderingServer.frame_post_draw
					acc += RenderingServer.viewport_get_measured_render_time_gpu(vp)
				totals[pass_] += acc / 10.0
				worst = maxf(worst, acc / 10.0)
			print("GPU %s: mean %.2f ms, worst %.2f ms over %d eyes" % ["with the woods" if pass_ == 0 else "without", totals[pass_] / sel.size(), worst, sel.size()])
		print("MEASURE GPU woods add %.2f ms (mean)" % ((totals[0] - totals[1]) / sel.size()))
		quit()
		return
	var worst_p := [0, ""]
	var worst_d := [0, ""]
	var rows: Array = []
	for e: Array in eyes:
		cam.global_transform = Transform3D(Basis.looking_at((e[1] as Vector3) - (e[0] as Vector3), Vector3.UP), e[0])
		for _k in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		rows.append([prims, draws, e[2]])
		if prims > int(worst_p[0]):
			worst_p = [prims, e[2]]
		if draws > int(worst_d[0]):
			worst_d = [draws, e[2]]
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	if args.has("detail"):
		# the meshes in view at the worst eye, largest first
		for e: Array in eyes:
			if e[2] == worst_p[1]:
				cam.global_transform = Transform3D(Basis.looking_at((e[1] as Vector3) - (e[0] as Vector3), Vector3.UP), e[0])
		var planes := cam.get_frustum()
		var list: Array = []
		for mi: Node in root.find_children("*", "GeometryInstance3D", true, false):
			var g := mi as GeometryInstance3D
			if not g.is_visible_in_tree():
				continue
			var box := g.global_transform * g.get_aabb()
			var inside := true
			for pl: Plane in planes:
				var far_pt := Vector3(box.end.x if pl.normal.x < 0.0 else box.position.x, box.end.y if pl.normal.y < 0.0 else box.position.y, box.end.z if pl.normal.z < 0.0 else box.position.z)
				if pl.is_point_over(far_pt):
					inside = false
			if not inside:
				continue
			var tris := 0
			if g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
				var m := (g as MeshInstance3D).mesh
				tris = m.get_faces().size() / 3
			elif g is MultiMeshInstance3D:
				var mm := (g as MultiMeshInstance3D).multimesh
				tris = mm.mesh.get_faces().size() / 3 * mm.instance_count
			list.append([tris, String(g.name)])
		list.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
		for r: Array in list.slice(0, 18):
			print("    %6d %s" % [r[0], r[1]])
	for r: Array in rows.slice(0, 6):
		print("  %s: %d primitives, %d draw calls" % [r[2], r[0], r[1]])
	print("MEASURE %s %s worst %d primitives at %s, %d draw calls at %s" % [
			RenderingServer.get_current_rendering_method(), tier, worst_p[0], worst_p[1], worst_d[0], worst_d[1]])
	quit()
