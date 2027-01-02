extends RefCounted
## The glow round what is brighter than the picture can show, by the weather (group 47). docs/14_effects.md E13.
##
## hOptionalWeatherFields.fEnableAdvancedBloomSettings (1 in 886 of 1,333 with their parents' fields) with tAdvancedBloomSettings.flBloomWeight0 to 5
##     (1, 2, 3, 10, 5, 3 in 671) and rgbaBloomTint0 to 5; rgbaBloomTint, where the other is off.
## HYPOTHESIS: the weights are of six pictures, each half as large as the one before, and their sum counts as one: so they are the engine's first six levels.
## OURS: the whole strength, rule weather.bloom (the records have none), 0 until it has been looked at; the brightness it begins at, the engine's 1.
## Not used: the tints (nearly white; the engine has one for all levels) and pathBloomPreserveColor (1 in 242 of 252).

const Rules = preload("res://viewer/rules.gd")
const LEVELS := 6


## What weather.gd read() puts under "bloom": {weights}, {} where the record turns it on for none.
static func read(r: Dictionary, _tod: float, _sample: Callable) -> Dictionary:
	if int((r.get("hOptionalWeatherFields", {}) as Dictionary).get("fEnableAdvancedBloomSettings", 0)) != 1:
		return {}
	var a = r.get("tAdvancedBloomSettings")
	var f = a.get("hOptionalAdvancedBloomSettingsFields") if a is Dictionary else null
	if not (f is Dictionary):
		return {}
	var out := {}
	var sum := 0.0
	for i in LEVELS:
		out["weight%d" % i] = maxf(float(f.get("flBloomWeight%d" % i, 0.0)), 0.0) if f.get("flBloomWeight%d" % i) != null else 0.0
		sum += float(out["weight%d" % i])
	if sum <= 0.0:
		return {}
	for k in out:
		out[k] = float(out[k]) / sum
	return out


static func lay(e: Environment, b: Dictionary) -> void:
	var much := Rules.num("weather.bloom", 0.0)
	var on := much > 0.0 and not b.is_empty()
	if e.glow_enabled != on:
		e.glow_enabled = on
	if not on:
		return
	e.glow_normalized = false      # (shares already)
	e.glow_intensity = much
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = 1.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for i in LEVELS:
		e.set_glow_level(i, float(b.get("weight%d" % i, 0.0)))
