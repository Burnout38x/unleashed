extends RefCounted
## Dents, scuffs and cracked glass on the graphics card (S7, DESIGN.md section 8).
##
## The shared car shaders (materials/car/) are never edited. Instead each car
## material that is a ShaderMaterial gets a per car copy whose shader is the
## original code with a small block added:
##   vertex:   up to MAX_DENTS dents push the surface along a world direction with
##             a smooth falloff and a little crumple noise, and bend the normal to
##             match, so light catches the crease (no mesh rebuild, no CPU work).
##   fragment: paint near a dent is scuffed (scratches through to primer and bare
##             metal, rougher, the clear coat's reflection cut); glass near the
##             crack point gets a spider web of cracks.
## Every ShaderMaterial on the car (paint, glass, car_part, frit) gets the
## vertex block so the parts of a panel move together; StandardMaterial3D trim
## cannot be converted from a script and keeps its own (it stays put).
##
## Everything is in car space (the look's space: nose -Z, ground y 0), so the
## uniforms change only when the car is hit or repaired, never per frame:
##   dmg_dent_a[i] = (centre.xyz, radius m), dmg_dent_b[i] = (push direction.xyz, depth m)
##   dmg_dent_count, dmg_crack = (point.xyz, radius), dmg_crack_amount 0..1
## and per mesh node, set once (instance uniforms): dmg_x0..2, the rows of the
## node's model to car space transform. A loose part keeps the rows it had on
## the car, so its dents fly with it.
## Cost: MAX_DENTS distance tests per vertex, plus one per pixel inside the
## scuff radius; nothing runs when dmg_dent_count is 0 except one branch.

const MAX_DENTS := 6
const MARK := "// S7 damage"

static var _cache := {}


## The damage version of a shader's code ("" when the code cannot take it).
static func patch_code(code: String, kind: String) -> String:
	if code.is_empty() or code.find(MARK) >= 0:
		return code
	if code.find("shader_type spatial") < 0:
		return ""
	var out := code
	var decl := "\n" + MARK + "\n" + _uniforms() + "\n"
	# declarations go right after the render_mode line (or the shader_type line)
	var at := _line_end_after(out, "render_mode")
	if at < 0:
		at = _line_end_after(out, "shader_type")
	out = out.insert(at, decl)
	var vbody := "\n\t" + MARK + "\n\tvec3 dmg_w; float dmg_m; vec3 dmg_sd; vec4 dmg_t;\n\tmat4 dmg_l = mat4(vec4(dmg_x0.x, dmg_x1.x, dmg_x2.x, 0.0), vec4(dmg_x0.y, dmg_x1.y, dmg_x2.y, 0.0), vec4(dmg_x0.z, dmg_x1.z, dmg_x2.z, 0.0), vec4(dmg_x0.w, dmg_x1.w, dmg_x2.w, 1.0));\n\tdmg_vertex(VERTEX, NORMAL, dmg_l, dmg_w, dmg_m, dmg_sd, dmg_t);\n\tdmg_world = dmg_w; dmg_mark = dmg_m; dmg_scratch_dir = dmg_sd; dmg_transfer = vec4(dmg_t.rgb, dmg_t.a); dmg_crush = dmg_crush_of(dmg_w);\n"
	var vpos := _body_start(out, "vertex")
	if vpos >= 0:
		out = out.insert(vpos, vbody)
	else:
		out += "\nvoid vertex() {" + vbody + "}\n"
	var frag := ""
	if kind == "paint":
		frag = _paint_fragment(out)
	elif kind == "glass":
		frag = _glass_fragment(out)
	elif kind == "lamp":
		frag = _lamp_fragment(out)
	if not frag.is_empty():
		var fend := _body_end(out, "fragment")
		if fend < 0:
			return ""
		out = out.insert(fend, frag)
	return out


## A shader with the damage block, cached per source shader and kind.
static func patched_shader(src: Shader, kind: String) -> Shader:
	if src == null:
		return null
	var key := "%d:%s" % [src.get_instance_id(), kind]
	if _cache.has(key):
		return _cache[key]
	var code := patch_code(src.code, kind)
	var sh: Shader = null
	if not code.is_empty():
		sh = Shader.new()
		sh.code = code
	_cache[key] = sh
	return sh


## A per car copy of a material with the damage block, or null when it cannot take one.
static func damage_material(mat: Material, kind: String) -> ShaderMaterial:
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var sh := patched_shader(sm.shader, kind)
		if sh == null:
			return null
		var copy := sm.duplicate() as ShaderMaterial
		copy.shader = sh
		copy.next_pass = sm.next_pass
		return copy
	if mat is BaseMaterial3D:
		return _from_standard(mat as BaseMaterial3D)
	return null


## The kind of damage a material shows, from its shader's file name.
static func kind_of(mat: Material) -> String:
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
		var p := (mat as ShaderMaterial).shader.resource_path.get_file()
		if p.begins_with("car_paint"):
			return "paint"
		if p.begins_with("glass"):
			return "glass"
		if p.begins_with("lamp") or p.begins_with("screen"):
			return "lamp"
	if mat is BaseMaterial3D and (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return "glass_std"
	return "part"


## A StandardMaterial3D (the lamp emitters: lights_on, brake, reverse,
## indicator) as a ShaderMaterial on damage/lamp_std.gdshader with the damage
## block: albedo, roughness, metallic and emission copied. sync_standard()
## copies them again when the look loader changes the source (light states).
const LAMP_STD := "res://games/unleashed/damage/lamp_std.gdshader"

static func _from_standard(mat: BaseMaterial3D) -> ShaderMaterial:
	var sh := patched_shader(load(LAMP_STD) as Shader, "lamp")
	if sh == null:
		return null
	var out := ShaderMaterial.new()
	out.shader = sh
	sync_standard(out, mat)
	return out


static func sync_standard(out: ShaderMaterial, mat: BaseMaterial3D) -> void:
	out.set_shader_parameter("albedo", mat.albedo_color)
	out.set_shader_parameter("roughness", mat.roughness)
	out.set_shader_parameter("metallic", mat.metallic)
	var e := mat.emission if mat.emission_enabled else Color.BLACK
	out.set_shader_parameter("emission", e)
	out.set_shader_parameter("emission_energy", mat.emission_energy_multiplier if mat.emission_enabled else 0.0)
	out.set_shader_parameter("alpha_on", 1.0 if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else 0.0)


static func clear_cache() -> void:
	_cache.clear()


static func _uniforms() -> String:
	return """uniform vec4 dmg_dent_a[%d];
uniform vec4 dmg_dent_b[%d];
uniform vec4 dmg_dent_c[%d];
uniform int dmg_dent_count = 0;
uniform vec4 dmg_crack = vec4(0.0, -1000.0, 0.0, 0.0);
uniform float dmg_crack_amount = 0.0;
uniform float dmg_scuff = 1.0;
instance uniform vec4 dmg_x0 = vec4(1.0, 0.0, 0.0, 0.0);
instance uniform vec4 dmg_x1 = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 dmg_x2 = vec4(0.0, 0.0, 1.0, 0.0);
varying vec3 dmg_world;
varying float dmg_mark;
varying vec3 dmg_scratch_dir;
varying vec4 dmg_transfer;
varying float dmg_crush;

float dmg_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float dmg_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(dmg_hash(i), dmg_hash(i + vec3(1, 0, 0)), f.x), mix(dmg_hash(i + vec3(0, 1, 0)), dmg_hash(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(dmg_hash(i + vec3(0, 0, 1)), dmg_hash(i + vec3(1, 0, 1)), f.x), mix(dmg_hash(i + vec3(0, 1, 1)), dmg_hash(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

// how pushed in a car space point is, 0..1 (lamps go out where it is crushed)
float dmg_crush_of(vec3 w) {
	float c = 0.0;
	for (int i = 0; i < %d; i++) {
		if (i >= dmg_dent_count) {
			break;
		}
		vec4 a = dmg_dent_a[i];
		float t = length(w - a.xyz) / max(a.w, 0.01);
		c = max(c, (1.0 - smoothstep(0.2, 0.9, t)) * smoothstep(0.02, 0.07, dmg_dent_b[i].w));
	}
	return c;
}

void dmg_vertex(inout vec3 v, inout vec3 n, mat4 m, out vec3 o_world, out float o_mark, out vec3 o_dir, out vec4 o_tr) {
	o_tr = vec4(0.0);
	o_mark = 0.0;
	o_dir = vec3(1.0, 0.0, 0.0);
	vec3 w = (m * vec4(v, 1.0)).xyz;
	o_world = w;
	if (dmg_dent_count <= 0) {
		return;
	}
	vec3 disp = vec3(0.0);
	vec3 grad = vec3(0.0);
	float mark = 0.0;
	for (int i = 0; i < %d; i++) {
		if (i >= dmg_dent_count) {
			break;
		}
		vec4 a = dmg_dent_a[i];
		vec4 b = dmg_dent_b[i];
		vec3 d = w - a.xyz;
		float r = max(a.w, 0.01);
		float dist = length(d);
		float mk = 1.0 - smoothstep(r * 0.55, r * 1.35, dist);
		if (mk > mark) {
			o_tr = dmg_dent_c[i];
		}
		mark = max(mark, mk);
		if (dist >= r || b.w <= 0.0) {
			continue;
		}
		float t = dist / r;
		// smooth bowl with a crumpled rim: (1 - t^2)^2, broken up by noise
		float bowl = (1.0 - t * t);
		float crumple = 0.7 + 0.6 * dmg_noise(w * 9.0 + a.xyz);
		float f = b.w * bowl * bowl * crumple;
		disp += b.xyz * f;
		// gradient of the falloff, for the normal
		vec3 dir = d / max(dist, 0.0001);
		grad += dir * (-4.0 * t * bowl / r) * b.w * crumple;
		o_dir = normalize(cross(b.xyz, vec3(0.0, 1.0, 0.0)) + vec3(0.0001));
	}
	o_mark = mark;
	if (dot(disp, disp) <= 0.0) {
		return;
	}
	mat3 m3 = mat3(m);
	float s2 = max(dot(m3[0], m3[0]), 0.000001);
	// car space displacement back to model space (rotation and uniform scale)
	v += transpose(m3) * disp / s2;
	vec3 nw = normalize(m3 * n);
	vec3 push = normalize(disp);
	float along = dot(push, nw);
	vec3 gt = grad - nw * dot(grad, nw);
	nw = normalize(nw + gt * along * 1.0);
	n = normalize(transpose(m3) * nw);
	o_world = (m * vec4(v, 1.0)).xyz;
}

// scratches: long thin streaks along the scrape, 0..1
float dmg_scratches(vec3 w, vec3 dir) {
	vec3 q = w * 38.0;
	float along = dot(q, dir);
	vec3 across = q - dir * along;
	float lines = dmg_noise(across * 2.6 + vec3(0.0, 0.0, along * 0.05));
	float streak = smoothstep(0.62, 0.78, lines);
	float breakup = smoothstep(0.35, 0.65, dmg_noise(q * 0.35));
	return streak * breakup;
}

// the broad scrape band: wide streaks that still read at racing distance
float dmg_band(vec3 w, vec3 dir) {
	vec3 q = w * 7.0;
	float along = dot(q, dir);
	vec3 across = q - dir * along;
	return smoothstep(0.45, 0.7, dmg_noise(across * 1.7 + vec3(0.0, 0.0, along * 0.08)));
}
""" % [MAX_DENTS, MAX_DENTS, MAX_DENTS, MAX_DENTS, MAX_DENTS]


static func _paint_fragment(code: String) -> String:
	var s := "\n\t" + MARK + "\n\tif (dmg_mark > 0.001) {\n"
	s += "\t\tfloat dmg_b = dmg_band(dmg_world, dmg_scratch_dir) * dmg_mark * dmg_scuff;\n"
	s += "\t\tfloat dmg_s = max(dmg_scratches(dmg_world, dmg_scratch_dir) * dmg_mark * dmg_scuff, dmg_b * 0.55);\n"
	s += "\t\tfloat dmg_deep = smoothstep(0.55, 1.0, dmg_s);\n"
	s += "\t\tfloat dmg_haze = dmg_mark * dmg_mark * 0.55 * dmg_scuff;\n"
	s += "\t\tvec3 dmg_primer = vec3(0.46, 0.46, 0.44);\n"
	s += "\t\tvec3 dmg_metal = vec3(0.62, 0.62, 0.64);\n"
	s += "\t\tALBEDO = mix(ALBEDO, ALBEDO * 0.78 + 0.06, dmg_haze);\n"
	s += "\t\tALBEDO = mix(ALBEDO, dmg_primer, clamp(dmg_s * 1.4, 0.0, 1.0) * 0.85);\n"
	s += "\t\tALBEDO = mix(ALBEDO, dmg_metal, dmg_deep);\n"
	# paint transfer: the other car's colour (or the wall's) smeared along the broad band
	s += "\t\tfloat dmg_tr = dmg_transfer.a * dmg_b * (1.0 - dmg_deep) * smoothstep(0.3, 0.6, dmg_noise(dmg_world * 23.0));\n"
	s += "\t\tALBEDO = mix(ALBEDO, dmg_transfer.rgb, clamp(dmg_tr * 1.3, 0.0, 0.9));\n"
	if code.find("METALLIC") >= 0:
		s += "\t\tMETALLIC = mix(METALLIC, 0.9, dmg_deep);\n"
	if code.find("ROUGHNESS") >= 0:
		s += "\t\tROUGHNESS = clamp(mix(ROUGHNESS, 0.62, max(dmg_haze, clamp(dmg_s * 1.5, 0.0, 1.0))), 0.0, 1.0);\n"
	if code.find("CLEARCOAT =") >= 0:
		s += "\t\tCLEARCOAT *= 1.0 - clamp(dmg_s * 1.5 + dmg_haze, 0.0, 1.0);\n"
	if code.find("EMISSION") >= 0:
		s += "\t\tEMISSION *= 1.0 - clamp(dmg_s * 1.5 + dmg_haze * 0.8, 0.0, 0.95);\n"
	s += "\t}\n"
	return s


## Lamps and their lenses: they go dark where the panel is crushed in.
static func _lamp_fragment(code: String) -> String:
	var s := "\n\t" + MARK + "\n\tif (dmg_crush > 0.001) {\n"
	if code.find("EMISSION") >= 0:
		s += "\t\tEMISSION *= 1.0 - dmg_crush;\n"
	s += "\t\tALBEDO *= 1.0 - dmg_crush * 0.5;\n"
	s += "\t}\n"
	return s


static func _glass_fragment(code: String) -> String:
	var s := "\n\t" + MARK + "\n\tif (dmg_crack_amount > 0.001) {\n"
	s += "\t\tvec3 dmg_d = dmg_world - dmg_crack.xyz;\n"
	s += "\t\tfloat dmg_r = length(dmg_d);\n"
	s += "\t\tif (dmg_r < dmg_crack.w) {\n"
	s += "\t\t\tfloat dmg_ang = atan(dmg_d.z + dmg_d.y * 0.7, dmg_d.x + 0.0001);\n"
	s += "\t\t\tfloat dmg_spokes = smoothstep(0.93, 0.995, dmg_noise(vec3(dmg_ang * 7.0, dmg_r * 1.6, 3.1)));\n"
	s += "\t\t\tfloat dmg_rings = smoothstep(0.88, 0.97, dmg_noise(vec3(dmg_ang * 2.2, dmg_r * 14.0, 7.7)));\n"
	s += "\t\t\tfloat dmg_core = 1.0 - smoothstep(0.0, 0.09, dmg_r);\n"
	s += "\t\t\tfloat dmg_fade = 1.0 - smoothstep(dmg_crack.w * 0.55, dmg_crack.w, dmg_r);\n"
	s += "\t\t\tfloat dmg_c = clamp(max(max(dmg_spokes, dmg_rings * 0.8), dmg_core) * dmg_fade * dmg_crack_amount, 0.0, 1.0);\n"
	s += "\t\t\tALBEDO = mix(ALBEDO, vec3(0.86, 0.88, 0.9), dmg_c);\n"
	if code.find("ALPHA") >= 0:
		s += "\t\t\tALPHA = max(ALPHA, dmg_c * 0.85);\n"
	if code.find("ROUGHNESS") >= 0:
		s += "\t\t\tROUGHNESS = mix(ROUGHNESS, 0.5, dmg_c);\n"
	s += "\t\t}\n\t}\n"
	return s


static func _line_end_after(code: String, word: String) -> int:
	var i := code.find(word)
	if i < 0:
		return -1
	var e := code.find("\n", i)
	return code.length() if e < 0 else e + 1


## Index just after the opening brace of `void <fn>(` (or -1).
static func _body_start(code: String, fn: String) -> int:
	var rx := RegEx.create_from_string("void\\s+" + fn + "\\s*\\(\\s*\\)\\s*\\{")
	var m := rx.search(code)
	if m == null:
		return -1
	return m.get_end()


## Index of the closing brace of `void <fn>()` (or -1).
static func _body_end(code: String, fn: String) -> int:
	var start := _body_start(code, fn)
	if start < 0:
		return -1
	var depth := 1
	var i := start
	while i < code.length():
		var c := code[i]
		if c == "/" and i + 1 < code.length() and code[i + 1] == "/":
			var nl := code.find("\n", i)
			i = code.length() if nl < 0 else nl
			continue
		if c == "/" and i + 1 < code.length() and code[i + 1] == "*":
			var cl := code.find("*/", i + 2)
			i = code.length() if cl < 0 else cl + 2
			continue
		if c == "{":
			depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0:
				return i
		i += 1
	return -1
