// A vertex animation texture (VAT) effect, e.g. the opening's torch fires
// (IGC_POP5510_torchFire_optimized: lookup in slot 97, positions in 149, colour in 17), read by
// igc_materials.gd. What the data showed (2026-12-21, checked on 1272004/1272005 against the mesh):
// - each vertex's UV is the centre of its texel in the lookup; one frame takes
//   ceil(vertices / lookup width) rows, frame f's texel lies f * rows_per_frame rows lower;
// - a lookup texel's bytes give the data texel: u = (R * 256 + G) / 65535, v = (B * 256 + A) / 65535
//   (R the high byte: the three corners of a triangle then land within a centimetre of each other);
// - the position texel is the vertex in model space, in centimetres; the colour texel is HDR.
// Ours, not read: 30 frames a second, additive blending, and how bright the colour shows.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D lookup : filter_nearest, repeat_disable;
uniform sampler2D pos_tex : filter_nearest, repeat_disable;
uniform sampler2D col_tex : filter_nearest, repeat_disable;
uniform ivec2 lookup_size = ivec2(1);
uniform ivec2 data_size = ivec2(1);
uniform int rows_per_frame = 1;
uniform int frames = 1;
uniform float start_frame = 1.0;   // the material's Vert Anim VAT Start Frame (1 = the first)
uniform float fps = 30.0;          // ours
uniform float unit = 0.01;         // centimetres to metres
uniform float brightness = 0.08;   // ours: the material's emissive multiplier x 0.001

uniform float max_edge = 0.1;       // ours: a triangle with an edge longer than this (metres) in a frame is dropped (the flame's spikes). Picked on the opening's torch: 0.05 left a thin ragged flame, 0.15 and 0.25 a spike on top

varying vec4 col;

// The data texel of the vertex whose lookup UV is `uv`, in frame `f`; false when the lookup has none.
bool data_at(vec2 uv, int f, out ivec2 dc) {
	int row = int(uv.y * float(lookup_size.y));
	if (row >= rows_per_frame) {
		dc = ivec2(0);
		return false;
	}
	ivec2 lc = ivec2(int(uv.x * float(lookup_size.x)), row + f * rows_per_frame);
	vec4 l = floor(texelFetch(lookup, clamp(lc, ivec2(0), lookup_size - 1), 0) * 255.0 + 0.5);
	vec2 d = vec2(l.r * 256.0 + l.g, l.b * 256.0 + l.a) / 65535.0;
	dc = clamp(ivec2(d * vec2(data_size)), ivec2(0), data_size - 1);
	return true;
}

void vertex() {
	int f = int(mod(floor(TIME * fps) + start_frame - 1.0, float(frames)));
	ivec2 dc;
	if (!data_at(UV, f, dc)) {
		// not in the lookup (seen: the mesh's last two triangles, at its box's corners, UV (0, 1)):
		// collapsed to one point, so they draw nothing
		VERTEX = vec3(0.0);
		col = vec4(0.0);
	} else {
		VERTEX = texelFetch(pos_tex, dc, 0).xyz * unit;
		col = texelFetch(col_tex, dc, 0);
		// CUSTOM0: the lookup UVs of the triangle's other two corners (igc_player.gd _vat_meshes).
		// A corner whose particle is gone or new lands far off, and the triangle drew a long
		// spike: such a triangle is collapsed.
		ivec2 d1;
		ivec2 d2;
		if (CUSTOM0 != vec4(0.0) && data_at(CUSTOM0.xy, f, d1) && data_at(CUSTOM0.zw, f, d2)) {
			vec3 p1 = texelFetch(pos_tex, d1, 0).xyz * unit;
			vec3 p2 = texelFetch(pos_tex, d2, 0).xyz * unit;
			float e = max(distance(VERTEX, p1), max(distance(VERTEX, p2), distance(p1, p2)));
			if (e > max_edge) {
				VERTEX = vec3(0.0);
				col = vec4(0.0);
			}
		}
	}
}

void fragment() {
	vec3 c = max(col.rgb, vec3(0.0)) * clamp(col.a, 0.0, 1.0) * brightness;
	// ours: an HDR colour past 1 is scaled down as a whole, not clipped per channel: clipped,
	// the fire's orange went white wherever its layers added up
	float top = max(c.r, max(c.g, c.b));
	ALBEDO = top > 1.0 ? c / top : c;
}
