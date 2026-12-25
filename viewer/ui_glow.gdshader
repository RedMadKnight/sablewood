// Our reading of the game's UI VFX shader map vfx_ui_glow (1942499), from its materials' textures
// and values; the game's shader itself is not read. Loaded by viewer/ui_glow.gd, which fills these
// from a MaterialDefinition (docs/10_actors.md, "Title and character select").
//
// Two layers, each:
//   shape    slot 108 / 109: where it shows (its alpha, or red when the image has no alpha)
//   noise    slot 97 / 98: detail, moving by its TexAnimTranslation
//   distort  slot 105 / 106: moves the shape's and noise's UV, Distortion Map n Global Mul times
//            (Noise Mul n + Mask Mul n × shape)
//   colour   Gradient Color Bottom/Mid/Top n by the value, the mid at Gradient Color Mid Pos n
//   alpha    Alpha n × shape × noise ^ Noise Alpha Contribution n
// Slot 19 (when present) masks both, Mask 1 Min/Max. Additive.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform sampler2D shape1 : filter_linear;
uniform sampler2D shape2 : filter_linear;
uniform sampler2D noise1 : filter_linear, repeat_enable;
uniform sampler2D noise2 : filter_linear, repeat_enable;
uniform sampler2D dist1 : filter_linear, repeat_enable;
uniform sampler2D dist2 : filter_linear, repeat_enable;
uniform sampler2D mask : filter_linear;
uniform bool has_mask = false;
uniform bool layer2 = false;
uniform vec2 shape_alpha = vec2(1.0);     // 1 = the shape's alpha, 0 = its red
uniform float time_scale = 0.2;           // the speeds read as per 5 s (a guess: slower hid the water)
uniform float time_now = -1.0;            // >= 0: this time instead of TIME (checks)
// per layer: x = layer 1, y = layer 2
uniform vec4 noise_xf1 = vec4(1, 1, 0, 0);   // UV scale, velocity
uniform vec4 noise_xf2 = vec4(1, 1, 0, 0);
uniform vec4 dist_xf1 = vec4(1, 1, 0, 0);
uniform vec4 dist_xf2 = vec4(1, 1, 0, 0);
uniform vec2 uv_scale = vec2(1.0);         // Scale UV n
uniform vec2 noise_rot = vec2(0.0);        // the noise's aRotationInitial (radians, about the centre)
uniform float dist_evolve = 1.0;           // the distortion's own motion, a share of its speed (ours: the clouds 0, they ride with the noise)
uniform float gain = 1.0;                  // our own brightness factor (the water: drawn without bloom)
uniform vec2 alpha = vec2(1.0);
uniform vec2 dist_global = vec2(0.0);
uniform vec2 dist_noise = vec2(0.0);
uniform vec2 dist_mask = vec2(0.0);
uniform vec2 noise_color = vec2(1.0);
uniform vec2 noise_alpha = vec2(1.0);
uniform vec2 mid_pos = vec2(0.5);
uniform vec2 mask_range = vec2(0.0, 1.0);
uniform vec3 bottom1; uniform vec3 mid1; uniform vec3 top1;
uniform vec3 bottom2; uniform vec3 mid2; uniform vec3 top2;

float pick(vec4 c, float use_a) { return mix(c.r, c.a, use_a); }

vec3 grad(float v, vec3 b, vec3 m, vec3 t, float mp) {
	return v < mp ? mix(b, m, v / max(mp, 0.001)) : mix(m, t, (v - mp) / max(1.0 - mp, 0.001));
}

// The distortion field travels with the noise (at its screen speed, -velocity / scale) and changes
// not itself (dist_evolve): scrolled at its own full speed it pushed the noise back and forth, and the
// clouds seemed to change direction (ours, docs/10_actors.md "Title and character select").
vec4 layer(vec2 uv, float t, sampler2D shape, sampler2D noise, sampler2D dist, vec4 nxf, vec4 dxf,
		float sa, float sc, float al, float dg, float dn, float dm, float nc, float na, float mp,
		vec3 b, vec3 m, vec3 tp, float rot) {
	vec2 suv = (uv - 0.5) / sc + 0.5;
	float s0 = pick(texture(shape, suv), sa);
	vec2 ruv = mat2(vec2(cos(rot), sin(rot)), vec2(-sin(rot), cos(rot))) * (uv - 0.5) + 0.5;
	vec2 follow = nxf.zw / max(abs(nxf.xy), vec2(0.001)) * sign(nxf.xy) * t;
	vec2 d = (texture(dist, (ruv + follow) * dxf.xy + dxf.zw * t * dist_evolve).rg - 0.5) * dg * (dn + dm * s0);
	float s = pick(texture(shape, suv + d), sa);
	float n = texture(noise, ruv * nxf.xy + nxf.zw * t + d).r;
	float v = clamp(s * pow(n, nc), 0.0, 1.0);
	float a = al * s * pow(n, na);
	return vec4(grad(v, b, m, tp, mp) * a, a);
}

void fragment() {
	float t = (time_now >= 0.0 ? time_now : TIME) * time_scale;
	vec4 c = layer(UV, t, shape1, noise1, dist1, noise_xf1, dist_xf1, shape_alpha.x, uv_scale.x, alpha.x,
		dist_global.x, dist_noise.x, dist_mask.x, noise_color.x, noise_alpha.x, mid_pos.x, bottom1, mid1, top1, noise_rot.x);
	if (layer2) {
		c += layer(UV, t, shape2, noise2, dist2, noise_xf2, dist_xf2, shape_alpha.y, uv_scale.y, alpha.y,
			dist_global.y, dist_noise.y, dist_mask.y, noise_color.y, noise_alpha.y, mid_pos.y, bottom2, mid2, top2, noise_rot.y);
	}
	if (has_mask) {
		float k = smoothstep(mask_range.x, mask_range.y, texture(mask, UV).r);
		c *= k;
	}
	COLOR = c * gain;
}
