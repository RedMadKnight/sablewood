// One volume of fog (FogVolumeInstanceData, docs/09 W12), lit by the scene's own lights through the engine's volumetric fog.
// The values are the record's, by their names; how they combine is a HYPOTHESIS: the fog's thickness is flDensity, full
// within flInnerScale of the volume and gone at its edge, thinner with height as exp(-h / flHeightScale) (h: 0 at the
// volume's foot, 1 at its top), and broken up by a noise: lerp(1, noise + flNoiseOffset held in 0-1, flNoiseScale).
// What it takes from the light on a metre is thickness * (flScatteringCoeff + flAbsorptionCoeff), what it gives back the
// first's share of it. fog_volumes.gd density_at is the same sum on the processor, for the check.
shader_type fog;

uniform float density = 1.0;             // flDensity * (scattering + absorption) * ours (rule weather.fog_volume_density)
uniform vec3 colors[8];                  // pathHeightColor times the scattering's share, linear
uniform float color_at[8];
uniform int color_count = 1;
uniform float emissive = 0.0;
uniform bool box = false;                // eShape 1, else a ball
uniform float inner = 0.9;
uniform float height_scale = 1.0;
uniform float noise_share = 0.0;
uniform float noise_offset = 0.0;
uniform sampler3D noise_tex : repeat_enable, filter_linear;
uniform float noise_per_m = 0.1;         // turns of the noise a metre: flNoiseUVScale / ours (rule weather.fog_noise_m)
uniform vec3 drift = vec3(0.0);          // m/s, the weather's wind times flWindSpeedFactor
uniform float churn = 0.0;               // flFlowSpeed times ours (rule weather.fog_flow), turns/s

void fog() {
	vec3 q = UVW * 2.0 - 1.0;
	float r = box ? max(abs(q.x), max(abs(q.y), abs(q.z))) : length(q);
	float d = 1.0 - smoothstep(min(inner, 0.99), 1.0, r);
	d *= exp(-UVW.z / max(height_scale, 0.001));
	if (noise_share > 0.0 && d > 0.0) {
		vec3 at = (WORLD_POSITION - drift * TIME) * noise_per_m;
		float n = 0.5 * (texture(noise_tex, at + vec3(0.0, churn * TIME, 0.0)).r + texture(noise_tex, at * 1.7 - vec3(churn * TIME, 0.0, 0.0)).r);
		d *= mix(1.0, clamp(n + noise_offset, 0.0, 1.0), clamp(noise_share, 0.0, 1.0));
	}
	vec3 c = colors[0];
	for (int i = 1; i < color_count; i++) {
		c = mix(c, colors[i], clamp((UVW.z - color_at[i - 1]) / max(color_at[i] - color_at[i - 1], 0.0001), 0.0, 1.0));
	}
	DENSITY = d * density;
	ALBEDO = c;
	EMISSION = c * emissive * d;
}
