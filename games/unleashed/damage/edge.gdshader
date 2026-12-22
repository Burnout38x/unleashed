shader_type spatial;
// The torn rim of a lost panel (S7): bare steel under the paint, dark plastic
// elsewhere (vertex colour rgb, metallic in alpha), with a little grain so it
// reads as a ripped edge, not a clean cut. Both sides are drawn.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

varying vec3 edge_pos;

float edge_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	edge_pos = VERTEX;
}

void fragment() {
	float g = edge_hash(floor(edge_pos * 900.0));
	ALBEDO = COLOR.rgb * (0.85 + 0.3 * g);
	METALLIC = COLOR.a;
	ROUGHNESS = mix(0.75, 0.38, COLOR.a) + g * 0.1;
}
