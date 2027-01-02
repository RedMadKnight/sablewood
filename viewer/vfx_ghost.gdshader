// A ghost's body (shaders monster_ghost2, mount_ghost, resurrect_ghost, actor_transparent_ghost; read by igc_materials.gd
// ghost_material). Textures and values are the material's; how they combine is a HYPOTHESIS by the values' names:
// the body's own picture only gives the brightness, which runs from ramp_color_low over the middle at ramp_color_mid_pos to
// ramp_color_hi; the rim (Ghost Emissive Fresnel Power) shines in Ghost_Color * Ghost Emissive Intensity * emissive
// multiplier; the alpha is the rim's (Ghost Alpha Fresnel Power) times Ghost Alpha Scalar, thinned by the moving noise.
// The depth goes first, so that a ghost's far side does not show through its near one.
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back, unshaded, shadows_disabled;

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform bool has_picture = true;                    // without one (the Vengeful Ghosts) the middle of the ramp all over
uniform sampler2D bumps : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_bumps = false;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 noise_xf = vec4(1.0, 1.0, 0.0, 0.0);   // u scale, v scale, u speed, v speed
uniform vec4 noise_from = vec4(0.0);
uniform vec4 ghost_color = vec4(0.6, 0.8, 0.9, 1.0);
uniform vec4 low = vec4(0.4, 0.6, 0.7, 1.0);
uniform vec4 high = vec4(0.2, 0.3, 0.4, 1.0);
uniform float middle = 0.5;
uniform float alpha_power = 0.25;
uniform float alpha_scalar = 1.0;
uniform float glow_power = 4.0;
uniform float glow = 1.0;
uniform float light_gain = 1.0;                     // ours (rule effects.ghost_light)
uniform float most = 0.6;                            // ours (rule effects.ghost_alpha)

// A9y: a picture's place: turned about its middle by from.z (radians) and from.w more each second (aRotationInitial, unk_e5b0c7f),
// then its scale, where it begins (flUTransInitial, flVTransInitial) and its run.
vec2 put(vec2 uv, vec4 xf, vec4 from, float t) {
	if (from.z != 0.0 || from.w != 0.0) {
		float a = from.z + from.w * t;
		uv = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (uv - 0.5) + 0.5;
	}
	return uv * xf.xy + from.xy + xf.zw * t;
}

void fragment() {
	if (has_bumps) {
		NORMAL_MAP = texture(bumps, UV).rgb;
	}
	float rim = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float light = has_picture ? dot(texture(picture, UV).rgb, vec3(0.2126, 0.7152, 0.0722)) : middle;
	float t = clamp(light / max(2.0 * middle, 0.01), 0.0, 1.0);
	float n = texture(noise, put(UV, noise_xf, noise_from, TIME)).r;
	ALBEDO = mix(high.rgb, low.rgb, t) * light * light_gain + ghost_color.rgb * pow(rim, glow_power) * glow;
	ALPHA = clamp(pow(rim, alpha_power) * alpha_scalar * mix(0.5, 1.0, n), 0.0, 1.0) * most;
}
