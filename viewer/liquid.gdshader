// The liquid in a bowl, a vat, a pot (shader vfx_actor_unique_worldSpaceLiquid; read by igc_materials.gd liquid_material).
// Values and pictures are the material's; how they combine is a HYPOTHESIS by the values' names (docs/07 A9y): what lies under
// the surface is seen times "water translucency" to the power of "water depth override" metres; over it lies the picture of
// slot 1 where the mask of slot 19 has it, by "Water Color Opacity"; the edge fades by "Env Soft Alpha Distance" and "Power".
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D colour : source_color, hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bumps_a : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bumps_b : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 colour_xf = vec4(1.0, 1.0, 0.0, 0.0);      // u scale, v scale, u speed, v speed
uniform vec4 mask_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 a_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 b_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 through = vec3(0.6);        // water translucency
uniform float metres = 1.0;              // water depth override
uniform float opacity = 1.0;             // Water Color Opacity
uniform vec3 tint = vec3(1.0);           // Color Global Tint
uniform float glow = 0.0;                // Emissive
uniform float world_scale = 1.0;         // World Space Texture Scale
uniform bool colour_by_uv = false;       // Color UV Type 1: the mesh's own; else the place in the world
uniform bool mask_by_uv = false;         // Alpha 1 UV Type
uniform float shine = 0.15;              // Specular Reflectance
uniform float edge = 0.2;
uniform float edge_power = 1.0;
uniform float bump = 0.35;               // ours (rule water.bump)
uniform float rough = 0.12;              // ours (rule water.roughness): the least; the records' 0 shows a hard spot

varying vec2 place;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	place = vec2(w.x, -w.z) * world_scale;
}

void fragment() {
	vec2 at_c = (colour_by_uv ? UV : place) * colour_xf.xy + colour_xf.zw * TIME;
	vec2 at_m = (mask_by_uv ? UV : place) * mask_xf.xy + mask_xf.zw * TIME;
	vec2 lean = (texture(bumps_a, place * a_xf.xy + a_xf.zw * TIME).xy + texture(bumps_b, place * b_xf.xy + b_xf.zw * TIME).xy - vec2(1.0)) * bump;
	NORMAL = normalize((VIEW_MATRIX * vec4(lean.x, 1.0, -lean.y, 0.0)).xyz);
	vec3 seen = textureLod(screen_tex, SCREEN_UV + lean * 0.03, 0.0).rgb * pow(through, vec3(metres));
	vec4 c = texture(colour, at_c);
	float cover = clamp(c.a * texture(mask, at_m).r * opacity, 0.0, 1.0);
	ALBEDO = c.rgb * tint * cover;
	EMISSION = seen * (1.0 - cover) + c.rgb * tint * cover * glow;
	ROUGHNESS = rough;
	SPECULAR = shine;
	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw, 1.0);
	float d = raw <= 0.0 ? 20.0 : max(VERTEX.z - v.z / v.w, 0.0);
	ALPHA = pow(clamp(d / max(edge, 0.01), 0.0, 1.0), edge_power);
}
