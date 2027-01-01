shader_type spatial;
render_mode cull_back;
// A body whose look has a material laid over its own (docs/07_appearances.md A7d): dissolving, with its edge in three bands of colour,
// and with a light that goes by the material's time. laid_over.gd gives it what the model's own material had and the baked curves.
// HYPOTHESIS: all of the dissolving (model_export.cpp lay_over says what of it stands in the records).
instance uniform float age = 0.0;        // s since the look was put on

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 albedo_scale = vec2(1.0);
uniform bool cut = false;
uniform float cut_at = 0.5;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform float normal_depth = 1.0;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 rough_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float rough = 1.0;
uniform sampler2D metal_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 metal_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float metal = 0.0;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_light = false;
uniform sampler2D light_tex : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec2 light_scale = vec2(1.0);
uniform float light_energy = 1.0;

uniform sampler2D curves : filter_linear, repeat_disable;   // rows: model_export.h OVER_ROWS
uniform float steps = 2.0;
uniform float seconds = 0.0;
uniform bool again = false;
uniform int dissolves = 0;
uniform bool by_place = false;
uniform float place_repeats = 1.0;       // OURS: how often the picture lies on a metre of the body
uniform sampler2D mask_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 mask_scale = vec2(1.0);
uniform bool mask_srgb = false;          // the picture's own format (docs/05): brought to linear before it is measured
uniform bool noise_srgb = false;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 noise_scale = vec2(1.0);

varying vec3 place;

void vertex() {
	place = vec3(UV2, CUSTOM0.x);
}

float straight(float v, bool srgb) {
	return srgb ? (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) : v;
}

vec4 row(float n, float part) {
	return textureLod(curves, vec2((part * (steps - 1.0) + 0.5) / steps, (n + 0.5) / 6.0), 0.0);
}

// The picture from the three sides of the body at rest, each where the surface looks its way.
float placed(vec3 p, vec2 k) {
	vec3 n = abs(cross(dFdx(p), dFdy(p)));
	n = n * n;
	n /= max(n.x + n.y + n.z, 1e-20);
	return texture(mask_tex, p.yz * k).r * n.x + texture(mask_tex, p.xz * k).r * n.y + texture(mask_tex, p.xy * k).r * n.z;
}

void fragment() {
	float part = seconds <= 0.0 ? 0.0 : (again ? fract(age / seconds) : clamp(age / seconds, 0.0, 1.0));
	vec4 c = texture(albedo_tex, UV * albedo_scale) * albedo;
	if (cut && c.a < cut_at) {
		discard;
	}
	vec4 ways = row(0.0, part);
	vec3 band = vec3(0.0);
	float in_band = 0.0;
	if (dissolves > 0) {
		float m = by_place ? placed(place * place_repeats, mask_scale) : texture(mask_tex, UV * mask_scale).r;
		m = straight(m, mask_srgb);
		if (dissolves == 2) {
			m = mix(straight(texture(noise_tex, UV * noise_scale).r, noise_srgb), m, ways.y);
		}
		float in_by = ways.x - m;            // how far inside the edge
		if (in_by <= 0.0 && ways.x < 1.0) {
			discard;
		}
		if (dissolves == 1 && ways.x < 1.0) {
			vec3 wide = max(-row(1.0, part).xyz, vec3(0.0));
			float a = wide.x;
			float b = a + wide.y;
			float d = b + wide.z;
			if (in_by < a) {
				band = row(3.0, part).rgb;
				in_band = 1.0;
			} else if (in_by < b) {
				band = row(4.0, part).rgb;
				in_band = 1.0;
			} else if (in_by < d) {
				band = row(5.0, part).rgb;
				in_band = 1.0;
			}
		}
	}
	ALBEDO = mix(c.rgb, band, in_band);
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	ROUGHNESS = rough * dot(texture(rough_tex, UV), rough_channel);
	METALLIC = metal * dot(texture(metal_tex, UV), metal_channel) * (1.0 - in_band);
	AO = texture(ao_tex, UV).r;
	vec3 light = band * ways.z * in_band;
	if (has_light) {
		light += texture(light_tex, UV * light_scale).rgb * row(2.0, part).rgb * (1.0 - in_band);
	}
	EMISSION = light * light_energy;
}
