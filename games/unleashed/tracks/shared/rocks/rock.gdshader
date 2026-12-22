// One shader for the rock kit (walls, ceiling, boulders, outcrops) and the mine mouth (stone and timber),
// in both renderers. Textures: albedo (sRGB), normal (OpenGL, Y up), orm (R occlusion, G roughness,
// B height). Vertex colour: r = baked occlusion, g = wetness, b = texture mode:
//   0   = the atlas by UV
//   0.5 = tiles inside tile_rect by UV2 (wall and ceiling panels: UV2 = metres / 3; timber)
//   1   = triplanar in object space inside tri_rect (boulders, outcrops, the mouth's stones)
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tile_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 tri_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float tri_scale = 0.3333;          // texture repeats per metre in the triplanar mode
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 1.0;
uniform float wet_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec3 tint : source_color = vec3(1.0);
// the triplanar pieces (boulders, outcrops, dressed stones) are weathered lighter than the walls
uniform vec3 tri_tint = vec3(1.45, 1.42, 1.38);
// the triplanar beds are tipped by this angle (radians, about x then z) so loose rocks don't read as stacked plates
uniform float tri_tilt = 0.55;

varying vec3 v_pos;
varying vec3 v_nrm;

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
}

vec2 in_rect(vec4 r, vec2 uv) {
	return r.xy + (0.002 + fract(uv) * 0.996) * r.zw;
}

void fragment() {
	float mode = COLOR.b;
	vec3 alb;
	vec3 orm;
	if (mode > 0.75) {
		float c1 = cos(tri_tilt), s1 = sin(tri_tilt), c2 = cos(tri_tilt * 0.6), s2 = sin(tri_tilt * 0.6);
		mat3 tilt = mat3(vec3(c2, s2, 0.0), vec3(-s2, c2, 0.0), vec3(0.0, 0.0, 1.0)) * mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c1, s1), vec3(0.0, -s1, c1));
		vec3 n = normalize(tilt * v_nrm);
		vec3 w = pow(abs(n), vec3(4.0));
		w /= (w.x + w.y + w.z);
		vec3 p = tilt * v_pos * tri_scale;
		vec2 ux = p.zy, uy = p.xz, uz = p.xy;
		vec2 sx = tri_rect.zw;
		vec4 ax = textureGrad(albedo_tex, in_rect(tri_rect, ux), dFdx(ux) * sx, dFdy(ux) * sx);
		vec4 ay = textureGrad(albedo_tex, in_rect(tri_rect, uy), dFdx(uy) * sx, dFdy(uy) * sx);
		vec4 az = textureGrad(albedo_tex, in_rect(tri_rect, uz), dFdx(uz) * sx, dFdy(uz) * sx);
		alb = (ax.rgb * w.x + ay.rgb * w.y + az.rgb * w.z) * tri_tint;
		orm = textureGrad(orm_tex, in_rect(tri_rect, ux), dFdx(ux) * sx, dFdy(ux) * sx).rgb * w.x
			+ textureGrad(orm_tex, in_rect(tri_rect, uy), dFdx(uy) * sx, dFdy(uy) * sx).rgb * w.y
			+ textureGrad(orm_tex, in_rect(tri_rect, uz), dFdx(uz) * sx, dFdy(uz) * sx).rgb * w.z;
		vec3 tx = textureGrad(normal_tex, in_rect(tri_rect, ux), dFdx(ux) * sx, dFdy(ux) * sx).rgb * 2.0 - 1.0;
		vec3 ty = textureGrad(normal_tex, in_rect(tri_rect, uy), dFdx(uy) * sx, dFdy(uy) * sx).rgb * 2.0 - 1.0;
		vec3 tz = textureGrad(normal_tex, in_rect(tri_rect, uz), dFdx(uz) * sx, dFdy(uz) * sx).rgb * 2.0 - 1.0;
		tx.xy *= normal_strength; ty.xy *= normal_strength; tz.xy *= normal_strength;
		// whiteout blend
		tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
		ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
		tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
		vec3 nb = transpose(tilt) * normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
		NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nb, 0.0))).xyz);
	} else {
		vec2 uv = mode > 0.25 ? UV2 : UV;
		vec4 r = mode > 0.25 ? tile_rect : vec4(0.0, 0.0, 1.0, 1.0);
		vec2 dx = dFdx(uv) * r.zw, dy = dFdy(uv) * r.zw;
		vec2 tuv = mode > 0.25 ? in_rect(r, uv) : uv;
		alb = textureGrad(albedo_tex, tuv, dx, dy).rgb;
		orm = textureGrad(orm_tex, tuv, dx, dy).rgb;
		NORMAL_MAP = textureGrad(normal_tex, tuv, dx, dy).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	float wet = clamp(COLOR.g * wet_strength, 0.0, 1.0);
	ALBEDO = alb * tint * mix(1.0, COLOR.r, ao_strength) * (1.0 - 0.3 * wet);
	ROUGHNESS = mix(orm.g, orm.g * 0.45, wet);
	SPECULAR = 0.4;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.25;
}
