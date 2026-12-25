// A glowing effect surface (shader vfx_actor_blend_uber_unlit, read by igc_materials.gd
// blend_unlit_material): the flame planes by the warlock's sword in the character select.
// The textures, their scroll and the values are the material's; how they combine is ours (the
// game's shader is not read): the UVs are pushed by the distortion texture, alpha = mask * noise 1
// * noise 2 (each lerped to white by its value) * Alpha Brightness Global * the rule's gain, colour =
// the colour texture at the surface's own UVs (war_base_ColorGradient is a picture, not a lookup
// strip) times Color Intensity. Not lit by the scene.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D gradient : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise1 : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise2 : filter_linear_mipmap, repeat_enable;
uniform sampler2D distort : filter_linear_mipmap, repeat_enable;
uniform vec4 noise1_xf = vec4(1.0, 1.0, 0.0, 0.0);   // u scale, v scale, u speed, v speed
uniform vec4 noise2_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 distort_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform bool has_distort = false;
uniform bool has_noise2 = false;
uniform vec2 distort_uv = vec2(0.0);      // UV Distortion 1 U/V Strength
uniform float distort_shape = 0.0;        // UV Distortion Shape Strength (the mask)
uniform float distort_noise1 = 0.0;       // UV Distortion Noise1 Strength
uniform float white1 = 0.0;               // Noise 1 - Alpha lerp to white
uniform float white2 = 0.0;               // Noise 2 - Alpha lerp to white
uniform float alpha_brightness = 1.0;
uniform float color_intensity = 1.0;
uniform float alpha_gain = 1.0;           // ours (rule effects.blend_unlit_alpha)
uniform float colour_gain = 1.0;          // ours (rule effects.blend_unlit_colour)

void fragment() {
	vec2 d = vec2(0.0);
	if (has_distort) {
		d = (texture(distort, UV * distort_xf.xy + distort_xf.zw * TIME).rg - 0.5) * 2.0 * distort_uv;
	}
	float n1 = texture(noise1, UV * noise1_xf.xy + noise1_xf.zw * TIME + d * distort_noise1).r;
	n1 = mix(n1, 1.0, clamp(white1, 0.0, 1.0));
	float n2 = 1.0;
	if (has_noise2) {
		n2 = mix(texture(noise2, UV * noise2_xf.xy + noise2_xf.zw * TIME + d).r, 1.0, clamp(white2, 0.0, 1.0));
	}
	float m = texture(mask, UV + d * distort_shape).r;
	float a = m * n1 * n2 * alpha_brightness;
	vec3 c = texture(gradient, UV + d * distort_shape).rgb;
	ALBEDO = c * color_intensity * colour_gain;
	ALPHA = clamp(a * alpha_gain * COLOR.a, 0.0, 1.0);
}
