// A glowing effect surface (shader vfx_actor_blend_uber_unlit, read by igc_materials.gd
// blend_unlit_material): the flame planes by the warlock's sword in the character select.
// The textures, their scroll and the values are the material's; how they combine is a HYPOTHESIS
// (docs/07 A9n), the same as in the models' still pictures (model_export.cpp effect_picture):
// level = mask * noise 1 * noise 2 (each noise lerped to white by its value), alpha = level *
// Alpha Brightness Global * Alpha Noise Multiplier; with "zSwitch Actor Color Method" 2 the colour
// is slot 11's at (level, Color Gradient V), else slot 11 as a picture; times Color Intensity, and
// over 1 the whole colour is brought down; then times Color Global Tint. Not lit by the scene.
// With `noise_gain` (rule effects.blend_unlit_noise_gain) the level is first times Alpha Noise
// Multiplier and Alpha Shape-Noise Multiplier, so they move the colour along the gradient too
// (HYPOTHESIS: nearer the items' own icons; with the level alone the fires stayed dark red).
// Here the noises also move, and the distortion texture pushes the UVs (rules
// effects.blend_unlit_motion and _distort; both 0: the models' still picture).
// `by_mask` false (rule effects.blend_unlit_by_mask) is the reading before it: slot 11 always a
// picture, the alpha times our gain.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D gradient : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask : filter_linear_mipmap, repeat_enable;
uniform sampler2D gradient_edge : source_color, filter_linear_mipmap, repeat_disable;   // the same two, ending at their edges
uniform sampler2D mask_edge : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise1 : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise2 : filter_linear_mipmap, repeat_enable;
uniform sampler2D distort : filter_linear_mipmap, repeat_enable;
uniform vec4 mask_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 mask_from = vec4(0.0);
uniform vec4 noise1_xf = vec4(1.0, 1.0, 0.0, 0.0);   // u scale, v scale, u speed, v speed
uniform vec4 noise1_from = vec4(0.0);
uniform vec4 noise2_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 noise2_from = vec4(0.0);
uniform vec4 distort_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 distort_from = vec4(0.0);
uniform bool has_distort = false;
uniform bool has_noise2 = false;
uniform vec2 distort_uv = vec2(0.0);      // UV Distortion 1 U/V Strength
uniform float distort_shape = 0.0;        // UV Distortion Shape Strength (the mask)
uniform float distort_noise1 = 0.0;       // UV Distortion Noise1 Strength
uniform float white1 = 0.0;               // Noise 1 - Alpha lerp to white
uniform float white2 = 0.0;               // Noise 2 - Alpha lerp to white
uniform float alpha_brightness = 1.0;
uniform float color_intensity = 1.0;
uniform float alpha_noise = 1.0;          // Alpha Noise Multiplier
uniform float shape_noise = 1.0;          // Alpha Shape-Noise Multiplier
uniform bool noise_gain = false;          // ours (rule effects.blend_unlit_noise_gain)
uniform float distort_noise2 = 1.0;       // UV Distortion Noise2 Strength
uniform vec4 tint = vec4(1.0);             // Color Global Tint, linear as stored
uniform float alpha_multiplier = 1.0;      // alpha multiplier (0.14 on the wings of Inarius' ghost)
uniform bool along = false;               // zSwitch Actor Color Method 2: slot 11 is a gradient
uniform float row = 0.0;                  // Color Gradient V
uniform bool by_mask = true;              // ours (rule effects.blend_unlit_by_mask)
uniform float motion = 1.0;               // ours (rule effects.blend_unlit_motion)
uniform float distort_gain = 1.0;         // ours (rule effects.blend_unlit_distort)
uniform float alpha_gain = 1.0;           // ours (rule effects.blend_unlit_alpha)
uniform bool vertex_fade = true;          // ours (rule effects.vertex_fade): the mesh's vertices say how much of it shows (A9q)
uniform float colour_gain = 1.0;          // ours (rule effects.blend_unlit_colour)
uniform float near_distance = 0.0;        // Player Proximity Distance (m); 0: it shows wherever the player is (docs/07 A9x)
uniform float near_power = 0.0;           // Player Proximity Alpha Power
uniform float edge_power = 0.0;            // Fresnel Power; 0: no edge ("zSwitch Actor Fresnel Alpha Method" 0) (docs/07 A9z)
uniform float edge_slope = 1.0;            // Fresnel Slope
uniform bool edge_inverse = false;         // Fresnel Inverse: soft at the edge; else it shows at the edge only
global uniform vec3 hero_at;              // the hero, in the engine's space (scenes.gd)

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
	float time = TIME * (by_mask ? motion : 1.0);
	vec2 d = vec2(0.0);
	if (has_distort) {
		d = (texture(distort, put(UV, distort_xf, distort_from, time)).rg - 0.5) * 2.0 * distort_uv * (by_mask ? distort_gain : 1.0);
	}
	float n1 = texture(noise1, put(UV, noise1_xf, noise1_from, time) + d * distort_noise1).r;
	n1 = mix(n1, 1.0, clamp(white1, 0.0, 1.0));
	float n2 = 1.0;
	if (has_noise2) {
		n2 = mix(texture(noise2, put(UV, noise2_xf, noise2_from, time) + d * distort_noise2).r, 1.0, clamp(white2, 0.0, 1.0));
	}
	vec2 at = UV + d * distort_shape;
	if (by_mask) {
		float level = texture(mask, put(at, mask_xf, mask_from, time)).r * n1 * n2 * (noise_gain ? alpha_noise * shape_noise : 1.0);
		vec3 c = along ? textureLod(gradient_edge, vec2(level, row), 0.0).rgb : texture(gradient, at).rgb;
		c *= max(color_intensity, 0.0);
		ALBEDO = c / max(1.0, max(c.r, max(c.g, c.b))) * tint.rgb * colour_gain;
		ALPHA = clamp(level * alpha_brightness * (noise_gain ? 1.0 : alpha_noise) * tint.a * (vertex_fade ? COLOR.a : 1.0), 0.0, 1.0) * clamp(alpha_multiplier, 0.0, 1.0);
	} else {
		float a = texture(mask_edge, at).r * n1 * n2 * alpha_brightness;
		ALBEDO = texture(gradient_edge, at).rgb * color_intensity * colour_gain;
		ALPHA = clamp(a * alpha_gain * (vertex_fade ? COLOR.a : 1.0), 0.0, 1.0);
	}
	if (edge_power > 0.0 && dot(NORMAL, NORMAL) > 0.01) {
		float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
		ALPHA *= pow(clamp((edge_inverse ? facing : 1.0 - facing) * edge_slope, 0.0001, 1.0), edge_power);
	}
	if (near_distance > 0.0) {
		float off = max(distance((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, hero_at), 0.01) / near_distance;
		ALPHA *= clamp(pow(off, near_power), 0.0, 1.0);
	}
}
