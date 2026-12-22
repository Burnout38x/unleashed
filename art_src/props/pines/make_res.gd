extends SceneTree
## Turns art_src/props/pines/pines_meshes.json (written by build_pines.py) into the game's meshes and
## materials in tracks/shared/flora. Run after the textures are imported:
##   Godot --headless --path <project> --import
##   Godot --headless --path <project> --script <project>/art_src/props/pines/make_res.gd
## (art_src has a .gdignore, so the script and the json are read by their file path)
## Optional: -- <json file path> <res:// folder> to build into another folder. Each file is saved under
## a temporary name and then renamed, so a reader never sees half a file.

const SRC := "art_src/props/pines/pines_meshes.json"
var DIR := "res://games/unleashed/tracks/shared/flora/"


func _save(res: Resource, path: String) -> void:
	var ext := path.get_extension()
	var tmp := path.get_basename() + "_tmp_save." + ext
	ResourceSaver.save(res, tmp)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	res.take_over_path(path)


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var src := ProjectSettings.globalize_path("res://") + SRC
	if a.size() >= 2:
		src = a[0]
		DIR = a[1]
	var shader: Shader = load(DIR + "pine_foliage.gdshader")
	var mats := {}
	for suf in ["", "_1k"]:
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("albedo_tex", load(DIR + "pines_albedo%s.png" % suf))
		m.set_shader_parameter("nrt_tex", load(DIR + "pines_nrt%s.png" % suf))
		var path := DIR + ("pines_phone.tres" if suf != "" else "pines.tres")
		_save(m, path)
		mats[suf] = load(path)
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var sum := {}
	for tree: String in d["trees"]:
		var t: Dictionary = d["trees"][tree]
		sum[tree] = {}
		for lv: String in ["near", "mid", "far", "phone"]:
			var m: Dictionary = t[lv]
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var pos: Array = m["pos"]
			var nrm: Array = m["nrm"]
			var uv: Array = m["uv"]
			var uv2: Array = m["uv2"]
			var col: Array = m["col"]
			for k in pos.size() / 3:
				st.set_normal(Vector3(nrm[k * 3], nrm[k * 3 + 1], nrm[k * 3 + 2]))
				st.set_uv(Vector2(uv[k * 2], uv[k * 2 + 1]))
				st.set_uv2(Vector2(uv2[k * 2], uv2[k * 2 + 1]))
				st.set_color(Color(col[k * 4], col[k * 4 + 1], col[k * 4 + 2], col[k * 4 + 3]))
				st.add_vertex(Vector3(pos[k * 3], pos[k * 3 + 1], pos[k * 3 + 2]))
			for i: int in m["idx"]:
				st.add_index(i)
			st.generate_tangents()
			var mesh := st.commit()
			mesh.surface_set_material(0, mats["_1k" if lv == "phone" else ""])
			# room for the wind and the size change
			var bb := mesh.get_aabb().grow(0.6)
			mesh.custom_aabb = AABB(bb.position * 1.15, bb.size * 1.15)
			_save(mesh, DIR + "pine_%s_%s.res" % [tree, lv])
			sum[tree][lv] = int(m["tris"])
	print("pines: ", JSON.stringify(sum))
	quit()
