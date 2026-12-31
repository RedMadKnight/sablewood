shader_type canvas_item;
// The weather's vignette (vignette.gd): its colour laid over the picture's rim.
render_mode unshaded;

uniform vec3 tint = vec3(0.0);
uniform vec2 centre = vec2(0.5);
uniform vec2 shape = vec2(1.0);
uniform float intensity = 0.0;
uniform float smoothness = 1.0;
uniform float share = 1.0;

void fragment() {
	vec2 d = (UV - centre) * shape * intensity;
	float left = pow(clamp(1.0 - dot(d, d), 0.0, 1.0), smoothness);
	COLOR = vec4(tint, (1.0 - left) * share);
}
