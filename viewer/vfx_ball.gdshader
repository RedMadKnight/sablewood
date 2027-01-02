shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
// docs/07 A9ae: a ball that bends what is behind it and has a colour besides. The bending is not drawn. The colour is the picture's
// (slot 1), as strong as the surface faces the eye: "Fresnel Color Power", turned round by "Fresnel Inverse" (HYPOTHESIS: as A9z),
// times "color pass alpha multiplier" and the alpha of the particle that carries it.
uniform sampler2D picture : source_color, repeat_enable, filter_linear_mipmap;
uniform vec4 picture_xf = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 picture_from = vec4(0.0);
uniform vec4 tint = vec4(1.0);
uniform float intensity = 1.0;   // Color Intensity
uniform float glow = 1.0;        // Emissive, emissive multiplier: the part that shines by itself
uniform float lit = 0.0;         // 1: a shader of the "_lit" kind takes the scene's light too
uniform float strength = 1.0;    // color pass alpha multiplier, Alpha Brightness Global
uniform float power = 1.0;       // Fresnel Color Power
uniform bool inverse = false;    // Fresnel Inverse: soft at the edge; else it shows at the edge only

// A9y: a picture's place: turned about its middle by from.z (radians) and from.w more each second (aRotationInitial, unk_e5b0c7f),
// then its scale, where it begins (flUTransInitial, flVTransInitial) and its run.
vec2 put(vec2 uv, vec4 xf, vec4 from, float t) {
	if (from.z != 0.0 || from.w != 0.0) {
		float a = from.z + from.w * t;
		uv = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (uv - 0.5) + 0.5;
	}
	return uv * xf.xy + from.xy + xf.zw * t;
}

void fragment() {
	vec4 c = texture(picture, put(UV, picture_xf, picture_from, TIME));
	vec3 colour = c.rgb * tint.rgb * COLOR.rgb * intensity;
	float facing = dot(NORMAL, NORMAL) > 0.01 ? abs(dot(normalize(NORMAL), normalize(VIEW))) : 1.0;
	ALBEDO = colour * lit;
	EMISSION = colour * glow;
	SPECULAR = 0.0;
	ALPHA = clamp(c.a * tint.a * strength * pow(clamp(inverse ? facing : 1.0 - facing, 0.0001, 1.0), power), 0.0, 1.0) * COLOR.a;
}
