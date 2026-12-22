extends SceneTree
## Turns art_src/props/rocks/rocks_meshes.json (build_rocks.py) into .res meshes and the four
## materials in tracks/shared/rocks. Run after importing the textures:
##   Godot --headless --path <project> --script <project>/art_src/props/rocks/make_res.gd
## Every file is saved under a temporary name, then renamed.

const SRC := "art_src/props/rocks/rocks_meshes.json"
const DIR := "res://games/unleashed/tracks/shared/rocks/"


func _save(res: Resource, path: String) -> void:
	var tmp := path.get_basename() + "_tmp_save." + path.get_extension()
	ResourceSaver.save(res, tmp)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	res.take_over_path(path)


func _mat(tex: String, suf: String, tile: Rect2, tri: Rect2, path: String) -> Material:
	var m := ShaderMaterial.new()
	m.shader = load(DIR + "rock.gdshader")
	m.set_shader_parameter("albedo_tex", load(DIR + "%s_albedo%s.png" % [tex, suf]))
	m.set_shader_parameter("normal_tex", load(DIR + "%s_normal%s.png" % [tex, suf]))
	m.set_shader_parameter("orm_tex", load(DIR + "%s_orm%s.png" % [tex, suf]))
	m.set_shader_parameter("tile_rect", Vector4(tile.position.x, tile.position.y, tile.size.x, tile.size.y))
	m.set_shader_parameter("tri_rect", Vector4(tri.position.x, tri.position.y, tri.size.x, tri.size.y))
	m.set_shader_parameter("tri_scale", 1.0 / 3.0 if tex == "rock" else 1.0 / 1.5)
	_save(m, DIR + path)
	return load(DIR + path)


func _initialize() -> void:
	var full := Rect2(0, 0, 1, 1)
	var mats := {
		"rock": _mat("rock", "", full, full, "rock.tres"),
		"rock_phone": _mat("rock", "_1k", full, full, "rock_phone.tres"),
		"mouth": _mat("mouth", "", Rect2(0, 0, 0.5, 1), Rect2(0.5, 0, 0.5, 0.5), "mouth.tres"),
		"mouth_phone": _mat("mouth", "_1k", Rect2(0, 0, 0.5, 1), Rect2(0.5, 0, 0.5, 0.5), "mouth_phone.tres"),
	}
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://") + SRC))
	var sum := {}
	for name: String in d:
		var m: Dictionary = d[name]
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
		var phone := name.ends_with("_phone")
		var key := ("mouth" if name.begins_with("mouth") else "rock") + ("_phone" if phone else "")
		mesh.surface_set_material(0, mats[key])
		_save(mesh, DIR + name + ".res")
		sum[name] = int(m["tris"])
	print("rocks: ", JSON.stringify(sum))
	quit()
