// A swipe: the mesh a blow leaves behind it (the shaders vfx_actor_weaponTrail..., read by swipes.gd; docs/14 "Swipes").
// The shape (slot 12) times the one that runs along it (14), times a mask (16) and a noise (97, in some shaders 42). HYPOTHESIS,
// as of the strips (vfx_strip.gdshader): the product times the two noise multipliers is the place along the colour gradient and,
// times "Alpha Brightness Global", the alpha; slot 94 dissolves it by the second alpha.
// Every slot's offset and every value that has a curve is in `clock`: a row for a slot (least u, v, most u, v), then VALUE_ROWS of
// values. One body's own state: INSTANCE_CUSTOM (or `body`): age, life (s, 0: none), second alpha, its draw + the distortion's share.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D clock : filter_nearest, repeat_disable;
uniform sampler2D gradient : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D shape : filter_linear_mipmap, repeat_enable;
uniform sampler2D runs : filter_linear_mipmap, repeat_enable;
uniform sampler2D over : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D dissolve : filter_linear_mipmap, repeat_enable;
uniform sampler2D bend_a : filter_linear_mipmap, repeat_enable;
uniform sampler2D bend_b : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
// in the order of swipes.gd SLOTS: shape, runs, over, noise, dissolve, bend_a, bend_b, picture
uniform vec4 lay[8];            // u scale, v scale, u speed, v speed (a second)
uniform vec4 begin[8];          // where it begins along u, v (flUTransInitial, flVTransInitial); its turning, radians a second (unk_e5b0c7f)
uniform vec4 turn[8];           // cos, sin of its turn; 1: it begins anywhere along u, along v
uniform vec4 ends = vec4(0.0);  // 1: the shape ends at its edges (x along u, y along v), the one that runs (z, w)
uniform bool along = true;      // the colour lies on a gradient; else it is a picture
uniform bool has_bend_a = false;
uniform bool has_bend_b = false;
uniform vec2 bend_a_uv = vec2(0.0);
uniform vec2 bend_b_uv = vec2(0.0);
uniform float seconds = 0.0;    // MaterialDefinition.flDuration
uniform bool by_life = true;    // dwFlags 0x10: its curves run with the life of what it is on
uniform bool again = false;     // dwFlags 0x800: and begin again
uniform float soft = 0.0;       // Alpha Soft Distance (m)
uniform float ev_alpha = 1.0;
uniform float edge_power = 0.0;
uniform float edge_slope = 1.0;
uniform bool edge_inverse = false;
uniform bool alone = false;     // no MultiMesh: `body` in INSTANCE_CUSTOM's place
uniform vec4 body = vec4(0.0, 0.0, 1.0, 0.99);
varying flat vec4 own;

void vertex() {
	own = alone ? body : INSTANCE_CUSTOM;
}

vec4 row(int y, float u) {
	float x = u * float(textureSize(clock, 0).x - 1);
	int i = int(floor(x));
	return mix(texelFetch(clock, ivec2(i, y), 0), texelFetch(clock, ivec2(min(i + 1, textureSize(clock, 0).x - 1), y), 0), fract(x));
}

vec2 at(int k, vec2 uv, float u, float pick) {
	vec4 off = row(k, u);
	vec2 one = fract(vec2(pick * 7.13, pick * 3.71) + float(k) * vec2(0.37, 0.61));
	vec2 p = mat2(vec2(turn[k].x, turn[k].y), vec2(-turn[k].y, turn[k].x)) * (uv - 0.5) + 0.5;
	float now = own.y > 0.0 ? own.x : TIME;
	if (begin[k].z != 0.0) {
		float a = begin[k].z * now;
		p = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (p - 0.5) + 0.5;
	}
	return p * lay[k].xy + begin[k].xy + mix(off.xy, off.zw, one) + lay[k].zw * now + turn[k].zw * one;
}

vec2 ended(vec2 p, vec2 yes, ivec2 size) {
	vec2 half_texel = 0.5 / vec2(size);
	return mix(p, clamp(p, half_texel, 1.0 - half_texel), yes);
}

void fragment() {
	float pick = floor(own.w) / 8.0;
	float share = fract(own.w) / 0.99;
	float whole = by_life && own.y > 0.0 || seconds <= 0.0 ? own.y : seconds;
	float u = whole > 0.0 ? (again && own.y <= 0.0 ? TIME : own.x) / whole : 0.0;
	u = again ? fract(u) : clamp(u, 0.0, 1.0);
	vec4 a = row(8, u);       // Color Intensity, Alpha Brightness Global, Alpha Noise Multiplier, Alpha Shape-Noise Multiplier
	vec4 b = row(9, u);       // Color Gradient V, Noise 1 - Alpha lerp to white, Alpha Dissolve, Swipe Scroll-Shape V Offset
	vec4 c = row(10, u);      // UV Distortion Shape Strength, Alpha Dissolve Power Max, Color Gradient U Brightness, Color Saturation
	vec4 tint = row(11, u);   // Color Global Tint
	float soft_colour = row(12, u).x;   // Color Dissolve Influence
	vec2 d = vec2(0.0);
	if (has_bend_a) d += (texture(bend_a, at(5, UV, u, pick)).rg - 0.5) * 2.0 * bend_a_uv * share;
	if (has_bend_b) d += (texture(bend_b, at(6, UV, u, pick)).rg - 0.5) * 2.0 * bend_b_uv * share;
	float level = texture(shape, ended(at(0, UV, u, pick) + d * c.x, ends.xy, textureSize(shape, 0))).r;
	level *= texture(runs, ended(at(1, UV, u, pick) + vec2(0.0, b.w) + d * c.x, ends.zw, textureSize(runs, 0))).r;
	level *= texture(over, at(2, UV, u, pick) + d).r;
	level *= mix(texture(noise, at(3, UV, u, pick) + d).r, 1.0, clamp(b.y, 0.0, 1.0));
	level *= a.z * a.w;
	float left = clamp(own.z * b.z, 0.0, 1.0);
	float gone = 1.0;
	if (left < 0.999) {
		float t = texture(dissolve, at(4, UV, u, pick) + d).r;
		gone = left <= 0.001 ? 0.0 : clamp(pow(max(t, 0.0001), c.y * (1.0 - left) / left), 0.0, 1.0) * smoothstep(0.0, 0.1, left);
	}
	float hue = level * mix(1.0, gone, clamp(soft_colour, 0.0, 1.0)) * c.z;
	vec3 k = along ? textureLod(gradient, vec2(clamp(hue, 0.002, 0.998), clamp(b.x, 0.01, 0.99)), 0.0).rgb : texture(picture, at(7, UV, u, pick)).rgb;
	k = mix(vec3(dot(k, vec3(0.2126, 0.7152, 0.0722))), k, c.w);
	k = max(k * COLOR.rgb * a.x * tint.rgb, vec3(0.0));
	ALBEDO = k / max(1.0, max(k.r, max(k.g, k.b)));
	float alpha = clamp(level * gone * a.y * ev_alpha, 0.0, 1.0) * tint.a * COLOR.a;
	if (edge_power > 0.0 && dot(NORMAL, NORMAL) > 0.01) {
		float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
		alpha *= pow(clamp((edge_inverse ? facing : 1.0 - facing) * edge_slope, 0.0001, 1.0), edge_power);
	}
	if (soft > 0.0) {
		vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
		alpha *= clamp((VERTEX.z - behind.z / behind.w) / soft, 0.0, 1.0);
	}
	ALPHA = clamp(alpha, 0.0, 1.0);
}
