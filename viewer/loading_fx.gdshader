// Our own life for the gates loading picture (2DUI_LoadingScreen_Rivergate, 2105201). In the game
// it is a still picture; nothing in its files moves it. On the picture's TextureRect (UV = the
// picture's own), with noise textures from the game's files (loading_fx in menu.gd):
//   water    below the water line the picture ripples sideways, more toward the bottom, and the
//            light on it shimmers;
//   crack    the gate's crack breathes;
//   fog      a faint mist drifts across the ground.
// Places are in the picture's UV, read from it by eye. The fires we once added (flames pushed up
// by a fire noise, a warm glow round them) are left out at the user's word (2026-12-20).
shader_type canvas_item;

uniform sampler2D ripple : filter_linear, repeat_enable;        // weatherVFX_heatDistortion_UVDistortion (440728)
uniform sampler2D mist : filter_linear, repeat_enable;          // uvDist_noise_softClouds_24_Color (40617)
uniform float time_now = -1.0;   // >= 0: this time instead of TIME (checks)
uniform float aspect = 1.7778;   // the picture's width / height
uniform float water_line = 0.845;
uniform vec3 mist_color = vec3(0.55, 0.62, 0.42);

void fragment() {
	float t = time_now >= 0.0 ? time_now : TIME;
	vec2 uv = UV;
	vec2 off = vec2(0.0);
	// water: sideways ripples, stronger toward the bottom
	float wet = smoothstep(water_line, water_line + 0.05, uv.y);
	if (wet > 0.0) {
		float depth = (uv.y - water_line) / (1.0 - water_line);
		vec2 r = texture(ripple, vec2(uv.x * 2.0, uv.y * 14.0 - t * 0.12)).rg - 0.5;
		off += wet * vec2(r.x * 0.010, r.y * 0.003) * (0.4 + depth);
	}
	vec4 c = texture(TEXTURE, uv + off);
	// water: the light on it shimmers
	if (wet > 0.0) {
		float s = texture(ripple, vec2(uv.x * 6.0 + t * 0.03, uv.y * 30.0 - t * 0.25)).r;
		c.rgb *= 1.0 + wet * (s - 0.5) * 0.7 * smoothstep(0.05, 0.4, dot(c.rgb, vec3(0.33)));
	}
	float bright = smoothstep(0.35, 0.8, max(c.r, c.g));
	// the crack breathes
	float crack = smoothstep(0.012, 0.0, abs(uv.x - 0.5)) * smoothstep(0.28, 0.33, uv.y) * smoothstep(0.9, 0.84, uv.y);
	c.rgb *= 1.0 + crack * bright * (0.12 * sin(t * 1.7) + 0.06 * sin(t * 4.3));
	// mist over the ground, drifting
	float m = texture(mist, vec2(uv.x * 0.8 + t * 0.012, uv.y * 2.5 + t * 0.004)).r;
	m *= texture(mist, vec2(uv.x * 1.6 - t * 0.008, uv.y * 4.0)).g;
	float band = smoothstep(0.55, 0.75, uv.y) * smoothstep(1.0, 0.85, uv.y);
	c.rgb += mist_color * m * band * 0.10;
	COLOR = c;
}
