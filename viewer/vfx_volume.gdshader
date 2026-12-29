// A block of haze (shader vfx_actor_unique_volumetric_gradient_mesh: the cubes of the mage halls), with values and no
// picture. The values are the material's; how they combine is a HYPOTHESIS by their names: the alpha is Alpha Brightness
// Global times, for each term, its value to its power, lerped to 1 by its contribution. The terms: how far what lies
// behind is (Alpha Soft Distance), how squarely the face is seen, the way through the mesh along its Y and Z, and how far
// from its two ends along X (its small power, 0.3, gives an even middle and soft ends).
// Not lit by the scene, no shadow.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 low = vec3(-1.0);              // the mesh's own box
uniform vec3 size = vec3(2.0);
uniform vec3 color = vec3(1.0);             // linear, as stored
uniform float glow = 1.0;                   // emissive multiplier
uniform float brightness = 1.0;
uniform float soft_distance = 1.0;
uniform vec2 depth_fade = vec2(0.0, 1.0);   // contribution, power
uniform vec2 fresnel = vec2(0.0, 1.0);
uniform vec2 along_x = vec2(0.0, 1.0);
uniform vec2 along_y = vec2(0.0, 1.0);
uniform vec2 along_z = vec2(0.0, 1.0);
uniform float gain = 1.0;                   // ours (rule effects.volume_alpha)

varying vec3 at;

float term(float v, vec2 how) {
	return mix(1.0, pow(clamp(v, 0.0, 1.0), max(how.y, 0.001)), clamp(how.x, 0.0, 1.0));
}

void vertex() {
	at = (VERTEX - low) / max(size, vec3(0.0001));
}

void fragment() {
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	float room = VERTEX.z - behind.z / behind.w;
	float a = brightness * gain;
	a *= term(room / max(soft_distance, 0.001), depth_fade);
	a *= term(abs(dot(normalize(NORMAL), normalize(VIEW))), fresnel);
	a *= term(1.0 - abs(2.0 * at.x - 1.0), along_x) * term(at.y, along_y) * term(at.z, along_z);
	ALBEDO = color * glow;
	ALPHA = clamp(a, 0.0, 1.0);
}
