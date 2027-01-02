// How a plant moves (viewer/plants.gd works the numbers out of the appearance's ptSpeedTreeWind and the weather's wind; docs/09 W7j).
// Lengths are the model's own metres, its axes the game's: z up, the root at 0.
global uniform vec3 plant_wind;      // where the wind goes, length 1, the engine's axes; zero: none
global uniform float plant_now;      // s

uniform vec4 plant_size;             // tall: where the trunk's move is whole; reach: where a branch's is; top; how strong a leaf's own move is (0: no leaves)
uniform vec4 plant_trunk;            // lean (m at the top), sway (m), how much later the top moves than the root (rad), how unlike each other two stand (turns)
uniform vec4 plant_branch;           // lean, sway (m at its reach), - , unlikeness
uniform vec4 plant_twig;             // the second branches', the same
uniform vec4 plant_leaf;             // along the wind, across it (m), - , unlikeness
uniform vec4 plant_turns;            // turns a second: trunk, branch, twig, leaf
uniform vec4 plant_at;               // the turns each had made at plant_since
uniform float plant_since = 0.0;
uniform vec4 plant_gust;             // how much more the trunk leans and sways in a gust, gusts a second, how long one lasts (s), how long it fades (s)

vec3 plant_moved(vec3 p, mat4 model, vec3 pushed) {
	vec3 by = vec3(0.0);
	float up = clamp(abs(p.z) / plant_size.x, 0.0, 1.0);
	if (plant_wind != vec3(0.0)) {
		vec3 along = vec3(dot(normalize(model[0].xyz), plant_wind), dot(normalize(model[1].xyz), plant_wind), dot(normalize(model[2].xyz), plant_wind));
		vec3 across = vec3(-along.y, along.x, 0.0);
		float own = fract(sin(dot(model[3].xyz, vec3(12.9898, 4.1414, 78.233))) * 437.5453);      // another for every plant
		float t = plant_now - plant_since;
		vec4 turns = plant_at + plant_turns * t;
		float gust = 0.0;
		if (plant_gust.y > 0.0) {
			float n = plant_now * plant_gust.y + own;
			float into = (fract(n) - 0.5 * fract(sin(floor(n) * 91.17) * 47.3)) / plant_gust.y;      // (begun at a time of its own in each)
			gust = smoothstep(0.0, plant_gust.z, into) * (1.0 - smoothstep(plant_gust.z, plant_gust.z + plant_gust.w, into)) * plant_gust.x;
		}
		float a = TAU * (turns.x + own * plant_trunk.w) - plant_trunk.z * up;
		by = along * (up * up * (plant_trunk.x + plant_trunk.y * (0.7 * sin(a) + 0.3 * sin(2.3 * a + 1.0))) * (1.0 + gust));
		float out_ = clamp(length(p.xy) / plant_size.y, 0.0, 1.0) * up;
		float spot = dot(p, vec3(0.37, 0.53, 0.29)) / plant_size.y + own;      // (branches beside each other move nearly together)
		float b = TAU * (turns.y + spot * plant_branch.w);
		float c = TAU * (turns.z + 2.0 * spot * plant_twig.w);
		by += out_ * (along * (plant_branch.x + plant_branch.y * sin(b) + plant_twig.x + plant_twig.y * sin(c))
				+ vec3(0.0, 0.0, 0.5) * (plant_branch.y * cos(1.3 * b) + plant_twig.y * cos(1.3 * c)));
		float d = TAU * (turns.w + dot(p, vec3(1.7, 2.3, 1.1)) * plant_leaf.w);
		by += (min(1.0, 2.0 * up) * plant_size.w) * (along * (plant_leaf.x * sin(d)) + (across + vec3(0.0, 0.0, 0.7)) * (plant_leaf.y * cos(1.7 * d)));
	}
	if (pushed != vec3(0.0)) {
		by += vec3(dot(model[0].xyz, pushed) / dot(model[0].xyz, model[0].xyz), dot(model[1].xyz, pushed) / dot(model[1].xyz, model[1].xyz),
				dot(model[2].xyz, pushed) / dot(model[2].xyz, model[2].xyz)) * clamp(abs(p.z) / plant_size.z, 0.0, 1.0);
	}
	// what leans gets no longer
	by.z -= sign(p.z) * min(dot(by.xy, by.xy) / max(2.0 * abs(p.z), 0.001), 0.6 * abs(p.z));
	return p + by;
}
