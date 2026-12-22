// Street furniture (props): every flat painted surface is one swatch of the
// palette atlas (props_albedo / props_orm / props_emit, 16 x 16 cells of
// 16 px, see art_src/tracks/lowtide/palette.py). Faces point their UVs at
// the centre of a swatch, so the whole prop set is one material. Sampled at
// the cell centre with a clamped mip so swatches never bleed into each other.
// Emissive swatches (lamp heads, signals, lit panels) glow by emission_energy.
// COLOR.a = street light weight.
shader_type spatial;
render_mode cull_back;
#include "res://games/unleashed/tracks/lowtide/shaders/common.gdshaderinc"

uniform sampler2D props_albedo : source_color, filter_nearest, repeat_disable;
uniform sampler2D props_orm : hint_default_white, filter_nearest, repeat_disable;
uniform sampler2D props_emit : source_color, filter_nearest, repeat_disable;
uniform sampler2D macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float emission_energy = 3.5;

void vertex() {
	COMMON_VERTEX
}

void fragment() {
	vec2 cell = (floor(UV * 16.0) + 0.5) / 16.0;
	vec3 alb = textureLod(props_albedo, cell, 0.0).rgb;
	vec3 orm = textureLod(props_orm, cell, 0.0).rgb;
	vec4 em = textureLod(props_emit, cell, 0.0);
	float m = texture(macro, v_world.xz / 13.0 + v_world.yy / 7.0).r;
	ALBEDO = alb * mix(0.85, 1.05, m) * mix(1.0, COLOR.g, 0.6);
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	EMISSION = em.rgb * em.a * emission_energy + ALBEDO * night_light(v_world, 0.0, COLOR.a, 0.0);
}
