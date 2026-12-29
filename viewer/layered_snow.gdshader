// Layer 2 of the game's "layered_2_directional_blend" world materials (snowy and mossy rocks): drawn
// over the model's own material (layer 1) on the faces turned towards the material's direction. The
// weight is saturate((dot(n, dir) + bias) * power) * opacity, from layered_directional_bias,
// _power, _opacity and _vector (our reading of the names); the layer's pictures repeat
// layered_tiling_2 times over the UVs: colour (slot 13), normal X and Y (48), roughness (113).
// What the shader's record says: its passes use slots 47, 48, 108 and 113 beside the colours, and no
// value or tag names the vertex colour. HYPOTHESIS, how they go together: the mesh's own normal map
// (slot 3) stays under the layer and turns the weight with it ("Env Normal Blend Overwrite Strength"
// is 0 by default: 1 leaves only the layer's own); the mask's green (slot 108) darkens the hollows
// as far as "Env AO from Mask 1 Influence" says; the roughness is times layered_roughness_multiplier.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D layer2 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mesh_normal : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D layer2_normal : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D layer2_rough : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D mask : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float has_mesh_normal = 0.0;     // 1 where the picture is there
uniform float has_layer2_normal = 0.0;
uniform float has_layer2_rough = 0.0;
uniform float weight_by_normal = 1.0;    // rule world.layer2_weight_by_normals
uniform float overwrite = 0.0;
uniform float ao_influence = 0.0;
uniform float rough_mult = 1.0;
uniform float tiling = 1.0;
uniform vec3 dir = vec3(0.0, 1.0, 0.0);
uniform float bias = 0.0;
uniform float power = 1.0;
uniform float opacity = 1.0;
uniform vec3 tint = vec3(1.0);

vec2 slope(sampler2D t, vec2 uv, float there) {
	return (texture(t, uv).rg * 2.0 - 1.0) * there;
}

void fragment() {
	vec2 own = slope(mesh_normal, UV, has_mesh_normal);
	vec3 n = normalize(NORMAL);
	vec3 turned = normalize(TANGENT * own.x + BINORMAL * own.y + n * sqrt(max(0.0, 1.0 - dot(own, own))));
	// NORMAL is already right for a thing scaled unevenly or one of a MultiMesh
	vec3 world_n = (INV_VIEW_MATRIX * vec4(mix(n, turned, weight_by_normal), 0.0)).xyz;
	ALPHA = clamp((dot(normalize(world_n), dir) + bias) * power, 0.0, 1.0) * opacity;
	if (ALPHA <= 0.0) {
		discard;      // nothing of the layer here: no pictures looked up, no lights reckoned
	}
	ALBEDO = texture(layer2, UV * tiling).rgb * tint;
	vec2 xy = own * (1.0 - overwrite) + slope(layer2_normal, UV * tiling, has_layer2_normal);
	xy /= max(1.0, length(xy));
	NORMAL_MAP = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy)))) * 0.5 + 0.5;
	ROUGHNESS = mix(0.8, clamp(texture(layer2_rough, UV * tiling).r * rough_mult, 0.0, 1.0), has_layer2_rough);
	AO = mix(1.0, texture(mask, UV).r, ao_influence);
}
