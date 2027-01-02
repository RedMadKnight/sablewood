// The strip of a trail or a rope (strips.gd): the game's shaders vfx_ropeOrTrail_...
// From the material: the pictures and their scroll, the values of the same names. The picture's u runs across the strip, its v
// along it (CleanBeam, fxKit_damaging_..._beamGradient: bright in the middle of u, even along v; 3132 scroll along v, 750 along u).
// "Per Meter UV - ..." 1: that picture is laid by the metre along the strip; 0: once over its whole length.
// HYPOTHESIS, by the names and as in vfx_blend_unlit.gdshader: level = mask (slot 12) * noise 1 (97) * noise 2 (98), each lerped to
//   white; "Color Method" 2: the colour is slot 11's at the level, else slot 11 as a picture; "Noise Method" 2: with the second noise
//   (as many materials have it as have slot 98); "Distortion Method" 0: none;
//   the strip's second alpha dissolves it: slot 94 to the power of what it lacks of 1, times "Alpha Dissolve Power Max"; "Alpha Dissolve
//   Harshness" sharpens the edge; "Color Dissolve Influence": how far the colour follows it.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D gradient : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D gradient_edge : source_color, filter_linear_mipmap, repeat_disable, hint_default_white;
uniform sampler2D mask : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D mask_edge : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform sampler2D dissolve : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D noise1 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D noise2 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D distort : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 gradient_xf = vec4(1.0, 1.0, 0.0, 0.0);      // u scale, v scale, u speed, v speed
uniform vec4 gradient_from = vec4(0.0);
uniform vec4 mask_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 mask_from = vec4(0.0);
uniform vec4 dissolve_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 dissolve_from = vec4(0.0);
uniform vec4 noise1_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 noise1_from = vec4(0.0);
uniform vec4 noise2_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 noise2_from = vec4(0.0);
uniform vec4 distort_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 distort_from = vec4(0.0);
uniform float gradient_metre = 0.0;       // Per Meter UV - Color 1
uniform float mask_metre = 0.0;           // Per Meter UV - Alpha1
uniform float dissolve_metre = 0.0;       // Per Meter UV - Dissolve Mask
uniform float noise1_metre = 0.0;
uniform float noise2_metre = 0.0;
uniform float distort_metre = 0.0;        // Per Meter UV - UV Distortion 1
uniform bool mask_ends = true;            // it neither moves nor repeats: it ends at its edges
uniform bool along = false;               // Color Method 2
uniform bool has_distort = false;
uniform vec2 distort_uv = vec2(0.0);      // UV Distortion 1 U/V Strength
uniform float distort_colour = 0.0;
uniform float distort_shape = 0.0;
uniform float distort_dissolve = 0.0;
uniform float distort_noise1 = 0.0;
uniform float distort_noise2 = 0.0;
uniform float white1 = 0.0;               // Noise 1 - Alpha lerp to white
uniform float white2 = 0.0;
uniform float times1 = 1.0;               // Noise 1 - Alpha Multiply
uniform float times2 = 1.0;
uniform float alpha_brightness = 1.0;     // Alpha Brightness Global
uniform float alpha_noise = 1.0;          // Alpha Noise Multiplier
uniform float shape_noise = 1.0;          // Alpha Shape-Noise Multiplier
uniform float ev_alpha = 1.0;             // Low EV Alpha, High EV Alpha (rule fight.state_exposure)
uniform float color_intensity = 1.0;
uniform float saturation = 1.0;           // Color Saturation
uniform float dissolve_power = 1.0;       // Alpha Dissolve Power Max
uniform float dissolve_harsh = 1.0;       // Alpha Dissolve Harshness
uniform float dissolve_colour = 1.0;      // Color Dissolve Influence
uniform float soft = 0.0;                 // Alpha Soft Distance (m); 0: none
uniform float edge_power = 0.0;           // Fresnel Power, with "Fresnel Method" above 0
uniform float edge_slope = 1.0;
uniform bool edge_inverse = false;
uniform float roughness = 1.0;
uniform float metalness = 0.0;
uniform float cut = 0.5;                  // Alpha Test Threshold, of the solid ones (gbuffer)
varying vec4 more;                        // intensity, second alpha, metres along, the distortion's share

void vertex() {
	more = CUSTOM0;
}

// A9y: a picture's place: turned about its middle by from.z (radians) and from.w more each second (aRotationInitial, unk_e5b0c7f),
// then its scale, where it begins (flUTransInitial, flVTransInitial) and its run.
vec2 put(vec2 uv, vec4 xf, vec4 from, float t) {
	if (from.z != 0.0 || from.w != 0.0) {
		float a = from.z + from.w * t;
		uv = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (uv - 0.5) + 0.5;
	}
	return uv * xf.xy + from.xy + xf.zw * t;
}

vec2 lay(vec2 uv, vec4 xf, vec4 from, float metre) {
	return put(vec2(uv.x, mix(uv.y, more.z, metre)), xf, from, TIME);
}

void fragment() {
	vec2 d = vec2(0.0);
	if (has_distort) {
		d = (texture(distort, lay(UV, distort_xf, distort_from, distort_metre)).rg - 0.5) * 2.0 * distort_uv * more.w;
	}
	float n1 = mix(texture(noise1, lay(UV, noise1_xf, noise1_from, noise1_metre) + d * distort_noise1).r, 1.0, clamp(white1, 0.0, 1.0)) * times1;
	float n2 = mix(texture(noise2, lay(UV, noise2_xf, noise2_from, noise2_metre) + d * distort_noise2).r, 1.0, clamp(white2, 0.0, 1.0)) * times2;
	vec2 at = lay(UV, mask_xf, mask_from, mask_metre) + d * distort_shape;
	float shape = mask_ends ? texture(mask_edge, at).r : texture(mask, at).r;
	float level = shape * n1 * n2 * alpha_noise * shape_noise;
	float left = clamp(more.y, 0.0, 1.0);
	float gone = 1.0;
	if (left < 0.999) {
		float t = texture(dissolve, lay(UV, dissolve_xf, dissolve_from, dissolve_metre) + d * distort_dissolve).r;
		gone = left <= 0.001 ? 0.0 : pow(max(t, 0.0001), dissolve_power * (1.0 - left) / left);
		gone = clamp((gone - 0.5) * max(dissolve_harsh, 0.01) + 0.5, 0.0, 1.0) * smoothstep(0.0, 0.1, left);
	}
	float hue = level * mix(1.0, gone, clamp(dissolve_colour, 0.0, 1.0));
	vec3 c = along ? textureLod(gradient_edge, vec2(clamp(hue, 0.0, 1.0), 0.0), 0.0).rgb : texture(gradient, lay(UV, gradient_xf, gradient_from, gradient_metre) + d * distort_colour).rgb;
	c = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, saturation);
	c = max(c * COLOR.rgb * color_intensity * more.x, vec3(0.0));
	ALBEDO = c / max(1.0, max(c.r, max(c.g, c.b)));
	ROUGHNESS = roughness;
	METALLIC = metalness;
	float a = clamp(level * gone * alpha_brightness * ev_alpha, 0.0, 1.0) * COLOR.a;
	if (edge_power > 0.0 && dot(NORMAL, NORMAL) > 0.01) {
		float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
		a *= pow(clamp((edge_inverse ? facing : 1.0 - facing) * edge_slope, 0.0001, 1.0), edge_power);
	}
	if (soft > 0.0) {
		vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
		a *= clamp((VERTEX.z - behind.z / behind.w) / soft, 0.0, 1.0);
	}
	ALPHA = a;
	//SOLID ALPHA_SCISSOR_THRESHOLD = cut;
}
