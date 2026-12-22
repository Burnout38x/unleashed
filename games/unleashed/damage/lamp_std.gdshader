shader_type spatial;
// The lamp emitters of a damaged car (S7): the same look as their
// StandardMaterial3D (albedo, roughness, metallic, emission), as a shader the
// damage block can be added to, so lamps move with a dented panel and go out
// where it is crushed (damage/damage_shader.gd).
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.2;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 1.0;
uniform float alpha_on = 0.0;

void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	EMISSION = emission.rgb * emission_energy;
}
