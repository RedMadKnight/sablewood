// A shot's fog (WeatherDefinition, group 47; fields as in IGC_POP_Weather_1010, 1197720) drawn
// over the whole frame from the depth buffer:
// exponential with distance (pathFogExponent per m) from pathFogStart, up to pathFogMaxOpacity,
// and thinning with height above pathHeightFogStart as exp(-h / falloff). HYPOTHESIS: that the
// game's fog thins with height at all. The falloff is ours: the weather gives only where height
// fog starts.
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 fog_color : source_color = vec3(0.6, 0.7, 0.8);
uniform float density = 0.004;
uniform float start = 0.0;
uniform float start_by = 1.0;             // the observer's flFogStartScalar and flFogExponentScalar (weather.gd fog_seen)
uniform float density_by = 1.0;
uniform float max_opacity = 1.0;
uniform vec3 up = vec3(0.0, 1.0, 0.0);   // the game's up (its Z) in Godot space
uniform float base_h = 0.0;               // height fog start, along `up` from Godot's origin
uniform float falloff = 100.0;
uniform float empty_share = 1.0;          // ours (rule weather.underground_empty): how much of its fog an empty place gets
uniform float sky_distance = 5000.0;      // ours: how far the empty sky counts as

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view_pos = v.xyz / v.w;
	float d = length(view_pos);
	vec3 dir = view_pos / max(d, 1e-4);
	float share = 1.0;
	if (depth <= 0.0 || d > sky_distance) {
		d = sky_distance;
		share = empty_share;
	}
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 wdir = (INV_VIEW_MATRIX * vec4(dir, 0.0)).xyz;
	float hc = dot(cam, up) - base_h;
	float hp = hc + dot(wdir, up) * d;
	// mean of exp(-h / falloff) along the ray, h below the start counted as at the start
	float ec = exp(-max(hc, 0.0) / falloff), ep = exp(-max(hp, 0.0) / falloff);
	float dh = hp - hc;
	float mean_k = abs(dh) > 0.01 ? clamp(falloff * (ec - ep) / dh, min(ec, ep), max(ec, ep)) : ec;
	float travel = max(d - start * start_by, 0.0);
	ALBEDO = fog_color;
	ALPHA = share * max_opacity * (1.0 - exp(-travel * density * density_by * mean_k));
}
