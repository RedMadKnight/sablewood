// A plant's surface as the engine's own material draws it (what a model's has: a picture, its relief, roughness, metal, shade, glow,
// holes), moved by the wind and by who goes through it. plants.gd puts the lines PLANT_... and the render mode in.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// PLANT
#include "res://viewer/plant_wind.gdshaderinc"

#ifdef PLANT_ANISOTROPIC
#define PLANT_FILTER filter_linear_mipmap_anisotropic
#else
#define PLANT_FILTER filter_linear_mipmap
#endif
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, PLANT_FILTER, repeat_enable, hint_default_white;
uniform float alpha_scissor_threshold = 0.5;
uniform float roughness = 1.0;
uniform sampler2D texture_roughness : hint_default_white, PLANT_FILTER, repeat_enable;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float metallic = 0.0;
uniform sampler2D texture_metallic : hint_default_white, PLANT_FILTER, repeat_enable;
uniform vec4 metallic_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float specular = 0.5;
uniform sampler2D texture_normal : hint_roughness_normal, PLANT_FILTER, repeat_enable;
uniform float normal_scale = 1.0;
uniform sampler2D texture_ao : hint_default_white, PLANT_FILTER, repeat_enable;
uniform vec4 ao_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float ao_light_affect = 0.0;
uniform vec4 emission : source_color = vec4(0.0);
uniform sampler2D texture_emission : source_color, hint_default_black, PLANT_FILTER, repeat_enable;
uniform float emission_energy = 1.0;

void vertex() {
	VERTEX = plant_moved(VERTEX, MODEL_MATRIX, INSTANCE_CUSTOM.xyz);
}

void fragment() {
	vec4 c = texture(texture_albedo, UV) * albedo;
	ALBEDO = c.rgb;
#ifdef PLANT_HOLES
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;
#endif
	METALLIC = dot(texture(texture_metallic, UV), metallic_channel) * metallic;
	SPECULAR = specular;
	ROUGHNESS = dot(texture(texture_roughness, UV), roughness_channel) * roughness;
#ifdef PLANT_RELIEF
	NORMAL_MAP = texture(texture_normal, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
#endif
#ifdef PLANT_SHADE
	AO = dot(texture(texture_ao, UV), ao_channel);
	AO_LIGHT_AFFECT = ao_light_affect;
#endif
#ifdef PLANT_GLOW
	vec3 g = texture(texture_emission, UV).rgb;
	EMISSION = PLANT_GLOW * emission_energy;
#endif
}
