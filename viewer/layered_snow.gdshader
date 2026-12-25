// Layer 2 of the game's "layered_2_directional_blend" world materials (snowy rocks): drawn over
// the model's own material (layer 1) on the faces turned towards the material's direction. The
// weight is saturate((dot(n, dir) + bias) * power) * opacity, from layered_directional_bias,
// _power, _opacity and _vector (our reading of the names); the layer's colour texture repeats
// layered_tiling_2 times over the UVs.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D layer2 : source_color, filter_linear_mipmap, repeat_enable;
uniform float tiling = 1.0;
uniform vec3 dir = vec3(0.0, 1.0, 0.0);
uniform float bias = 0.0;
uniform float power = 1.0;
uniform float opacity = 1.0;
uniform vec3 tint = vec3(1.0);

varying vec3 world_n;

void vertex() {
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float w = clamp((dot(normalize(world_n), dir) + bias) * power, 0.0, 1.0) * opacity;
	ALBEDO = texture(layer2, UV * tiling).rgb * tint;
	ROUGHNESS = 0.8;
	ALPHA = w;
}
