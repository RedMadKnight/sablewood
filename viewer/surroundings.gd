extends RefCounted
# What shiny things mirror. The game's lighting sets place reflection probes (MarkerReflectionProbeData: a box or a ball by vecScale,
# flInnerScale, flCaptureScale; snoTexture is mostly none: the picture is then taken on the spot), 37 of 60 sets looked at have
# some. Not placed yet: each costs six more drawings of the scene. Without any, metal had nothing to mirror and was black.
# OURS instead: one plain picture for the whole world, by the weather: its fog's colour round the horizon, that and the hero's light
# above, a darker ground below; the rule picture.mirrored is how bright.

const Rules = preload("res://viewer/rules.gd")
const Shade = preload("res://viewer/surroundings.gdshader")


static func lay(e: Environment, w: Dictionary) -> void:
	var share := Rules.num("picture.mirrored", 0.3)
	if share <= 0.0 or not w.has("fog_color"):
		e.reflected_light_source = Environment.REFLECTION_SOURCE_BG
		return
	var fog := (w.fog_color as Color).srgb_to_linear()
	if e.sky == null:
		e.sky = Sky.new()
		e.sky.radiance_size = Sky.RADIANCE_SIZE_64
		e.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		e.sky.sky_material = ShaderMaterial.new()
		(e.sky.sky_material as ShaderMaterial).shader = Shade
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var over: Color = fog.lerp((w.get("hero_color", w.fog_color) as Color).srgb_to_linear() * maxf(fog.get_luminance(), 0.02), 0.5)
	var m: ShaderMaterial = e.sky.sky_material
	for k in [["above", over], ["rim", fog], ["below", fog * 0.35]]:
		var now := Vector3(k[1].r, k[1].g, k[1].b) * share
		var had = m.get_shader_parameter(k[0])
		if not (had is Vector3) or (had as Vector3).distance_to(now) > 0.004:      # (each change makes the picture anew)
			m.set_shader_parameter(k[0], now)
