// The ground of the map of a place: see map_ground.gd. A vertex's place is the world's, in metres.
// Its colour says what is drawn: red a mask (a scene's, or none: closed), black the cover of what he has not seen (only its alpha counts).
shader_type canvas_item;
render_mode unshaded;

uniform vec3 closed_color;
uniform vec3 open_color;
uniform vec4 border_color;
uniform float border_wide;      // metres
uniform float border_strength;
uniform float ramp;             // metres from a mask's black to its white
uniform sampler2D paper : repeat_enable, filter_linear_mipmap;
uniform vec3 paper_mean = vec3(1.0);
uniform float paper_m;          // metres for one picture of the paper; 0: none
uniform sampler2D hatches : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec4 tint;              // the hatches'; alpha 0: none
uniform float hatches_m;        // metres for one picture of the hatches
uniform float cut;              // how light the picture is where a line begins
uniform float noise_size;
uniform float noise_strength;
uniform sampler2D near : repeat_disable, filter_linear;     // how far the nearest way is, 1 for the hatches' spread and more
uniform vec2 near_at;
uniform vec2 near_size = vec2(0.0);

varying vec2 at;
varying float is_mask;

void vertex() {
	at = VERTEX;
	is_mask = COLOR.r;
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	vec3 c = closed_color;
	if (paper_m > 0.0) {
		c *= texture(paper, at / paper_m).rgb / paper_mean;
	}
	if (is_mask > 0.5) {
		float v = t.r;
		float open = smoothstep(0.35, 0.65, v);
		float pixel = length(dFdx(at));
		if (tint.a > 0.0 && near_size.x > 0.0) {
			vec2 p = at / hatches_m;
			vec2 shake = (texture(noise, p * noise_size).rg - 0.5) * noise_strength;
			float line = smoothstep(cut - 0.12, cut + 0.12, texture(hatches, p + shake).r);
			float far = texture(near, (at - near_at) / near_size).r;
			c = mix(c, tint.rgb, line * (1.0 - open) * (1.0 - far) * tint.a);
		}
		c = mix(c, open_color, open);
		float from = abs(v - 0.5) * ramp;
		float edge = 1.0 - smoothstep(border_wide * 0.5, border_wide * 0.5 + pixel, from);
		c = mix(c, border_color.rgb, clamp(edge * border_color.a * border_strength, 0.0, 1.0));
		COLOR = vec4(c, 1.0);
	} else {
		COLOR = vec4(c, t.a);
	}
}
