// The torches' glow in a cutscene's fog, added over the finished picture (after the transparent snow
// and flames, which are drawn after height_fog.gdshader). Values: igc_player.gd _fog_glow.
shader_type spatial;
render_mode unshaded, blend_add, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
// A cutscene's lights in the fog (igc_player.gd _fog_glow): the light each metre of the ray scatters
// to the eye, 1/d2 from the lamp out to its radius, summed along the ray in closed form.
const int MAX_GLOWS = 8;
uniform int glow_count = 0;
uniform vec4 glow_at[8];      // position (Godot's world), radius
uniform vec3 glow_color[8];   // linear, times its strength
uniform float glow_core = 0.35;   // ours, m: nearer than this the glow grows no more

vec3 glow(vec3 cam, vec3 dir, float d) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < min(glow_count, MAX_GLOWS); i++) {
		vec3 to = glow_at[i].xyz - cam;
		float r = glow_at[i].w;
		float mid = dot(to, dir);
		float h2 = max(dot(to, to) - mid * mid, 0.0);
		if (h2 >= r * r) {
			continue;
		}
		float half_len = sqrt(r * r - h2);
		float a = max(mid - half_len, 0.0) - mid;
		float b = min(mid + half_len, d) - mid;
		if (b <= a) {
			continue;
		}
		float h = sqrt(h2 + glow_core * glow_core);
		float edge = 1.0 - h2 / (r * r);
		sum += glow_color[i] * (atan(b / h) - atan(a / h)) / h * edge * edge;
	}
	return sum;
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view_pos = v.xyz / v.w;
	float d = length(view_pos);
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 wdir = (INV_VIEW_MATRIX * vec4(view_pos / max(d, 1e-4), 0.0)).xyz;
	ALBEDO = glow(cam, wdir, depth <= 0.0 ? 5000.0 : d);
}
