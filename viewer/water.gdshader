// The surface of a liquid (a marker's height field of type 9; shaders height_field_water_pbr*; read by igc_materials.gd
// water_material). Values and pictures are the material's; how they combine is a HYPOTHESIS by the values' names:
// what lies under the surface is seen times "translucency" to the power of the metres of liquid before it; over it comes
// the "Color Override" by "Blend"; both run from Shallow to Deep between the two "Depth"s; the edge at the bank fades by
// "Env Soft Alpha Distance" and "Power". Two bump maps move past each other for the waves.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D bumps_a : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bumps_b : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 shallow_through = vec3(0.6);
uniform vec3 deep_through = vec3(0.6);
uniform vec3 shallow_color = vec3(0.0);
uniform vec3 deep_color = vec3(0.0);
uniform float shallow_blend = 0.0;
uniform float deep_blend = 0.0;
uniform float shallow_depth = 0.0;
uniform float deep_depth = 1.0;
uniform float color_gain = 0.45;       // ours (rule water.color)
uniform float edge = 0.33;             // metres
uniform float edge_power = 1.0;
uniform float speed_a = 0.05;
uniform float speed_b = 0.05;
uniform float repeat_m = 4.0;          // ours (rule water.repeat): metres to one picture, as the ground's
uniform float bump = 0.35;             // ours (rule water.bump)
uniform float rough = 0.12;            // ours (rule water.roughness), where the material has no picture of it
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool rough_by_tex = false;     // slot 115, "Env Static Use Roughness Texture"

varying vec2 place;

void vertex() {
	place = VERTEX.xy / repeat_m;
}

// The metres of liquid straight down to what is seen at `uv`, whose depth is `raw`.
float below(float raw, mat4 back, vec2 uv, vec3 at, vec3 up) {
	if (raw <= 0.0) {
		return 20.0;
	}
	vec4 v = back * vec4(uv * 2.0 - 1.0, raw, 1.0);
	return clamp(dot(at - v.xyz / v.w, up), 0.0, 20.0);
}

void fragment() {
	// the metres of liquid straight down: how far what is seen lies under the surface
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	float d = below(texture(depth_tex, SCREEN_UV).r, INV_PROJECTION_MATRIX, SCREEN_UV, VERTEX, up);
	// the colours by the depth round the place (ours), or each root on the bottom makes its own speck of shallow
	float broad = d * 2.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 2.3999632;
		vec2 off = vec2(cos(a), sin(a)) * (0.35 + 0.65 * float(i) / 7.0) * 0.45 / max(-VERTEX.z, 1.0);
		off.y *= VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
		float e = below(texture(depth_tex, SCREEN_UV + off).r, INV_PROJECTION_MATRIX, SCREEN_UV + off, VERTEX, up);
		broad += e > 0.0 ? e : d;      // (what stands over the surface says nothing)
	}
	broad *= 0.1;
	vec3 na = texture(bumps_a, place + vec2(TIME * speed_a, TIME * speed_a * 0.3)).rgb;
	vec3 nb = texture(bumps_b, place * 0.73 - vec2(TIME * speed_b * 0.4, TIME * speed_b)).rgb;
	vec2 lean = (na.xy + nb.xy - vec2(1.0)) * bump;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(lean, 1.0, 0.0)).xyz);
	float t = clamp((broad - shallow_depth) / max(deep_depth - shallow_depth, 0.01), 0.0, 1.0);
	float cover = mix(shallow_blend, deep_blend, t);
	vec2 bend = (na.xy + nb.xy - vec2(1.0)) * 0.02 * clamp(d, 0.0, 1.0);
	vec3 seen = textureLod(screen_tex, SCREEN_UV + bend, 0.0).rgb * pow(mix(shallow_through, deep_through, t), vec3(min(d, 20.0)));
	ALBEDO = mix(shallow_color, deep_color, t) * cover * color_gain;
	EMISSION = seen * (1.0 - cover);
	ROUGHNESS = rough_by_tex ? max(texture(rough_tex, place + vec2(TIME * speed_a, TIME * speed_a * 0.3)).r, 0.04) : rough;
	SPECULAR = 0.4;
	ALPHA = pow(clamp(d / max(edge, 0.01), 0.0, 1.0), edge_power);
}
