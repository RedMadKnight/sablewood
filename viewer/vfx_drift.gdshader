// A drifting snow card (shader vfx_actor_blend_uber_lit_pbr_vertexAnim, read by igc_materials.gd).
// The values and the noise texture with its scroll are the material's; how they combine is ours
// (the game's shader is not read): alpha = (noise ^ contrast) * brightness * noise multiplier
// - dissolve, faded where the card meets the ground (soft distance, metres) and where it is seen
// edge-on (Fresnel Inverse); colour = tint * intensity, lit by the scene, with the emissive part.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 noise_xf = vec4(1.0, 1.0, 0.0, 0.0);   // u scale, v scale, u speed, v speed
uniform vec4 noise_from = vec4(0.0);
uniform vec3 tint = vec3(1.0);   // linear, as the material stores it (set as a Vector3: a Color would be made linear again)
uniform float color_intensity = 1.0;
uniform float emissive = 1.0;
uniform float alpha_brightness = 1.0;
uniform float alpha_noise = 1.0;
uniform float alpha_dissolve = 0.0;
uniform float soft_distance = 0.0;
uniform float noise_contrast = 1.0;
uniform float fresnel_inverse = 0.0;
uniform float emissive_share = 0.1;   // ours: how much of the colour glows without light
uniform float edge_fade = 0.25;       // ours: the card's alpha fades over this share of its UV square at each edge (without it the cards ended in sharp white slashes; picked on the opening's first shot)
uniform float noise_soft = 1.0;       // ours: noise contrast is applied as pow(n, contrast * soft)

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
	vec2 uv = put(UV, noise_xf, noise_from, TIME);
	float n = pow(texture(noise, uv).r, noise_contrast * noise_soft);
	float a = clamp(n * alpha_brightness * alpha_noise - alpha_dissolve, 0.0, 1.0);
	if (soft_distance > 0.0) {
		float d = texture(depth_tex, SCREEN_UV).r;
		vec4 p = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
		float scene_z = -p.z / p.w;
		a *= clamp((scene_z + VERTEX.z) / soft_distance, 0.0, 1.0);
	}
	if (fresnel_inverse > 0.0) {
		a *= mix(1.0, abs(dot(normalize(NORMAL), normalize(VIEW))), clamp(fresnel_inverse, 0.0, 1.0));
	}
	a *= COLOR.a;   // the card's own vertex alpha (1 where the mesh has none)
	if (edge_fade > 0.0) {
		vec2 e = min(UV, 1.0 - UV);
		a *= smoothstep(0.0, edge_fade, e.x) * smoothstep(0.0, edge_fade, e.y);
	}
	vec3 c = clamp(tint * color_intensity, 0.0, 1.0);   // HDR above 1 shows as white, not bluer
	ALBEDO = c;
	EMISSION = c * emissive * emissive_share;
	ROUGHNESS = 1.0;
	ALPHA = a;
}
