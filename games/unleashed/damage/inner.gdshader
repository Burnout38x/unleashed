shader_type spatial;
// The inside of a car panel (S7): drawn over the back faces only, so a lost
// panel and the hole it leaves show a duller coat of the car's own paint (set
// per car by damage/car_damage.gd), never a see-through shell.
render_mode blend_mix, depth_draw_opaque, cull_front, diffuse_burley, specular_schlick_ggx;

uniform vec4 primer : source_color = vec4(0.09, 0.09, 0.095, 1.0);

void fragment() {
	ALBEDO = primer.rgb;
	ROUGHNESS = 0.6;
	METALLIC = 0.1;
}
