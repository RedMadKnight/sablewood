// The sky behind the world (sky_look.gd), drawn only where nothing stands: at the far end of the depth, before every other see-through thing.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform mat4 to_scene = mat4(1.0);        // Godot's world -> the game's, Z up
uniform vec3 top : source_color = vec3(0.5);
uniform vec3 rim : source_color = vec3(0.5);
uniform float top_from = 90.0;            // degrees over the horizon: where the colour above is whole, and where the one at the horizon ends
uniform float rim_to = 8.0;
uniform float light = 1.0;
uniform float haze = 0.0;                 // the fog's share of the sky
uniform vec3 fog_color : source_color = vec3(0.6, 0.7, 0.8);
uniform vec3 deep : source_color = vec3(0.6, 0.7, 0.8);      // what is seen under the horizon, where the world ends
uniform float edge = 4.0;                 // ours: degrees over which the one goes over into the other
uniform sampler2D panorama : source_color, repeat_enable, filter_linear_mipmap, hint_default_white;
uniform float panorama_share = 0.0;
uniform float panorama_turn = 0.0;        // shares of a turn

uniform vec3 to_sun = vec3(0.0, 0.0, 1.0);
uniform vec3 sun_color : source_color = vec3(1.0);
uniform float sun_light = 0.0;
uniform float sun_radius = 0.275;         // degrees
uniform float stars = 0.0;
uniform float stars_density = 0.1;
uniform float stars_scale = 0.8;

uniform float cloud = 0.0;                // the clouds' brightness; 0: none
uniform sampler2D cover_map : repeat_enable, filter_linear_mipmap, hint_default_black;
uniform sampler2D cirrus_map : repeat_enable, filter_linear_mipmap, hint_default_black;
uniform float cover_more = 0.0;
uniform float thick = 1.0;
uniform float cirrus = 0.0;
uniform float shell = 3000.0;             // m: the ball the clouds lie round, and how high over it
uniform float height = 100.0;
uniform vec2 drift = vec2(0.0);           // m a second
uniform vec4 map_moved = vec4(0.0);

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.0, 1.0);
}

float speck(vec3 at) {
	at = fract(at * 0.1031);
	at += dot(at, at.zyx + 31.32);
	return fract((at.x + at.y) * at.z);
}

void fragment() {
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 0.5, 1.0);
	vec3 dir = normalize(mat3(to_scene) * (mat3(INV_VIEW_MATRIX) * (v.xyz / v.w)));
	float up = degrees(asin(clamp(dir.z, -1.0, 1.0)));
	float k = top_from > rim_to ? clamp((up - rim_to) / (top_from - rim_to), 0.0, 1.0) : step(rim_to, up);
	vec3 sky = mix(rim, top, k) * light;
	if (panorama_share > 0.0) {
		vec2 uv = vec2(atan(dir.y, dir.x) / TAU + panorama_turn, 0.5 - up / 180.0);
		sky = textureLod(panorama, uv, 0.0).rgb * panorama_share;
	}
	if (up > 0.0) {
		if (stars > 0.0) {
			vec3 cell = dir * 160.0 / max(stars_scale, 0.1);
			float one = speck(floor(cell));
			float far = length(fract(cell) - 0.5);
			sky += vec3(stars * step(1.0 - stars_density * 0.1, one) * smoothstep(0.35, 0.05, far));
		}
		if (sun_light > 0.0) {
			float off = degrees(acos(clamp(dot(dir, to_sun), -1.0, 1.0)));
			sky += sun_color * sun_light * smoothstep(sun_radius * 1.3, sun_radius * 0.8, off);
		}
		if (cloud > 0.0) {
			float rise = shell * dir.z;
			float way = sqrt(rise * rise + 2.0 * shell * height + height * height) - rise;
			float wide = 2.0 * sqrt(2.0 * shell * height + height * height);
			vec2 uv = (dir.xy * way + drift * TIME) / wide + 0.5;
			vec2 had = texture(cover_map, uv + map_moved.xy).rg;
			float cover = clamp(max(had.r, had.g) + cover_more, 0.0, 1.0);
			float thin = texture(cirrus_map, uv + map_moved.zw).r * cirrus;
			float share = 1.0 - (1.0 - clamp(thin, 0.0, 1.0)) * exp(-thick * cover);
			sky = mix(sky, mix(rim, sun_color, 0.5) * light * cloud, share);
		}
	}
	sky = mix(sky, fog_color, haze);
	ALBEDO = mix(deep, sky, smoothstep(0.0, edge, up));
}
