// Printed and moulded marks of the roster cars (Blade's third detail pass):
// emblem prints, the caliper mark, the licence plate, floor mat lettering and
// the race trim, all read from the one distance field atlas badges.png
// (R the mark, G its backing panel; 0.5 on the edge), so they stay sharp from
// 20 px to full screen. Vertex colour RGB is the ink colour, vertex alpha says
// whether the backing panel is drawn (1) or not (0). Alpha scissor: drawn
// with the opaque parts. Works on Forward+ and gl_compatibility.
// Badge spots of the cars built on carkit (UV 0..1 over a blank spot): the
// cell materials in badge_cells/ set cell_rect to their atlas cell, take the
// ink from ink_colour instead of the vertex colour and fill the rest of the
// spot with a gloss black base (fill_background), so a spot is never a hole.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 panel_colour : source_color = vec4(0.957, 0.949, 0.929, 1.0);
uniform float ink_roughness : hint_range(0.0, 1.0) = 0.35;
uniform float panel_roughness : hint_range(0.0, 1.0) = 0.25;
uniform float ink_metallic : hint_range(0.0, 1.0) = 0.0;
// edge softness in distance field units per screen pixel
uniform float edge = 0.7;
// The atlas cell the mesh's UV 0..1 covers (u0, v0, u1, v1; Godot UV, top left origin).
// The default (0, 0, 1, 1) leaves UVs as they are (Blade's marks carry atlas UVs).
uniform vec4 cell_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool use_vertex_ink = true;
// A spot's width over its height (0: the spot has the cell's own shape): the cell
// is fitted inside it, centred, the rest is the background. flip_u mirrors a spot
// whose U runs to the viewer's left (the tail spots of the carkit cars).
uniform float spot_aspect = 0.0;
uniform bool flip_u = false;
uniform vec4 ink_colour : source_color = vec4(0.86, 0.86, 0.87, 1.0);
// -1 follows vertex alpha; 0 or 1 forces the backing panel off or on.
uniform float panel_on = -1.0;
uniform bool fill_background = false;
uniform vec4 background : source_color = vec4(0.008, 0.008, 0.009, 1.0);
uniform float background_roughness : hint_range(0.0, 1.0) = 0.08;

#include "res://games/unleashed/materials/car/car_env.gdshaderinc"

void fragment() {
	vec2 suv = UV;
	if (flip_u) {
		suv.x = 1.0 - suv.x;
	}
	float inside = 1.0;
	if (spot_aspect > 0.0) {
		float cell_aspect = (cell_rect.z - cell_rect.x) * 2048.0 / max((cell_rect.w - cell_rect.y) * 2304.0, 1.0);
		float k = spot_aspect / cell_aspect;
		if (k > 1.0) {
			suv.x = 0.5 + (suv.x - 0.5) * k;
		} else {
			suv.y = 0.5 + (suv.y - 0.5) / k;
		}
		inside = step(0.0, suv.x) * step(suv.x, 1.0) * step(0.0, suv.y) * step(suv.y, 1.0);
	}
	vec2 uv = mix(cell_rect.xy, cell_rect.zw, clamp(suv, 0.0, 1.0));
	vec2 d = texture(atlas, uv).rg;
	vec2 w = max(fwidth(d) * edge, vec2(0.004));
	float ink = smoothstep(0.5 - w.x, 0.5 + w.x, d.x) * inside;
	float pon = panel_on < 0.0 ? step(0.5, COLOR.a) : panel_on;
	float panel = smoothstep(0.5 - w.y, 0.5 + w.y, d.y) * pon * inside;
	vec3 inkc = use_vertex_ink ? COLOR.rgb : ink_colour.rgb;
	vec3 pc = panel_colour.rgb;
	if (car_is_phone()) {
		inkc = max(inkc, pow(max(inkc, vec3(0.0)), vec3(0.4545)) * 0.45);
	}
	vec3 under = fill_background ? background.rgb : pc;
	float under_r = fill_background ? background_roughness : panel_roughness;
	float cover = fill_background ? 1.0 : panel;
	ALBEDO = mix(mix(under, pc, panel), inkc, ink);
	ROUGHNESS = mix(mix(under_r, panel_roughness, panel), ink_roughness, ink);
	METALLIC = ink_metallic * ink;
	SPECULAR = 0.5;
	ALPHA = max(ink, max(panel, fill_background ? 1.0 : 0.0));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	float envw = car_env_weight();
	if (envw > 0.0) {
		float fr = car_fresnel(dot(NORMAL, VIEW), mix(0.04, 0.9, METALLIC));
		EMISSION = phone_out(car_env(car_env_dir(NORMAL, VIEW, INV_VIEW_MATRIX), ROUGHNESS) * fr * (1.0 - ROUGHNESS) * envw * mix(1.0, inkc.g, METALLIC));
	}
}
