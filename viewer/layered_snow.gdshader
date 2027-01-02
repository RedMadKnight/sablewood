// Layer 2 of the game's "layered_2_directional_blend" world materials (grass, snow and moss on rocks) and the colours
// of their edges and hollows: drawn over the model's own material (layer 1).
// The weight is saturate((dot(n, dir) + bias) * power), from layered_directional_bias_2, _power_2 and _vector_2; the
// layer's pictures repeat layered_tiling_2 times "Layer 2 - U/V Scale" over the UVs: colour (slot 13), normal X and Y
// (48), roughness (113).
// What the shader's record says: its passes use slots 47, 48, 108 and 113 beside the colours, the defaults of all values
// (scenes.gd _layer2_data), and no value or tag names the vertex colour. HYPOTHESIS, how they go together:
// - the mesh's own normal map (slot 3) stays under the layer and turns the weight with it ("Env Normal Blend Overwrite
//   Strength" is 0 by default: 1 leaves only the layer's own);
// - half a weight goes by the height of layer 1 (the alpha of slot 11, turned over with _height_invert_2) as far as
//   layered_directional_height_intensity_2 says: the layer fills the low places first; a full weight covers all;
// - the mask's blue (slot 108) holds the layer back as far as "Env Directional Blend Mask1B Influence" says;
// - the mask's red is the curvature, a half where it is flat: an edge's colour goes on by ramp(min, max) of it, a
//   hollow's by that of 1 - red, each laid over the stone by its opacity. A ramp may fall (max below min);
// - the mask's green darkens the hollows by "Env AO from Mask 1 Influence"; the roughness is times layered_roughness_multiplier.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D layer2 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mesh_normal : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D layer2_normal : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D layer2_rough : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D mask : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D height : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float has_layer2 = 1.0;          // 1 where the picture is there
uniform float has_mesh_normal = 0.0;
uniform float has_layer2_normal = 0.0;
uniform float has_layer2_rough = 0.0;
uniform float weight_by_normal = 1.0;    // rule world.layer2_weight_by_normals
uniform float overwrite = 0.0;
uniform float ao_influence = 0.0;
uniform float mask_influence = 0.0;
uniform float mask_invert = 0.0;
uniform float height_intensity = 0.0;
uniform float height_invert = 0.0;
uniform vec2 height_tiling = vec2(1.0);
uniform float rough_mult = 1.0;
uniform float base_rough = 0.8;          // layer 1's
uniform float brightness = 1.0;          // Env Albedo Brightness, of the whole
uniform vec2 tiling = vec2(1.0);
uniform vec3 dir = vec3(0.0, 1.0, 0.0);
uniform float bias = 0.0;
uniform float power = 1.0;
uniform vec3 tint = vec3(1.0);
// colours over the stone: the last of the three is the opacity, 0: none
uniform vec3 directional_color = vec3(1.0);
uniform vec3 directional_way = vec3(0.0);      // bias, power
uniform vec3 directional_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 cavity_color = vec3(1.0);
uniform vec3 cavity_way = vec3(0.0);           // min, max
uniform vec3 edge_color = vec3(1.0);
uniform vec3 edge_way = vec3(0.0);

vec2 slope(sampler2D t, vec2 uv, float there) {
	return (texture(t, uv).rg * 2.0 - 1.0) * there;
}

float ramp(float x, vec3 way) {
	return way.z > 0.0 ? clamp((x - way.x) / (way.y - way.x), 0.0, 1.0) * way.z : 0.0;
}

void fragment() {
	vec2 own = slope(mesh_normal, UV, has_mesh_normal);
	vec3 n = normalize(NORMAL);
	vec3 turned = normalize(TANGENT * own.x + BINORMAL * own.y + n * sqrt(max(0.0, 1.0 - dot(own, own))));
	// NORMAL is already right for a thing scaled unevenly or one of a MultiMesh
	vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(mix(n, turned, weight_by_normal), 0.0)).xyz);
	vec3 m = texture(mask, UV).rgb;
	float w = clamp((dot(world_n, dir) + bias) * power, 0.0, 1.0) * has_layer2;
	float h = texture(height, UV * height_tiling).r;
	w = mix(w, clamp(w * 2.0 - 1.0 + mix(h, 1.0 - h, height_invert), 0.0, 1.0), height_intensity);
	w *= mix(1.0, mix(m.b, 1.0 - m.b, mask_invert), mask_influence);

	// laid one over the other: `c` what they give, `keep` the share of layer 1 that is left
	float top = directional_way.z > 0.0 ? clamp((dot(world_n, directional_dir) + directional_way.x) * directional_way.y, 0.0, 1.0) * directional_way.z : 0.0;
	float hollow = ramp(1.0 - m.r, cavity_way);
	float edge = ramp(m.r, edge_way);
	float keep = (1.0 - top) * (1.0 - w) * (1.0 - hollow) * (1.0 - edge) * brightness;
	ALPHA = clamp(1.0 - keep, 0.0, 1.0);
	if (ALPHA < 0.01) {
		discard;      // nothing of it here: no more pictures looked up, no lights reckoned
	}
	vec3 c = mix(directional_color * top, texture(layer2, UV * tiling).rgb * tint, w);
	c = mix(mix(c, cavity_color, hollow), edge_color, edge) * brightness;
	ALBEDO = c / ALPHA;
	vec2 xy = own * (1.0 - overwrite * w) + slope(layer2_normal, UV * tiling, has_layer2_normal) * w;
	xy /= max(1.0, length(xy));
	NORMAL_MAP = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy)))) * 0.5 + 0.5;
	ROUGHNESS = mix(base_rough, mix(0.8, clamp(texture(layer2_rough, UV * tiling).r * rough_mult, 0.0, 1.0), has_layer2_rough), w);
	AO = mix(1.0, m.g, ao_influence);
}
