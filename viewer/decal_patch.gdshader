shader_type spatial;
// A ground decal drawn as a thin patch: the ground's own triangles that lie in the decal's box (SwGround patches,
// decals.gd). It does what the engine's Decal does to the ground under it (colour and normal mixed in by the picture's
// alpha), but takes its pictures straight, not from the one atlas of them all, which is made again for each new one.
// Ours: how near the eye it is drawn over the ground, and the ground's roughness (scenes.gd TERRAIN_SHADER has 0.9).
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float has_normal = 0.0;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_disable, hint_default_white;
uniform float has_orm = 0.0;
instance uniform vec4 laid = vec4(1.0);      // laid_values.gd of_decal
uniform float far = 45.0;
uniform float far_fade = 10.0;

varying float deep;
varying float steep;
varying vec3 side_v;
varying vec3 up_v;

void vertex() {
	deep = UV2.x;
	steep = UV2.y;
	side_v = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
	up_v = (MODELVIEW_MATRIX * vec4(COLOR.xyz * 2.0 - 1.0, 0.0)).xyz;
	vec4 at = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	at.xyz *= 0.9995;      // the same place in the picture, a hair nearer
	POSITION = PROJECTION_MATRIX * at;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	vec3 d = vec3(texture(normal_tex, UV).xy, 0.0);
	c.rgb *= laid.rgb;
	float a = min(c.a * laid.a, 1.0) * clamp(1.0 - (length(VERTEX) - far) / max(far_fade, 0.001), 0.0, 1.0);
	if (any(lessThan(vec3(UV, deep), vec3(0.0))) || any(greaterThan(vec3(UV, deep), vec3(1.0))) || a < 0.004 || dot(normalize(NORMAL), normalize(up_v)) < steep) {
		discard;
	}
	ALBEDO = c.rgb;
	ALPHA = a;
	ROUGHNESS = 0.9;
	if (has_orm > 0.5) {
		vec3 o = texture(orm_tex, UV).rgb;
		AO = o.r;
		ROUGHNESS = o.g;
	}
	if (has_normal > 0.5) {
		// as the engine turns a decal's normal: Y the other way round, Z out of the box along its Y
		d.xy = d.xy * vec2(2.0, -2.0) - vec2(1.0, -1.0);
		d.z = sqrt(max(0.0, 1.0 - dot(d.xy, d.xy)));
		vec3 x = normalize(side_v);
		vec3 y = normalize(up_v);
		vec3 z = cross(x, y);
		NORMAL = normalize(mix(NORMAL, x * d.x + y * d.z + z * d.y, a));
	}
}
