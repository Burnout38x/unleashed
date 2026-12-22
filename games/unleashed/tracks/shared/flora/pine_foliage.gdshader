// One material for every pine level (near, mid, far impostor, phone) and both renderers.
// Atlas: albedo (sRGB rgb + coverage) and nrt (normal x, y | roughness | translucency), made by
// art_src/props/pines/build_pines.py. Mesh vertex colour: r = how far out in the crown (darker inside),
// g = wind weight (branch tips), b = 1 on the bark (UV2 tiles the bark square of the atlas).
// Per instance: a tint and a small size change from a hash of the instance position, so a MultiMesh
// needs no custom data; set use_instance_custom to multiply by INSTANCE_CUSTOM.rgb as well.
// Impostor cards (vertex alpha 0, UV2.y = card half width) get a normal built toward the camera,
// round across the card, so a crown lit from behind is dark on the side the camera sees.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert_wrap, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D nrt_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 bark_rect = vec4(0.0, 0.75, 0.25, 0.25);
uniform float alpha_cut : hint_range(0.05, 0.95) = 0.5;
// raises coverage with the mip level so the crown stays solid at distance
uniform float alpha_mip_scale : hint_range(0.0, 1.0) = 0.35;
// cards seen edge on thin out (no streaks of stretched texels): coverage fades between these
// values of |cos| between the view and the card
uniform vec2 edge_fade = vec2(0.06, 0.3);
uniform float normal_strength : hint_range(0.0, 2.0) = 0.6;
uniform float translucency : hint_range(0.0, 2.0) = 0.45;
uniform vec3 translucency_tint : source_color = vec3(0.85, 0.95, 0.55);
uniform float inner_dark : hint_range(0.0, 1.0) = 0.55;
uniform vec3 tint_cool : source_color = vec3(0.88, 0.96, 1.0);
uniform vec3 tint_warm : source_color = vec3(1.07, 1.03, 0.86);
uniform float tint_amount : hint_range(0.0, 1.0) = 1.0;
uniform float size_variation : hint_range(0.0, 0.4) = 0.12;
uniform bool use_instance_custom = false;
uniform bool wind_enabled = true;
uniform float wind_strength : hint_range(0.0, 3.0) = 1.0;
uniform vec2 wind_direction = vec2(1.0, 0.35);
uniform float wind_speed = 1.0;
// impostor normal: how much it faces the camera and how much it tips up
uniform float impostor_face : hint_range(0.0, 2.0) = 0.65;
uniform float impostor_up : hint_range(0.0, 2.0) = 0.3;

varying float v_ao;
varying float v_bark;
varying vec3 v_tint;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec3 org = MODEL_MATRIX[3].xyz;
	float h = hash12(floor(org.xz * 4.0) + 0.5);
	float h2 = hash12(floor(org.zx * 4.0) + 17.5);
	if (COLOR.a < 0.5 && UV2.y > 0.0) {
		vec3 cam = transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - org);
		vec2 toc = normalize(cam.xz + vec2(1e-4));
		vec2 off = VERTEX.xz / UV2.y;
		NORMAL = normalize(vec3(off.x * 0.8 + toc.x * impostor_face, impostor_up, off.y * 0.8 + toc.y * impostor_face));
	}
	VERTEX *= 1.0 + (h - 0.5) * 2.0 * size_variation;
	v_tint = mix(vec3(1.0), mix(tint_cool, tint_warm, h2), tint_amount);
	if (use_instance_custom) {
		v_tint *= INSTANCE_CUSTOM.rgb;
	}
	v_ao = COLOR.r;
	v_bark = COLOR.b;
	if (wind_enabled && wind_strength > 0.0) {
		vec3 wd = normalize(vec3(wind_direction.x, 0.0, wind_direction.y));
		wd = normalize(transpose(mat3(MODEL_MATRIX)) * wd);
		float t = TIME * wind_speed + h * 6.2831;
		float hy = max(VERTEX.y, 0.0);
		float bend = (sin(t * 0.8) * 0.55 + sin(t * 1.9 + 1.3) * 0.2 + 0.4) * 0.0007 * hy * hy * wind_strength;
		float flutter = sin(t * 3.3 + dot(VERTEX, vec3(0.7, 0.3, 0.6)) * 1.9) * 0.05 * COLOR.g * wind_strength;
		VERTEX += wd * (bend + flutter * 0.6);
		VERTEX.y += flutter;
	}
}

void fragment() {
	vec2 uv = UV;
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	if (v_bark > 0.5) {
		uv = bark_rect.xy + (0.004 + fract(UV2) * 0.992) * bark_rect.zw;
		dx = dFdx(UV2) * bark_rect.zw;
		dy = dFdy(UV2) * bark_rect.zw;
	}
	vec4 a = textureGrad(albedo_tex, uv, dx, dy);
	vec4 n = textureGrad(nrt_tex, uv, dx, dy);
	vec2 ts = vec2(textureSize(albedo_tex, 0));
	float lod = 0.5 * log2(max(max(dot(dx * ts, dx * ts), dot(dy * ts, dy * ts)), 1e-8));
	float cover = a.a * (1.0 + max(lod, 0.0) * alpha_mip_scale);
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	cover *= smoothstep(edge_fade.x, edge_fade.y, abs(dot(face, VIEW)));
	ALBEDO = a.rgb * v_tint * mix(1.0 - inner_dark, 1.0, v_ao);
	ALPHA = v_bark > 0.5 ? 1.0 : cover;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	// the vertex normals are bent out of the crown: keep them on both faces
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	NORMAL_MAP = vec3(n.rg, 1.0);
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = max(n.b, 0.78);
	SPECULAR = 0.12;
	AO = mix(0.4, 1.0, v_ao);
	AO_LIGHT_AFFECT = 0.0;
	BACKLIGHT = translucency_tint * a.rgb * (translucency * n.a);
}
