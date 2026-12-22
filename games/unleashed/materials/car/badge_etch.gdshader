// Marks etched or printed small in glass: the maker's mark in a corner of the
// canopy and on the lamp lenses (Blade's third detail pass). A frosted, faintly
// white print read from the badge atlas (badges.png, R channel), translucent,
// drawn after the glass (render priority) so it is never hidden by it.
// Works on Forward+ and gl_compatibility.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 frost : source_color = vec4(0.82, 0.83, 0.82, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.42;

void fragment() {
	float v = texture(atlas, UV).r;
	float w = max(fwidth(v) * 0.7, 0.004);
	float ink = smoothstep(0.5 - w, 0.5 + w, v);
	ALBEDO = frost.rgb;
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
	ALPHA = ink * opacity;
}
