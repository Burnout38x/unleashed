// Shared by the car shaders (Blade's third detail pass): a stand in for the
// reflections a place does not give.
// The phone renderer reflects only the sky, and a place without probes gives
// the lower half of every reflection nothing: metal and glass then render flat
// grey or black. car_env() is a view dependent sky and ground gradient with a
// sharp bright horizon line, so chrome, clear coat and glass always show a
// horizon reflection that flows along the forms. The shaders add it as
// emission, weighted by Fresnel and gloss, only where it is turned on
// (env_fallback_phone on the phone renderer, env_fallback_desktop on Forward+).
//
// Phone renderer colour (measured by the lighting pass in this engine build):
// emission written in a shader shows there as if it were already sRGB (0.2
// shows as 46 of 255, Forward+ shows 123), so phone_out() encodes it first.

uniform vec4 env_sky_top : source_color = vec4(0.36, 0.52, 0.74, 1.0);
uniform vec4 env_horizon : source_color = vec4(0.92, 0.88, 0.82, 1.0);
uniform vec4 env_ground : source_color = vec4(0.16, 0.15, 0.14, 1.0);
uniform float env_fallback_phone : hint_range(0.0, 2.0) = 1.0;
uniform float env_fallback_desktop : hint_range(0.0, 2.0) = 0.0;

// world space reflection vector
vec3 car_env_dir(vec3 n_view, vec3 v_view, mat4 inv_view) {
	return normalize((inv_view * vec4(reflect(-v_view, n_view), 0.0)).xyz);
}

// the gradient: ground below, a sharp horizon line, sky above; rough
// surfaces see a softer horizon
vec3 car_env(vec3 r, float rough) {
	float y = r.y;
	float soft = 0.015 + rough * 0.5;
	vec3 sky = mix(env_horizon.rgb * 0.85, env_sky_top.rgb, smoothstep(0.0, 0.45 + rough, y));
	vec3 ground = mix(env_ground.rgb * 1.6, env_ground.rgb, smoothstep(0.0, 0.3, -y));
	vec3 c = mix(ground, sky, smoothstep(-soft, soft, y));
	float line = exp(-abs(y - 0.01) / (0.012 + rough * 0.25));
	c += env_horizon.rgb * line * (0.9 - 0.7 * rough);
	return c;
}

float car_fresnel(float n_dot_v, float f0) {
	return f0 + (1.0 - f0) * pow(1.0 - clamp(n_dot_v, 0.0, 1.0), 5.0);
}

float car_env_weight() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return env_fallback_phone;
#else
	return env_fallback_desktop;
#endif
}

vec3 phone_out(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 x = max(c, vec3(0.0));
	return mix(x * 12.92, 1.055 * pow(x, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), x));
#else
	return c;
#endif
}

bool car_is_phone() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return true;
#else
	return false;
#endif
}
