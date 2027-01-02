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
uniform bool sky_there = false;           // the sky is drawn with its own haze (sky_look.gd): nothing is laid over it
uniform float sky_distance = 5000.0;      // ours: how far the empty sky counts as

// the shadows of clouds and the fog's glow towards the sun (weather_sky.gd)
uniform sampler2D cloud_a : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D cloud_b : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_white;
uniform bool cloud_two = false;
uniform float cloud_share = 0.0;          // how much of the light a full cloud takes
uniform float cloud_offset = 0.0;
uniform float cloud_scale = 20.0;         // m of one picture
uniform vec4 cloud_move = vec4(0.0);      // pictures a second: the first's U and V, the second's
uniform vec2 cloud_lean = vec2(0.0);      // the way to the sun, for each metre up
uniform mat4 to_scene = mat4(1.0);        // Godot's world -> the game's, Z up
uniform float beam = 0.0;
uniform vec3 beam_color : source_color = vec3(1.0);
uniform float beam_power = 1.0;
uniform vec3 beam_to = vec3(0.0, 1.0, 0.0);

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
		share = sky_there ? 0.0 : empty_share;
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
	float fog = share * max_opacity * (1.0 - exp(-travel * density * density_by * mean_k));
	float dark = 0.0;
	if (cloud_share > 0.0 && d < sky_distance) {
		vec3 at = (to_scene * vec4(cam + wdir * d, 1.0)).xyz;
		vec2 uv = (at.xy - cloud_lean * at.z) / cloud_scale;
		float light = texture(cloud_a, uv + fract(cloud_move.xy * TIME)).r;
		if (cloud_two) {
			light *= texture(cloud_b, uv + fract(cloud_move.zw * TIME)).r;
		}
		dark = cloud_share * (1.0 - clamp(light + cloud_offset, 0.0, 1.0));
	}
	vec3 color = fog_color;
	if (beam > 0.0) {
		color = mix(color, beam_color, beam * pow(max(dot(wdir, beam_to), 0.0), beam_power));
	}
	// first the cloud's shadow on what is seen, then the fog before it
	ALPHA = 1.0 - (1.0 - dark) * (1.0 - fog);
	ALBEDO = color * fog / max(ALPHA, 1e-5);
}
