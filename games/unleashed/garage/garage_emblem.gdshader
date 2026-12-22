shader_type canvas_item;
// A maker's emblem from the badge atlas (cars/badges.json): the red channel is a
// distance field with the edge at 0.5. Drawn white, sharp at any size.
uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform vec4 uv_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
void fragment() {
	vec2 uv = mix(uv_rect.xy, uv_rect.zw, UV);
	float d = textureLod(atlas, uv, 0.0).r;
	float w = max(fwidth(d), 0.02);
	COLOR = vec4(tint.rgb, smoothstep(0.5 - w, 0.5 + w, d) * tint.a);
}
