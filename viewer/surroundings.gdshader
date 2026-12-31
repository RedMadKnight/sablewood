shader_type sky;
// What metal and polish mirror (surroundings.gd): the sky over the horizon, the lit ground under it.

uniform vec3 above = vec3(0.3);
uniform vec3 rim = vec3(0.3);
uniform vec3 below = vec3(0.1);

void sky() {
	float up = EYEDIR.y;
	COLOR = up > 0.0 ? mix(rim, above, sqrt(up)) : mix(rim, below, sqrt(-up));
}
