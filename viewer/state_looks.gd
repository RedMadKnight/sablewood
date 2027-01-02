# How the states of a body (states.gd) are seen: the game's effects on it, its colour, the stunned one's clip and the
# states' names. From the game:
#   globals (1360) arCrowdControlEffects[kind].snoEffectGroup, ptDefaultHitEffectData[0].arDOTEffectGroups[element] and
#       .arDOTApplicationEffectGroups[element]: the effect group of each kind of control, of damage over time, of its beginning;
#   EffectGroupDefinition.ptEffects[]: particles, sounds, HitFlash (rgbaColorAdd, nHitFlashAddDuration, flHitFlashIntensity),
#       further groups; each at a hardpoint of the body (tHardpointLinks[0].tInfo.dwHash) and an offset;
#   nEffectWeightMethod 12 and arTopology: the variant for the body's ActorDefinition.eTopology (small, large, a spider ...);
#   ptEffects[].arActorVariantTypes against ActorDefinition.eVariantType: the effects of a variant of its kind (the cold and the
#       lightning shaman of the fallen, 11 and 10, each cast in their own colours; the plain one is 0);
#   the dialog Nameplate (57449): a boss's bar has a picture of its own, "DamageOverTime", over the life;
#   the names: UIToolTips (4280) "Affected_By_CC_Type_...", "DOT_Damage_...", "VulnerableDescription".
# A monster's powers are shown the same way (monster_casts.gd shows_of): "clip<group>", its clip's effect group, whose sounds
#   clip_sound.gd plays; "fx<group>@<hardpoint>", any other group, what names no hardpoint of its own standing at that one.
# Trails, ropes, shakes, rumbles, forces, fades and other looks of the body, colours over the picture (the hero's own effects only) and
#   the ends of effects by their number: more_effects.gd.
# "opening", "opened": what a door or a chest does as it is opened (ambient.gd _open): the effect group of its AnimKey_Opening clip; of one that
#   stands open already only its look and its fade.
# HYPOTHESIS:
#   nEffectWeightMethod 7 without arTopology: the n-th effect is that of topology n (the stunned group lists 0-6 in that very
#       order, the others name "normal" and "elite" variants in nearly the same); with no variant of its own a body takes the first;
#   dwConditionFlags 2, 4, 8: seen on the player himself, on a friend, on a foe (the frozen sounds "1P", "3P_Friendly",
#       "3P_Enemy" have one each, everything else all three); none of them: on all;
#   what a group adds (AddObject) lasts as long as the state; a damage over time's group with a length of its own (flDuration
#       above 0: poison's 0.25 s) is played at each fall of the damage.
#   ParticleDefinition.dwFlags bit 0: the system goes on until it is let go; without it it plays once (of the 50 read, every
#       flash has it off, 0.1 s of the stunned sign's glow, and every standing effect has it on);
#   a system's own curves (pathSystemScale, pathSystemAlpha) go by its time over tSystemDuration; one that goes on stays between
#       the curve's tLoopPointStart and tLoopPointEnd: the stunned sign appears at twice its size and ten times as bright and
#       stands at 1 and 1. A pathParticleColorIntensity with such a section inside goes by the same time, else by the particle's life;
#   a record with no count, burst and rate is one particle; with no pathParticleDuration it lives as long as the system
#       (the skull and the glow of fear);
#   the material's picture: slot 1 of the shader UI_particle_icon; slot 11 is a picture of its own when it has as many frames as the
#       mask (slot 12), else a gradient; a "3DUI" or icon shader draws over what stands before it, in the order of nSortPri;
#   an effect grows with the body's own scale;
#   a HitFlash fades by the power 1 + eHitFlashCurve, from flHitFlashIntensity to 1 within flHitFlashIntensityDuration of its
#       time; its fresnel: strongest at the body's edge.
#   nFacing 1 lies in the emitter's own plane (the ring at a slowed one's feet, the weakened one's, the stunned sign's), 0 turns
#       to the camera: of the 68 read three pictures have 1, all of them rings round the body; the rule fight.state_flat;
#   the picture of a "decal" shader is as strong as its material's "Alpha Brightness Global" says (the shadow under a staggered
#       boss, 1186129, has 0.5: at full strength it was a black hole);
#   nFacing 8 fills the screen (of 68 only g_FullScreen_playerIsBlind has it): not shown;
#   the "DamageOverTime" picture covers the life that the damage over time on the body will still take.
# OURS: fight.state_looks (whether), fight.state_looks_most (on how many bodies at once), fight.state_tint and
#   fight.frozen_tint (a standing colour after the flash, taken from the element's HitFlash; none but on the frozen: the
#   game's own shaders ShaderFX_Chr_Burning, _Poisoned, _Chilled are compiled and not read), fight.flash_strength; the
#   particles follow the hardpoint's place, not its turning; no brighter than 1.5, as scenes.gd draws all sprites.
#   What the bar's skills and the monsters met may lay is read ahead (combat.gd _expect), one at a time, when the worker is free.
#   Particles born on the body's surface (EmitterSubObjectData: the flames) come from a ball of the body's radius.
# NOT PLAYED: the sounds that last as long as the state (AddObject, all named "..._Loop"): clip_sound.gd has nothing to end one with.
#   the ends of its things (tCleanup) and a group that goes round (dwEffectFlags bit 3, tLoopDelay): effect_ends.gd;
#   HitFlash's rgbaColorMul: the body's picture times that colour, as far as its alpha says, over nHitFlashMulDuration, by the same curve;
#   eHitFlashAddFresnel, ..MulFresnel 0: the whole body alike, 1 and 2 (not told apart): mostly its edge. HitFlashDuration is a HitFlash.
# NOT SHOWN: an effect for vulnerability (globals name none).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const States = preload("res://viewer/states.gd")
const GroundMark = preload("res://viewer/ground_mark.gd")
const ClipSound = preload("res://viewer/clip_sound.gd")
const AreaSound = preload("res://viewer/area_sound.gd")
const GameText = preload("res://viewer/game_text.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const EffectEnds = preload("res://viewer/effect_ends.gd")
const HitLooks = preload("res://viewer/hit_looks.gd")
const ActorParticles = preload("res://viewer/actor_particles.gd")
const FogVolumes = preload("res://viewer/fog_volumes.gd")
const GLOBALS := 1360
const TOOLTIPS := 4280
const NAMEPLATE := 57449
const GROUP_SOUND := 40
const MSG_MADE := 1000
const GROUP_PARTICLE := 27
const CUTS_CLUTTER := 7               # ParticleDefinition.eType: no picture, it lays the grass down (446144 under steps, 155707 under a fallen thing)
const FULL_SCREEN := 8                # nFacing
const LIES := 1
const LIFT := 0.06                    # ours: m a lying picture stands over the ground
const READ_MS := 100                  # ours: how long one job reads states before it lets the world's reading go on
const GOES_ON := 1                    # ParticleDefinition.dwFlags
const COLOR_METHOD := 196190          # the material value "zSwitch Particle Color Method": 2 is a gradient
const BRIGHT_MOST := 1.5              # ours, above
const COLD := 3                       # the element whose colour a chilled and a frozen body takes
const ON_HERO := 2
const ON_FOE := 8
const AUDIENCE := 14
const LABELS := {0: "Affected_By_CC_Type_Slow", 1: "Affected_By_CC_Type_Immobilize", 2: "Affected_By_CC_Type_Stun", 4: "Affected_By_CC_Type_Taunt",
	5: "Affected_By_CC_Type_Weakened", 6: "Affected_By_CC_Type_Confused", 7: "Affected_By_CC_Type_Disabled", 9: "Affected_By_CC_Type_Chill",
	10: "Affected_By_CC_Type_Frozen", 11: "Affected_By_CC_Type_Knockdown", 13: "Affected_By_CC_Type_Fear", 100: "VulnerableDescription"}
const DOT_LABELS := {0: "DOT_Damage_Physical", 1: "DOT_Damage_Fire", 2: "DOT_Damage_Lightning", 3: "DOT_Damage_Cold", 4: "DOT_Damage_Poison", 5: "DOT_Damage_Shadow", 6: "DOT_Damage_Holy"}
const SHADER := "shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, shadows_disabled;
uniform vec3 glow = vec3(0.0);
uniform vec3 even = vec3(0.0);
uniform float power = 3.0;      // ActorDefinition.flHitFlashPower (HYPOTHESIS: how far in from the edge the flash goes); 3 before it was read
uniform vec3 rim = vec3(0.0);
uniform vec2 rim_shape = vec2(1.0, 1.0); // flFresnelPower, flFresnelSlope
void fragment() {
	float side = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float edge = pow(side, power);
	ALBEDO = even + glow * mix(0.08, 1.0, edge)
		+ rim * pow(clamp(1.0 - rim_shape.y * (1.0 - side), 0.0, 1.0), rim_shape.x);
}
"

# HitFlash's rgbaColorMul; where the flash is not the whole body's, the middle takes a third of it (ours).
const SHADE := "shader_type spatial;
render_mode blend_mul, unshaded, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 shade = vec3(1.0);
uniform float whole = 1.0;
void fragment() {
	float side = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = mix(vec3(1.0), shade, max(whole, mix(0.33, 1.0, side)));
}
"

static var _shader: Shader = null
static var _shade_shader: Shader = null
static var _globals := {}         # the worker's: the global record, read once
static var _bar := 0
static var _groups := {}         # "<state>:<topology>:<on the hero>" -> what _read gave of it
static var _of_actor := {}       # actor -> {topology, points}

var ambient = null
var _kinds := {}          # "<state>:<actor>" -> what _read gave
var _wanted := []         # [key, state, actor, on the hero] waiting for the worker
var _later := []          # the same, to be read when nothing else waits (expect)
var _to_warm := []        # particles read whose material is still to be made
var _reading := false
static var _tex := 0      # the texture size of the reading under way
var _bodies := {}         # instance id of the body's node -> {node, actor, on: {state: [holders]}, flash, mat}
var bar_picture := 0      # the image handle of the bar's "DamageOverTime" (0: none, -1: looked for in vain)
var _names := {}          # label -> text


## What is seen of a body's states: {"cc2": true, "dot1": true ...}.
static func seen(on: Dictionary) -> Dictionary:
	var out := {}
	if on.has("states"):
		for k in on.states.kinds:
			out["cc%d" % int(k)] = true
		for key in on.states.dots:
			out["dot%d" % int(on.states.dots[key].type)] = true
	for name in on.get("shows", {}):
		out[name] = true
	return out


static func _is_group(state: String) -> bool:
	return state.begins_with("clip") or state.begins_with("fx") or state.begins_with("open") or state.begins_with("hit")


## The states' names in the game's language, [] while the worker reads. (The storage is not for two threads.)
func names(storage, on: Dictionary) -> Array:
	var out := []
	var labels := {}
	for s in seen(on):
		if _is_group(s):
			continue
		var n := int(String(s).trim_prefix("cc").trim_prefix("dot"))
		var label: String = (LABELS if String(s).begins_with("cc") else DOT_LABELS).get(n, "")
		if label != "":
			labels[label] = true
	for label in labels:
		if not _names.has(label):
			var game := _game()
			if game == null or game.busy:
				continue
			_names[label] = GameText.plain(String(storage.text(TOOLTIPS, label)))
		if _names[label] != "" and not out.has(_names[label]):
			out.append(_names[label])
	return out


static func _game() -> Node:
	var loop = Engine.get_main_loop()
	return loop.root.get_node_or_null("Game") if loop is SceneTree else null


# scenes.gd, which makes the emitters; null in a check without a world.
func _view() -> Node:
	return ambient._view() if ambient != null and is_instance_valid(ambient) and ambient.has_method("_view") else null


# ---- what the records say (the worker) ---------------------------------------------------------------------------

# `st`'s effects for one state ("cc2", "dot1") on one actor.
static func _read(st, view: Node, state: String, actor: int, on_hero: bool, tex: int) -> Dictionary:
	var out := {"group": _is_group(state), "items": [], "again": false, "begin": [], "defs": {}, "more": {}, "streams": {}, "points": {}, "color": Vector3.ZERO}
	if state.begins_with("dot"):
		if _bar == 0:
			_bar = _picture_of(ClipSound._record(st, NAMEPLATE), "DamageOverTime")
		out["bar"] = _bar
	if _globals.is_empty():
		_globals = ClipSound._record(st, GLOBALS).get("ptContent", [{}])[0]
	var g := _globals
	var n := int(state.trim_prefix("cc").trim_prefix("dot"))
	if not _of_actor.has(actor):
		var points := {}
		# (a number below -1 is that of a model alone: worn_effects.gd)
		var app := int(st.actor_animations(actor).get("appearance", -1)) if actor >= -1 else -actor
		if app > 0:
			for h in st.model_info(app).get("hardpoints", []):
				points[int(h.hash)] = h
		var rec := ClipSound._record(st, actor) if actor > 0 else {}
		_of_actor[actor] = {"appearance": app, "looks": {}, "topology": int(rec.get("eTopology", -1)), "variant": int(rec.get("eVariantType", -1)), "points": points,
			"flash": float(rec.get("flHitFlashMultiplier", 1.0)), "flash_power": float(rec.get("flHitFlashPower", 1.0)), "hits": rec.ptEffectData[0] if rec.get("ptEffectData") is Array and not (rec.ptEffectData as Array).is_empty() and rec.ptEffectData[0] is Dictionary else {}}
	var topology: int = _of_actor[actor].topology
	var variant: int = _of_actor[actor].variant
	var told := state.left(6) if state.begins_with("open") else ""
	var opened := told == "opened"
	if state.begins_with("open"):
		state = "clip%d" % _opening(st, actor)
	var hits: Dictionary = g.get("ptDefaultHitEffectData", [{}])[0]
	var own: Dictionary = _of_actor[actor].hits
	var weapon := 0
	var blow := false
	if state.begins_with("hit"):
		weapon = HitLooks.weapon_of(state)
		blow = true
		state = "fx%d@0" % HitLooks.group_of(state, own, hits)
	var dot := HitLooks.of(HitLooks.DOTS, n, own, hits) if state.begins_with("dot") else 0
	var same := "%s:%d:%d:%s:%s:%d:%d:%s" % [state, topology, variant, on_hero, told, weapon, dot, blow]
	out["stays"] = told != ""
	if _groups.has(same):
		return _for_actor(st, view, _groups[same], actor, tex)
	var group := -1
	var element := -1 if _is_group(state) else n if state.begins_with("dot") else COLD if n in [States.CHILL, States.FREEZE] else -1
	if _is_group(state):
		var parts := state.trim_prefix("clip").trim_prefix("fx").split("@")
		if parts[0].begins_with("p"):      # a particle by itself: what a dirty foot leaves (step_looks.gd)
			out.items.append({"particle": int(parts[0].trim_prefix("p")), "t": 0.0, "chance": 1.0, "once": true, "seconds": 0.0, "scale": 1.0, "point": 0, "xf": Transform3D.IDENTITY, "number": 0})
		else:
			_events(st, int(parts[0]), 0.0, topology, on_hero, -HitLooks.DEEPER if blow else 0, int(parts[1]) if parts.size() > 1 else 0, Transform3D.IDENTITY, false, out.items, variant, weapon)
		if state.begins_with("clip"):
			out.items = (out.items as Array).filter(func(e): return not e.has("sound"))
		if opened:
			out.items = (out.items as Array).filter(func(e): return e.has("more") and e.more.kind in ["fade", "look"])
			for e in out.items:
				e.t = 0.0
				e.more.seconds = 0.0
	elif state.begins_with("dot"):
		group = dot
	else:
		group = _nth(g.get("arCrowdControlEffects", []), n)
	if group > 0:
		out.again = state.begins_with("dot") and float(ClipSound._record(st, group).get("flDuration", 0.0)) > 0.0
		_events(st, group, 0.0, topology, on_hero, 0, 0, Transform3D.IDENTITY, out.again, out.items, variant)
	if element >= 0:
		var first := []
		_events(st, HitLooks.of(HitLooks.DOTS_BEGIN, element, own, hits), 0.0, topology, on_hero, 0, 0, Transform3D.IDENTITY, false, first, variant)
		for e in first:
			if e.has("color") and e.color != Vector3.ZERO:
				out.color = e.color
		if state.begins_with("dot"):
			out.begin = first
	st.set_texture_max_size(tex)
	for e in (out.items as Array) + (out.begin as Array):
		if e.has("particle") and not out.defs.has(int(e.particle)):
			out.defs[int(e.particle)] = _particle(st, view, int(e.particle))
		if e.has("fog") and not e.has("fog_data"):      # docs/09 W12
			e["fog_data"] = FogVolumes.of_record(JSON.parse_string(st.record_json(int(e.fog))), float(e.scale))
		if e.has("sound") and not out.streams.has(int(e.sound)):
			var got: Array = AreaSound.read_shot(st, int(e.sound))
			if got[0] != null:
				out.streams[int(e.sound)] = got[0]
		if e.has("more") and e.more.kind != "look" and not out.more.has(MoreEffects.key(e.more)):
			out.more[MoreEffects.key(e.more)] = MoreEffects.read(st, e.more)
	_groups[same] = out
	return _for_actor(st, view, out, actor, tex)


# The effect group of the clip an actor is opened with, 0 without one.
static func _opening(st, actor: int) -> int:
	var clip := int((st.actor_animations(actor).get("animations", {}) as Dictionary).get("AnimKey_Opening", -1))
	for p in ClipSound._record(st, clip).get("ptPermutations", []) if clip > 0 else []:
		if p is Dictionary and ClipSound._sno(p.get("snoEffectGroup")) > 0:
			return ClipSound._sno(p.snoEffectGroup)
	return 0


# What is one actor's own of a kind: its hardpoints, and the looks the group gives it.
static func _for_actor(st, view: Node, kind: Dictionary, actor: int, tex: int) -> Dictionary:
	var of: Dictionary = _of_actor[actor]
	for e in kind.items:
		if e.has("more") and e.more.kind == "look" and not of.looks.has(int(e.more.id)):
			st.set_texture_max_size(tex)
			var look := MoreEffects.read(st, e.more, int(of.appearance))
			if look.has("glb") and view.has_method("_packed"):
				look["made"] = view._packed(look.glb)
			of.looks[int(e.more.id)] = look
	return kind.merged({"points": of.points, "looks": of.looks, "flash": of.flash, "flash_power": of.flash_power}, true)


# A particle's record as scenes.gd _emitter takes it, with what a state needs besides under "sys": whether it goes on, its
# length and end, its own curves. The system's curves are taken out of the emitter: _drive tells them each frame.
static func _particle(st, view: Node, sno: int, depth := 0) -> Dictionary:
	var d: Dictionary = st.particle(sno)
	if not d.has("id"):
		return {}
	if int(d.get("actor", -1)) > 0 and Rules.flag("effects.actor_particles", true):      # a model (depth: of a model's own effects)
		return ActorParticles.read(st, view, sno, _tex, depth)
	var x: Dictionary = view._particle_extra(d)
	if int(x.facing) == FULL_SCREEN or int(x.get("type", -1)) == CUTS_CLUTTER:
		return {}
	var rec := ClipSound._record(st, sno)
	var sys := {"loops": int(rec.get("dwFlags", 0)) & GOES_ON != 0, "seconds": maxf(0.05, float(rec.get("tSystemDuration", 1.0))),
		"out": maxf(0.05, float(rec.get("tOutroDuration", 0.25))), "scale": _curve(rec, "pathSystemScale"), "alpha": _curve(rec, "pathSystemAlpha"),
		"bright": {}, "life_bright": [], "most": int(rec.get("dwMaxSystems", 0))}
	var bright := _curve(rec, "pathParticleColorIntensity")
	if not bright.is_empty():
		if float(bright.from) > 0.001 or float(bright.to) < 0.999:
			sys.bright = bright
		else:
			sys.life_bright = bright.keys
	d["system_scale"] = 1.0
	d["intensity"] = 1.0
	x.system_alpha = 1.0
	x.brightness = 1.0
	if ["pathSystemCount", "pathSystemBurst", "pathSystemSpawnRate"].all(func(k): return _curve(rec, k).is_empty()):
		d["count"] = 1
	if _curve(rec, "pathParticleDuration").is_empty():
		d["lifetime"] = sys.seconds
	if (x.alpha as Array).size() < 2:      # one key: the same all its life
		var a: float = float(x.alpha[0][1]) if not (x.alpha as Array).is_empty() else 1.0
		x.alpha = [[0.0, a], [1.0, a]]
	d["sys"] = sys
	_picture(st, d)
	_noises(st, d)
	_tint(st, d)
	d["id"] = -sno - int(trial.get("id", 0)) * 1000000000                         # a material of its own: scenes.gd keeps them by this number
	return d


# A curve of a record: {keys: [[time, middle of its range]], from, to (the section it stays in)}, {} without keys.
static func _curve(rec: Dictionary, name: String) -> Dictionary:
	var p = rec.get(name)
	if p is Array:
		p = p[0] if not (p as Array).is_empty() else null
	if not (p is Dictionary):
		return {}
	p = p.get("tPathData", p)
	var keys := []
	for n in p.get("ptArrayNodes", []):
		var lo = n.get("tValueMin", 0.0)
		if (lo is float or lo is int) and float(n.get("tTime", 0.0)) <= 1.0:
			keys.append([float(n.get("tTime", 0.0)), (float(lo) + float(n.get("tValueMax", lo))) * 0.5])
	if keys.is_empty():
		return {}
	var h: Dictionary = p.get("tHeader") if p.get("tHeader") is Dictionary else {}
	return {"keys": keys, "from": float(h.get("tLoopPointStart", 0.0)), "to": float(h.get("tLoopPointEnd", 1.0))}


static func _key_at(keys: Array, u: float) -> float:
	if u <= float(keys[0][0]):
		return float(keys[0][1])
	for i in range(1, keys.size()):
		if u <= float(keys[i][0]):
			return lerpf(float(keys[i - 1][1]), float(keys[i][1]), (u - float(keys[i - 1][0])) / maxf(1e-5, float(keys[i][0]) - float(keys[i - 1][0])))
	return float(keys[-1][1])


# A system's curve `age` seconds after its beginning, 1 without one.
static func _now(c: Dictionary, sys: Dictionary, age: float) -> float:
	if c.is_empty():
		return 1.0
	var u: float = age / float(sys.seconds)
	if sys.loops and u > float(c.to):
		var section: float = float(c.to) - float(c.from)
		u = float(c.from) + fmod(u - float(c.from), section) if section > 0.01 else float(c.to)
	return _key_at(c.keys, clampf(u, 0.0, 1.0))


# The material's own colour and share of alpha over the picture: "Color Global Tint" (the feared sign's glow is a white picture,
# made olive by it), "Low EV Alpha" and "High EV Alpha". HYPOTHESIS, by the names: the alpha in the dark and in bright light.
# OURS: which of the two, the same at every hour (rule fight.state_exposure: 0 the dark's, 1 the bright's).
# Both the feared sign's glow (0.65, 0.72, 0.33) and the weakened's smoke (0.11, 0.14, 0.23) are blended, unlit pictures; the
# game's light on such ones is many times ours (scenes.gd PARTICLE_UNLIT), so a dark tint is not black there. OURS: a tint
# whose strongest colour is under fight.state_tint_least is raised to it, its hue kept.
const GLOBAL_TINT := 151905
const LOW_EV_ALPHA := 985328
const HIGH_EV_ALPHA := 985329
const ALPHA_BRIGHTNESS := 139177
static var trial := {}            # {id, plain, least}: for the pictures side by side (checks/fight_look.gd), {} in play
static func _tint(st, d: Dictionary) -> void:
	if trial.get("plain", false) or not (d.get("sprite") is Image):
		return
	var u = ClipSound._record(st, int(d.get("material", -1))).get("tUberMaterial")
	if not (u is Dictionary):
		return
	var by := Color.WHITE
	var ev := [1.0, 1.0]
	var shown := 1.0
	for rv in u.get("ptRunTimeMaterialValues", []):
		if not (rv is Dictionary):
			continue
		for v in rv.get("arMaterialVectorValues", []) + rv.get("arMaterialScalarValues", []):
			var tv = v.get("tValue") if v is Dictionary else null
			if not (tv is Dictionary):
				continue
			var x = tv.get("value")
			match ClipSound._sno(tv.get("snoMaterialValue")):
				GLOBAL_TINT:
					if x is Array and (x as Array).size() >= 3:
						by = Color(float(x[0]), float(x[1]), float(x[2]), float(x[3]) if (x as Array).size() > 3 else 1.0)
				LOW_EV_ALPHA:
					ev[0] = float(x)
				HIGH_EV_ALPHA:
					ev[1] = float(x)
				ALPHA_BRIGHTNESS:
					shown = clampf(float(x), 0.0, 1.0)
	var top := maxf(by.r, maxf(by.g, by.b))
	var least := float(trial.get("least", Rules.num("fight.state_tint_least", 0.7)))
	if top > 0.0 and top < least:
		by = Color(by.r * least / top, by.g * least / top, by.b * least / top, by.a)
	if _is_decal(d):
		by.a *= shown
	by.a *= lerpf(ev[0], ev[1], clampf(Rules.num("fight.state_exposure", 0.0), 0.0, 1.0))
	if by.is_equal_approx(Color.WHITE):
		return
	var img: Image = (d.sprite as Image).duplicate()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	var px := img.get_data()
	for i in px.size():
		px[i] = clampi(roundi(px[i] * by[i & 3]), 0, 255)
	d["sprite"] = Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, px)


# The pictures that st.particle() does not give (above, the material's).
static func _picture(st, d: Dictionary) -> void:
	var u = ClipSound._record(st, int(d.get("material", -1))).get("tUberMaterial")
	if not (u is Dictionary):
		return
	var tex := {}
	for t in u.get("ptMatTexList", []):
		if t is Dictionary and t.get("tMatTex") is Dictionary:
			tex[int(t.get("eShaderTex", -1))] = ClipSound._sno(t.tMatTex.get("snoTex"))
	var method := 0
	for rv in u.get("ptRunTimeMaterialValues", []):
		for v in rv.get("arMaterialScalarValues", []) if rv is Dictionary else []:
			var tv = v.get("tValue") if v is Dictionary else null
			if tv is Dictionary and ClipSound._sno(tv.get("snoMaterialValue")) == COLOR_METHOD:
				method = int(tv.get("value", 0))
	if GroundMark.is_mark(d.extra):
		var press := _press(st, tex)
		if not press.is_empty():
			d["press"] = press
			if not d.has("sprite"):      # (dirt a foot carries on, "..._residual": painted in the particle's colour, and it has no picture in slot 1)
				d["sprite"] = press.shape
				press["painted"] = true
	var mat = u.get("mat")
	d["order"] = int(mat.get("nSortPri", 0)) if mat is Dictionary else 0
	if not d.has("sprite"):
		var img := _rgba(st, int(tex.get(1, -1)))
		if img != null:
			d["sprite"] = img
		return
	if method == 2 or int(d.get("frames", 1)) < 2 or int(tex.get(11, -1)) <= 0 or _frames(st, int(tex[11])) != int(d.frames):
		return
	var paint := _rgba(st, int(tex[11]))
	if paint == null:
		return
	var mask: Image = d.sprite
	if paint.get_size() != mask.get_size():
		mask = mask.duplicate()
		mask.resize(paint.get_width(), paint.get_height())
	var px := paint.get_data()
	var a := mask.get_data()
	for i in range(3, px.size(), 4):
		px[i] = a[i]
	d["sprite"] = Image.create_from_data(paint.get_width(), paint.get_height(), false, Image.FORMAT_RGBA8, px)


# A mark pressed into the ground, not painted on it (footprints: "decal_AO_NormalOnly", "decal_particle_footStep_residual"):
# the material's normals (slot 3), its shape (12, else 14) and its shade (81), the first frame of each; {}: it is none.
static func _press(st, tex: Dictionary) -> Dictionary:
	if int(tex.get(1, -1)) > 0 or int(tex.get(3, -1)) <= 0:
		return {}
	var out := {}
	for k in [["normal", 3], ["shape", 12 if int(tex.get(12, -1)) > 0 else 14], ["shade", 81]]:
		var id := int(tex.get(k[1], -1))
		var img := _rgba(st, id)
		if img != null:
			var n := maxi(1, _frames(st, id))
			if n > 1:
				var f: Dictionary = ClipSound._record(st, id).ptFrame[0]
				var size := Vector2(img.get_size())
				img = img.get_region(Rect2i(Vector2i(size * Vector2(f.flU0, f.flV0)), Vector2i(size * Vector2(float(f.flU1) - float(f.flU0), float(f.flV1) - float(f.flV0)))))
			out[k[0]] = img
	return out if out.has("normal") and out.has("shape") else {}


# The noises in the alpha of a mark on the ground ("vfx_decal_..." shaders): without them the ring of a knight's heal (547291) is
# a plain white hoop, with them thin golden veins. From the material: the pictures of the slots 94 and 97 with their scales, and
# its values "Noise 1/2 - Alpha lerp to white", "Alpha Noise Multiplier", "Alpha Shape-Noise Multiplier". HYPOTHESIS, by those
# names (the shader is compiled): the alpha = shape x lerp(noise 1) x lerp(noise 2) x both multipliers; slot 94 is noise 1 and 97
# noise 2; a value the material does not give is 0 for a lerp, 1 for a multiplier; in a "polarUV" shader the noises run round the
# middle (U) and out from it (V). The gradient's colour goes by the result. NOT DRAWN: their motion, the dissolving, slots 98 and 105.
const NOISES := {94: "Noise 1 - Alpha lerp to white", 97: "Noise 2 - Alpha lerp to white"}
const NOISE_TIMES := ["Alpha Noise Multiplier", "Alpha Shape-Noise Multiplier"]
static func _noises(st, d: Dictionary) -> void:
	if not GroundMark.is_mark(d.extra) or not _is_decal(d) or not (d.get("sprite") is Image) or int(d.get("frames", 1)) > 1:
		return
	var u = ClipSound._record(st, int(d.get("material", -1))).get("tUberMaterial")
	if not (u is Dictionary):
		return
	var value := {}
	for rv in u.get("ptRunTimeMaterialValues", []):
		for v in rv.get("arMaterialScalarValues", []) if rv is Dictionary else []:
			var tv = v.get("tValue") if v is Dictionary else null
			if tv is Dictionary and tv.get("snoMaterialValue") is Dictionary:
				value[String(tv.snoMaterialValue.get("name", ""))] = float(tv.get("value", 0.0))
	var by := {}
	for t in u.get("ptMatTexList", []):
		if t is Dictionary and t.get("tMatTex") is Dictionary:
			by[int(t.get("eShaderTex", -1))] = t.tMatTex
	var layers := []
	for slot in NOISES:
		if not by.has(slot):
			continue
		var img := _rgba(st, ClipSound._sno(by[slot].get("snoTex")))
		if img == null:
			continue
		var anim = by[slot].get("ptTexAnim")
		var how: Dictionary = anim[0] if anim is Array and not (anim as Array).is_empty() and anim[0] is Dictionary else {}
		layers.append([img.get_data(), img.get_width(), img.get_height(), float(how.get("flUScale", 1.0)), float(how.get("flVScale", 1.0)), clampf(float(value.get(NOISES[slot], 0.0)), 0.0, 1.0)])
	if layers.is_empty():
		return
	var shape: Image = _rgba(st, ClipSound._sno((by.get(12, {}) as Dictionary).get("snoTex")))
	if shape == null:
		return
	var ramp: Image = _rgba(st, ClipSound._sno((by.get(11, {}) as Dictionary).get("snoTex"))) if float(value.get("zSwitch Decal Color Method SingleTextureOptions", 0.0)) == 2.0 else null
	var times := 1.0
	for n in NOISE_TIMES:
		times *= float(value.get(n, 1.0))
	var polar := String((d.extra as Dictionary).shader).contains("polaruv")
	# (all are reckoned at one size: 128 x 128 take the worker about a tenth of a second, once for each effect)
	var side := NOISE_SIDE
	shape.resize(side, side, Image.INTERPOLATE_BILINEAR)
	var mask := shape.get_data()
	var old: Image = (d.sprite as Image).duplicate()
	if old.is_compressed():
		old.decompress()
	old.convert(Image.FORMAT_RGBA8)
	old.resize(side, side, Image.INTERPOLATE_BILINEAR)
	var px := old.get_data()
	var row := ramp.get_data() if ramp != null else PackedByteArray()
	for y in side:
		for x in side:
			var i := (y * side + x) * 4
			var a := float(mask[i]) / 255.0 * times
			if mask[i] > 0:
				var at := Vector2((x + 0.5) / side, (y + 0.5) / side)
				if polar:
					var from := at * 2.0 - Vector2.ONE
					at = Vector2(from.angle() / TAU + 0.5, from.length())
				for l in layers:
					var lx := posmod(int(at.x * l[3] * l[1]), l[1])
					var ly := posmod(int(at.y * l[4] * l[2]), l[2])
					a *= lerpf(float(l[0][(ly * l[1] + lx) * 4]) / 255.0, 1.0, l[5])
			a = clampf(a, 0.0, 1.0)
			px[i + 3] = roundi(a * 255.0)
			if ramp != null:
				var rx := mini(int(a * ramp.get_width()), ramp.get_width() - 1)
				var r := ((ramp.get_height() / 2) * ramp.get_width() + rx) * 4
				px[i] = row[r]
				px[i + 1] = row[r + 1]
				px[i + 2] = row[r + 2]
	d["sprite"] = Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, px)


const NOISE_SIDE := 128        # ours: pixels
static func _frames(st, tex: int) -> int:
	var f = ClipSound._record(st, tex).get("ptFrame")
	return (f as Array).size() if f is Array else 0


static func _rgba(st, tex: int) -> Image:
	if tex <= 0:
		return null
	var t: Dictionary = st.texture_image(tex, 0)
	if not t.has("rgba"):
		return null
	return Image.create_from_data(int(t.width), int(t.height), false, Image.FORMAT_RGBA8, t.rgba)


# The first picture (an image handle) of a control so named in a dialog's record, -1 without one.
static func _picture_of(x, control: String) -> int:
	if x is Dictionary:
		if String(x.get("szName", "")) == control:
			for style in x.get("ptInlineStyle", []):
				var fields = style.get("hOptionalUIWindowStyleFields") if style is Dictionary else null
				var frame = fields.get("hImageFrame") if fields is Dictionary else null
				var handle = frame.get("value") if frame is Dictionary else null
				if handle is Dictionary and int(handle.get("hImageHandle", 0)) != 0:
					return int(handle.hImageHandle)
		x = (x as Dictionary).values()
	if x is Array:
		for y in x:
			if y is Dictionary or y is Array:
				var got := _picture_of(y, control)
				if got > 0:
					return got
	return -1


# The effect group of the n-th entry of a list of globals (an entry names it itself or as snoEffectGroup), -1 without one.
static func _nth(list, n: int) -> int:
	if not (list is Array) or n < 0 or n >= (list as Array).size() or not (list[n] is Dictionary):
		return -1
	return int(list[n].sno) if list[n].has("sno") else ClipSound._sno(list[n].get("snoEffectGroup"))


# The effects of a group that this body shows.
static func _mine(rec: Dictionary, topology: int, variant := -1, weapon := 0) -> Array:
	var all: Array = (rec.get("ptEffects", []) as Array).filter(func(f): return f is Dictionary and f.get("tMsgTriggeredEvents") is Dictionary)
	all = all.filter(func(f): return ["arWeaponItemTypes", "arMonsterArchetypes", "arActorVariantTypes"].all(func(k): return not (f.get(k) is Array) or (f.get(k) as Array).is_empty() \
			or (k == "arActorVariantTypes" and (f[k] as Array).any(func(x): return int(x) == variant))))
	if weapon > 0:      # (nEffectWeightMethod 18: the one for the weapon it was struck with, in place of that for all others)
		var struck: Array = (rec.get("ptEffects", []) as Array).filter(func(f): return f is Dictionary and f.get("tMsgTriggeredEvents") is Dictionary \
			and f.get("arWeaponItemTypes") is Array and (f.arWeaponItemTypes as Array).any(func(t): return ClipSound._sno(t) == weapon))
		if not struck.is_empty():
			all = struck if int(rec.get("nEffectWeightMethod", -1)) == 18 else all + struck
	var by_kind: Array = all.filter(func(f): return f.get("arTopology") is Array and not (f.arTopology as Array).is_empty())
	if not by_kind.is_empty():
		var hits: Array = by_kind.filter(func(f): return (f.arTopology as Array).any(func(x): return int(x) == topology))
		return all.filter(func(f): return not by_kind.has(f)) + (hits if not hits.is_empty() else [by_kind[0]])
	if int(rec.get("nEffectWeightMethod", -1)) == 7 and not all.is_empty():
		return [all[topology if topology >= 0 and topology < all.size() else 0]]
	return all


static func _events(st, group: int, t0: float, topology: int, on_hero: bool, depth: int, point: int, at: Transform3D, once: bool, out: Array, variant := -1, weapon := 0) -> void:
	if group <= 0 or depth > ClipSound.GROUP_DEPTH:
		return
	var rec := ClipSound._record(st, group)
	if String(rec.get("__type", "")) == "ParticleDefinition":      # (a thing's trail as it flies, ground_loot.gd)
		out.append({"t": t0, "chance": 1.0, "point": point, "xf": at, "scale": 1.0, "once": once, "number": 0, "seconds": 0.0, "particle": group})
		return
	# an actor in a group's place: what its own record puts on it as it is made (a heap of gold's glow)
	var again := EffectEnds.round_of(rec) if String(rec.get("__type", "")) != "ActorDefinition" else {}
	var parts := _mine(rec, topology, variant, weapon) if String(rec.get("__type", "")) != "ActorDefinition" else (rec.get("ptMsgTriggeredEvents", []) as Array).filter(
		func(m): return m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_MADE).map(func(m): return {"tMsgTriggeredEvents": {"ptTriggerEvent":
			(m.get("ptTriggerEvent", []) as Array).filter(func(e): return String(e.get("__type", "")) in ["TriggerEventAddObject", "TriggerEventAddEffectGroup"])}})
	for f in parts:
		for ev in f.tMsgTriggeredEvents.get("ptTriggerEvent", []):
			if not (ev is Dictionary):
				continue
			var c: Dictionary = ev.get("tConditions") if ev.get("tConditions") is Dictionary else {}
			var who := int(c.get("dwConditionFlags", 0)) & AUDIENCE
			if int(c.get("bMute", 0)) != 0 or (who != 0 and not (who & (ON_HERO if on_hero else ON_FOE))):
				continue
			var links = ev.get("tHardpointLinks")
			var here := int((links[0].get("tInfo", {}) as Dictionary).get("dwHash", 0)) if links is Array and not (links as Array).is_empty() and links[0] is Dictionary else 0
			var e := {"t": t0 + float(c.get("tDelay", 0.0)), "chance": float(c.get("flChance", 1.0)), "point": here if here != 0 else point,
				"xf": at * _transform(ev.get("transform")), "scale": float(ev.get("flScale", 1.0)), "once": once, "number": int(ev.get("dwID", 0)) if ev.get("dwID") != null else 0, "ends": EffectEnds.of(ev)}
			if not again.is_empty():
				e["round"] = again      # (the same one for all the group's: they go round together)
			var more := MoreEffects.of_event(ev)
			if not more.is_empty():
				if int(more.get("object", 0)) == 0 and (more.kind != "screen" or on_hero):
					e["more"] = more
					out.append(e)
				continue
			match String(ev.get("__type", "")):
				"TriggerEventAddEffectGroup":
					_events(st, ClipSound._sno(ev.get("snoEffectGroup")), float(e.t), topology, on_hero, depth + 1, int(e.point), e.xf, once, out, variant, weapon)
				"TriggerEventHitFlash", "TriggerEventHitFlashDuration":
					var rgb = ev.get("rgbaColorAdd")
					var times = ev.get("rgbaColorMul")
					var adds: bool = rgb is Array and (rgb as Array).size() >= 3 and float(ev.get("nHitFlashAddDuration", 0.0)) > 0.0
					if times is Array and (times as Array).size() >= 4 and float(ev.get("nHitFlashMulDuration", 0.0)) > 0.0 and int(times[3]) > 0 \
							and (int(times[0]) < 255 or int(times[1]) < 255 or int(times[2]) < 255):
						e["times"] = Vector3(float(times[0]), float(times[1]), float(times[2])) / 255.0
						e["times_by"] = float(times[3]) / 255.0
						e["times_seconds"] = float(ev.nHitFlashMulDuration)
						e["times_whole"] = int(ev.get("eHitFlashMulFresnel", 0)) == 0
						if not adds:
							rgb = [0, 0, 0]
					if adds or e.has("times"):
						e["color"] = Vector3(float(rgb[0]), float(rgb[1]), float(rgb[2])) / 255.0
						e["whole"] = int(ev.get("eHitFlashAddFresnel", 2)) == 0
						e["seconds"] = float(ev.get("nHitFlashAddDuration", 0.0)) if adds else 0.01
						e["strong"] = float(ev.get("flHitFlashIntensity", 1.0))
						e["peak"] = maxf(0.01, float(ev.get("flHitFlashIntensityDuration", 1.0)))
						e["curve"] = int(ev.get("eHitFlashCurve", 0))
						e["blow"] = int(ev.get("fIsCombatHitFlash", 0)) != 0
						out.append(e)
				# A light round the body's edges for as long as the effect lasts: a champion's is blue, an elite's yellow. How the
				# power and the slope shape it (full at the edge, falling by the slope, to the power) is a HYPOTHESIS.
				"TriggerEventConstantFlash":
					var tint = ev.get("rgbaColorAdd")
					if tint is Array and (tint as Array).size() >= 3 and int(ev.get("fEnable", 1)) != 0:
						e["rim"] = Vector3(float(tint[0]), float(tint[1]), float(tint[2])) / 255.0 * float(ev.get("flConstantFlashIntensity", 1.0))
						e["shape"] = Vector2(maxf(0.01, float(ev.get("flFresnelPower", 1.0))), float(ev.get("flFresnelSlope", 1.0)))
						out.append(e)
				"TriggerEventSpawnObject", "TriggerEventAddObject":
					var n = ev.get("snoname")
					if not (n is Dictionary) or int(n.get("sno", -1)) <= 0:
						continue
					e.once = once or ev.__type == "TriggerEventSpawnObject"
					var lasts = ev.get("tDuration", 0.0)
					e["seconds"] = float(lasts) if lasts is float or lasts is int else 0.0
					if int(n.get("group", -1)) == GROUP_SOUND and ev.__type == "TriggerEventSpawnObject":
						e["sound"] = int(n.sno)
						out.append(e)
					elif int(n.get("group", -1)) == GROUP_PARTICLE:
						e["particle"] = int(n.sno)
						out.append(e)
					elif int(n.get("group", -1)) == FogVolumes.GROUP:
						e["fog"] = int(n.sno)
						out.append(e)


static func _transform(t) -> Transform3D:
	if not (t is Dictionary):
		return Transform3D.IDENTITY
	var q: Dictionary = t.get("q") if t.get("q") is Dictionary else {}
	var w = t.get("wp")
	var turn := Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0)))
	return Transform3D(Basis(turn.normalized() if turn.length() > 0.01 else Quaternion.IDENTITY),
		Vector3(float(w[0]), float(w[1]), float(w[2])) if w is Array and (w as Array).size() >= 3 else Vector3.ZERO)


# ---- in play ------------------------------------------------------------------------------------------------------

# What the records say of `state` on `actor`, {} until the worker has read it.
func _kind(state: String, actor: int, on_hero: bool) -> Dictionary:
	var key := "%s:%d" % [state, actor]
	if _kinds.has(key):
		return _kinds[key]
	if not _wanted.any(func(w): return w[0] == key):
		_wanted.append([key, state, actor, on_hero])
	return {}


## What may come soon: read when nothing else waits, so that the first blow shows it at once.
func expect(states: Array, actor: int, on_hero: bool) -> void:
	for s in states:
		var key := "%s:%d" % [s, actor]
		if actor > 0 and not _kinds.has(key) and not _later.any(func(w): return w[0] == key):
			_later.append([key, s, actor, on_hero])


## What an entry of a power's "lays" (stats.gd _lays_of) will be seen as.
static func seen_of(l: Dictionary) -> Array:
	if l.has("dot"):
		return ["dot%d" % int(l.get("damage_type", l.dot))]
	if not l.has("cc"):
		return []
	return ["cc%d" % int(l.cc)] + (["cc%d" % States.FREEZE] if int(l.cc) == States.CHILL else [])


# The sprite's material, made before it is needed. A sign (above) is drawn over the body.
static func _material(view: Node, d: Dictionary) -> void:
	if not d.has("sprite"):
		return
	var m: StandardMaterial3D = view._sprite_material(d)
	m.render_priority = clampi(int(d.get("order", 0)), -100, 100)
	var sh := String((d.extra as Dictionary).shader)
	m.no_depth_test = sh.contains("3dui") or sh.begins_with("ui_")
	if _lies(d):
		m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED      # (this material is the state's alone: its number is below 0)


static func _is_decal(d: Dictionary) -> bool:
	return String((d.get("extra", {}) as Dictionary).get("shader", "")).to_lower().contains("decal")


# A flipbook plays on cards turned to the camera only (the engine's), so such a picture keeps to them.
static func _lies(d: Dictionary) -> bool:
	return (int((d.extra as Dictionary).facing) == LIES or GroundMark.is_mark(d.extra)) and int(d.get("frames", 1)) < 2 and Rules.flag("fight.state_flat", true)


## A turn of the worker for what waits: from combat.gd meet_waiting at the end of each of its jobs, before the world's next
## one, and each frame (_read_next).
func read_next(p_ambient) -> void:
	ambient = p_ambient
	var view := _view()
	var game := _game()
	if (_wanted.is_empty() and _later.is_empty()) or _reading or game == null or view == null or not Rules.flag("fight.state_looks", true) or game.busy:
		return
	var all := _wanted + _later
	var st = ambient.storage
	var tex: int = game.scene_texture_size() if int(view.tex_max) < 0 else int(view.tex_max)
	_reading = true
	_tex = tex
	ActorParticles.game = game
	var runs: bool = game.run(func():
			var until := Time.get_ticks_msec() + READ_MS
			var got := []
			for w in all:
				if not got.is_empty() and Time.get_ticks_msec() > until:
					break
				var t := Time.get_ticks_msec()
				got.append([w, _read(st, view, w[1], w[2], w[3], tex), Time.get_ticks_msec() - t])
			return got,
		func(got):
			_reading = false
			for g in got if got is Array else []:
				_take(g[0], g[1], g[2]))
	if not runs:
		_reading = false


## Whether some state's looks are still to be read.
func waits() -> bool:
	return not (_wanted.is_empty() and _later.is_empty()) and _view() != null and Rules.flag("fight.state_looks", true)


func _take(w: Array, r, ms: int) -> void:
	for l in [_wanted, _later]:
		for o in l.duplicate():
			if o[0] == w[0]:
				l.erase(o)
	_kinds[w[0]] = r if r is Dictionary else {"items": [], "begin": [], "again": false, "defs": {}, "streams": {}, "points": {}, "color": Vector3.ZERO}
	var k: Dictionary = _kinds[w[0]]
	_to_warm.append_array((k.defs as Dictionary).values())
	if k.has("bar"):
		bar_picture = int(k.bar)
	print("states: %s of %d read in %d ms: %d effects%s, %d at the beginning, colour %s" % [w[1], w[2], ms,
		(k.items as Array).size(), " at each fall" if k.again else "", (k.begin as Array).size(), k.color])


func _read_next() -> void:
	var view := _view()
	if not _to_warm.is_empty() and view != null:
		_material(view, _to_warm.pop_back())
	read_next(ambient)


## Each frame: every body with states shows them, one whose states ended lets them go. `bodies`: [[on, node, actor, whether the hero, radius]].
func tick(p_ambient, bodies: Array, dt: float) -> void:
	ambient = p_ambient
	if not Rules.flag("fight.state_looks", true) or _view() == null:
		return
	_read_next()
	var left := Rules.whole("fight.state_looks_most", 12)
	var now := {}
	for b in bodies:
		var on: Dictionary = b[0]
		if on.get("dead", false) and is_instance_valid(b[1]) and _bodies.has((b[1] as Node).get_instance_id()):
			_bodies[(b[1] as Node).get_instance_id()]["dead"] = true
		if not (on.has("states") or on.has("shows")) or not is_instance_valid(b[1]) or on.get("dead", false) or left <= 0:
			continue
		left -= 1
		var id: int = (b[1] as Node).get_instance_id()
		now[id] = true
		if not _bodies.has(id):
			_bodies[id] = {"node": b[1], "actor": int(_view().play_actor) if b[3] else b[2], "hero": b[3], "radius": float(b[4]), "on": {}, "flash": [], "mat": null, "skel": null}
			var skels: Array = (b[1] as Node).find_children("*", "Skeleton3D", true, false)
			if not skels.is_empty():
				_bodies[id].skel = skels[0]
		_bodies[id]["shows"] = on.get("shows", {})
		_show(_bodies[id], seen(on))
	for id in _bodies:
		for s in _bodies[id].on:
			var held: Array = _bodies[id].on[s]      # (the same list: an effect that begins later finds it, _begin)
			for i in range(held.size() - 1, -1, -1):
				if not is_instance_valid(held[i].em):
					held.remove_at(i)
	for id in _bodies.keys():
		var body: Dictionary = _bodies[id]
		if not is_instance_valid(body.node):
			for s in body.on:
				_over(body, body.on[s], "gone")
			_bodies.erase(id)
			continue
		if not now.has(id):
			_show(body, {})
		_color(body, dt)
		if body.has("left"):
			body.left = (body.left as Array).filter(func(h): return is_instance_valid(h.em))
			for h in body.left:
				_follow(body, h)
				_drive(h, dt)
		if not now.has(id) and (body.flash as Array).is_empty() and (body.get("shade", []) as Array).is_empty() and (body.get("left", []) as Array).is_empty():
			_wear(body, null)
			_bodies.erase(id)
			continue
		for s in body.on:
			for h in body.on[s]:
				_follow(body, h)
				_drive(h, dt)


# The states the body has now against those it shows.
func _show(body: Dictionary, states: Dictionary) -> void:
	for s in body.on.keys():
		if not states.has(s):
			_over(body, body.on[s], "dead" if body.get("dead", false) else "clip" if String(s).begins_with("clip") else "")
			body.on.erase(s)
	for s in states:
		if body.on.has(s):
			continue
		var k := _kind(s, int(body.actor), bool(body.hero))
		if k.is_empty():
			continue
		var shown = (body.get("shows", {}) as Dictionary).get(s)
		if shown is Dictionary and shown.has("flash"):      # a blow's (hit_looks.gd)
			k = k.merged({"blow": shown})
		body.on[s] = []
		for e in k.begin:
			_begin(body, k, e, body.on[s])
		if not k.again:
			for e in k.items:
				_begin(body, k, e, body.on[s])
			for r in rounds(k.items):
				_again(body, k, r, body.on[s])


## The turns a state's groups go round by (effect_ends.gd).
static func rounds(items: Array) -> Array:
	var out := []
	for e in items:
		if e.has("round") and not out.any(func(r): return is_same(r, e.round)):
			out.append(e.round)
	return out


# Each turn the group's effects begin anew, as long as the state lasts.
func _again(body: Dictionary, k: Dictionary, r: Dictionary, holders: Array) -> void:
	ambient.get_tree().create_timer(maxf(0.05, float(r.long) + randf_range(float(r.least), float(r.most)))).timeout.connect(func():
		if not is_instance_valid(ambient) or not is_instance_valid(body.node) or not (body.on as Dictionary).values().any(func(l): return is_same(l, holders)):
			return
		for e in k.items:
			if e.has("round") and is_same(e.round, r):
				_begin(body, k, e, holders)
		_again(body, k, r, holders))


# What a state began, when it is over (`why`: "dead", "clip", "gone", "" for the state alone), as each thing's tCleanup has it.
# OURS: one that would play on for ever goes out all the same, and the trails, ropes and the like (more_effects.gd) as they always do.
func _over(body: Dictionary, holders: Array, why: String) -> void:
	if why != "" and Rules.flag("effects.ends_by_files", true):
		for h in holders.duplicate():
			if not is_instance_valid(h.em) or not h.has("ends") or (h.ends as Dictionary).is_empty():
				continue
			var how := int(h.ends.get(why, EffectEnds.OUT))
			if how == EffectEnds.CUT:
				h.em.queue_free()
				holders.erase(h)
			elif how == EffectEnds.KEEP and h.get("finite", false):
				(body.get_or_add("left", []) as Array).append(h)
				holders.erase(h)
	_let_go(holders)


## The damage over time still to come (hud.gd).
func owed(on: Dictionary) -> float:
	return States.owed(on)


## Damage over time of `element` fell on the body.
func fell(node, element: int) -> void:
	if not (node is Node) or not is_instance_valid(node) or not _bodies.has((node as Node).get_instance_id()):
		return
	var body: Dictionary = _bodies[(node as Node).get_instance_id()]
	var s := "dot%d" % element
	if body.on.has(s) and _kinds.get("%s:%d" % [s, int(body.actor)], {}).get("again", false):
		var k: Dictionary = _kinds["%s:%d" % [s, int(body.actor)]]
		for e in k.items:
			_begin(body, k, e, body.on[s])


func _begin(body: Dictionary, k: Dictionary, e: Dictionary, holders: Array) -> void:
	if randf() > float(e.chance):
		return
	if float(e.t) > 0.0:
		var later := e.duplicate()
		later.t = 0.0
		ambient.get_tree().create_timer(float(e.t)).timeout.connect(func():
			# what lasts as long as the state, or belongs to a clip, does not begin once that is over
			var over: bool = not (body.on as Dictionary).values().any(func(l): return is_same(l, holders))
			if is_instance_valid(ambient) and is_instance_valid(body.node) and not (over and not k.get("stays", false) and (k.get("group", false) or (e.has("particle") and not e.once))):
				_begin(body, k, later, holders))
		return
	var view := _view()
	if e.has("color"):
		if e.get("blow", false) and (float(k.get("flash", 1.0)) != 1.0 or k.has("blow")):
			var long: float = k.blow.flash if k.has("blow") else 1.0
			if long <= 0.0:
				return
			e = e.merged({"strong": float(e.strong) * float(k.flash), "seconds": float(e.seconds) * long}, true)
			if e.has("times"):
				e.merge({"times_by": clampf(float(e.times_by) * float(k.flash), 0.0, 1.0), "times_seconds": float(e.times_seconds) * long}, true)
		if e.has("times"):
			(body.get_or_add("shade", []) as Array).append({"color": e.times, "by": float(e.times_by), "left": float(e.times_seconds), "whole": float(e.times_seconds), "curve": int(e.curve), "all": e.times_whole})
		(body.flash as Array).append({"all": e.get("whole", false), "color": e.color, "left": float(e.seconds), "whole": float(e.seconds), "strong": float(e.strong), "peak": float(e.peak), "curve": int(e.curve)})
	elif e.has("sound"):
		if view.area_sound != null and is_instance_valid(view.area_sound):
			view.area_sound.take_streams(k.streams)
		if view.clip_sound != null and is_instance_valid(view.clip_sound) and not view.clip_sound.muted:
			view.clip_sound._play(int(e.sound), _place(body, {}).origin, "a state on %d" % int(body.actor))
	elif e.has("more") and e.more.kind == "end":
		_end(holders, int(e.more.id), e.more.at_once)
	elif e.has("more"):
		_begin_more(body, k, e, holders)
	elif e.has("fog"):
		var fog: Node3D = FogVolumes.make(e.fog_data) if not (e.get("fog_data", {}) as Dictionary).is_empty() else null
		if fog == null:
			return
		var point: Dictionary = k.points.get(int(e.point), {})
		fog.follow = func(): return _place(body, point) * (e.xf as Transform3D) if is_instance_valid(ambient) and is_instance_valid(body.node) else null
		fog.left = float(e.seconds) if float(e.seconds) > 0.0 else INF
		ambient.add_child(fog)
		holders.append({"em": fog, "more": true, "number": int(e.number)})
	elif e.has("particle"):
		var d: Dictionary = k.defs.get(int(e.particle), {})
		if d.is_empty():
			return
		if k.has("blow") and not _room_for(int(e.particle), int((d.get("sys", {}) as Dictionary).get("most", 0))):
			return
		if d.has("model"):
			_begin_model(body, k, e, d, holders)
			return
		_material(view, d)
		view.particle_defs[-int(e.particle)] = d      # below 0: the same record as others show it stays as it is
		var em: CPUParticles3D = view._emitter({"particle": -int(e.particle), "position": Vector3.ZERO, "rotation": (_struck_way(k) * (e.xf as Transform3D).basis).get_rotation_quaternion(), "scale": float(e.scale) * maxf(0.01, (body.node as Node3D).scale.x), "burst": true})
		if em == null:
			return
		em.preprocess = 0.0
		if String(d.get("emitter", "")) == "EmitterSubObjectData":
			em.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			em.emission_sphere_radius = maxf(0.1, float(body.radius))
		var h := {"em": em, "point": k.points.get(int(e.point), {}), "at": (e.xf as Transform3D).origin, "sys": d.sys, "age": 0.0, "least": em.scale_amount_min, "most": em.scale_amount_max}
		if k.has("blow"):
			h["struck"] = _struck_way(k)
		if HitLooks.is_there(int(e.point), k.has("blow")):
			h.point = {} if GroundMark.is_mark(d.extra) else HitLooks.struck_at(k.points)
		if k.has("blow"):
			(_made.get_or_add(int(e.particle), []) as Array).append(em)
		if _lies(d):
			if (body.node as Node).has_meta("turns_marks"):      # (a footprint goes the way the foot does)
				em.basis = (body.node as Node3D).basis.orthonormalized() * em.basis
			h.at += Vector3(0, 0, LIFT)
			em.local_coords = true      # the picture turns with its emitter
			h["spin"] = float((d.extra as Dictionary).spin)
			if float(h.spin) != 0.0:
				em.rotate_object_local(Vector3(0, 0, 1), randf() * TAU)
		if not (d.sys.life_bright as Array).is_empty():
			em.color_ramp = _brighten(em.color_ramp, d.sys.life_bright)
		_follow(body, h)
		_drive(h, 0.0)
		ambient.add_child(em)
		if e.once or not d.sys.loops:
			em.one_shot = true
			if float(d.get("spawn_rate", 0.0)) <= 0.0:
				em.explosiveness = 1.0
			em.finished.connect(em.queue_free)
			em.restart()
		elif float(e.seconds) > 0.0:
			ambient.get_tree().create_timer(float(e.seconds)).timeout.connect(func(): _let_go([h]))
		h["number"] = int(e.number)
		h["ends"] = e.get("ends", {})
		h["finite"] = e.once or not d.sys.loops or float(e.seconds) > 0.0
		holders.append(h)


# A particle that is a model: it turns with the body, as a missile's does.
func _begin_model(body: Dictionary, k: Dictionary, e: Dictionary, d: Dictionary, holders: Array) -> void:
	var point: Dictionary = k.points.get(int(e.point), {})
	var struck: bool = k.has("blow")
	if HitLooks.is_there(int(e.point), struck):
		point = HitLooks.struck_at(k.points)
	var place := func(): return (Transform3D(_struck_way(k), _place(body, point).origin) if struck else _place(body, point)) * (e.xf as Transform3D) if is_instance_valid(ambient) and is_instance_valid(body.node) else null
	var by: float = float(e.scale) * maxf(0.01, (body.node as Node3D).scale.x)
	var made := ActorParticles.begin(ambient, d, place, by, e.once, float(e.seconds), ActorParticles.floor_of(_view()))
	if made != null:
		holders.append({"em": made, "more": true, "number": int(e.number)})


# What more_effects.gd plays of it.
func _begin_more(body: Dictionary, k: Dictionary, e: Dictionary, holders: Array) -> void:
	var m: Dictionary = e.more
	var arms := {}      # hardpoint -> the weapon that has it, looked for once
	var place := func(hash: int):
		if not is_instance_valid(ambient) or not is_instance_valid(body.node):
			return null
		if hash == 0 or k.points.has(hash):
			return _place(body, k.points.get(hash, {}))
		if not arms.has(hash):
			arms[hash] = MoreEffects.weapon_place(body.node, hash)
		var arm: Array = arms[hash]
		return ambient.global_transform.affine_inverse() * (arm[0] as Node3D).global_transform * (arm[1] as Transform3D) if not arm.is_empty() and is_instance_valid(arm[0]) and (arm[0] as Node3D).is_inside_tree() else null
	var d: Dictionary = k.get("looks", {}).get(int(m.id), {}) if m.kind == "look" else k.get("more", {}).get(MoreEffects.key(m), {})
	var look: Node = ambient._made_of(d.get("made"), d.glb) if d.has("glb") and ambient.has_method("_made_of") else null
	if m.kind == "light" and e.once:
		m = m.merged({"once": true})
	if m.kind == "fade" and k.get("group", false) and not k.get("stays", false):
		m = m.merged({"back": Rules.flag("effects.fades_end", true)})
	var made = MoreEffects.begin(ambient, d, m, place, int(e.point), e.xf, Callable(), maxf(0.01, (body.node as Node3D).scale.x) * float(e.scale), Callable(), Callable(), body.node, look)
	# (a look without an end of its own, and an opened thing's fade, stay when the clip is over)
	if made != null and not (m.kind == "look" and float(m.seconds) <= 0.0) and not (m.kind == "fade" and not m.has("back")):
		holders.append({"em": made, "more": true, "number": int(e.number)})


# The system's curves at its present age.
static func _drive(h: Dictionary, dt: float) -> void:
	if not is_instance_valid(h.em) or h.has("going") or h.has("more"):
		return
	h.age += dt
	var em: CPUParticles3D = h.em
	var size := _now(h.sys.scale, h.sys, h.age)
	em.scale_amount_min = float(h.least) * size
	em.scale_amount_max = float(h.most) * size
	var b := clampf(_now(h.sys.bright, h.sys, h.age), 0.0, BRIGHT_MOST)
	em.color = Color(b, b, b, clampf(_now(h.sys.alpha, h.sys, h.age), 0.0, 1.0))
	if float(h.get("spin", 0.0)) != 0.0:
		em.rotate_object_local(Vector3(0, 0, 1), float(h.spin) * dt)


# The colour over a particle's life with its intensity over the same life.
static func _brighten(ramp: Gradient, keys: Array) -> Gradient:
	var times := {0.0: true, 1.0: true}
	for t in ramp.offsets:
		times[clampf(t, 0.0, 1.0)] = true
	for k in keys:
		times[clampf(float(k[0]), 0.0, 1.0)] = true
	var at := times.keys()
	at.sort()
	var colors := PackedColorArray()
	for t in at:
		var b := clampf(_key_at(keys, t), 0.0, BRIGHT_MOST)
		var c := ramp.sample(t)
		colors.append(Color(c.r * b, c.g * b, c.b * b, c.a))
	var out := Gradient.new()
	out.offsets = PackedFloat32Array(at)
	out.colors = colors
	return out


# The particles stay by the body's hardpoint (the body's own place without one).
func _follow(body: Dictionary, h: Dictionary) -> void:
	if not is_instance_valid(h.em) or h.has("more"):
		return
	(h.em as CPUParticles3D).position = _place(body, h.point).origin + (h.struck as Basis) * (h.at as Vector3) * (body.node as Node3D).scale.x if h.has("struck") else _place(body, h.point) * (h.at as Vector3)


# The way the blow went (hit_looks.gd): X along it; as it is for what no blow shows.
static func _struck_way(k: Dictionary) -> Basis:
	return Basis(Vector3(0, 0, 1), float((k.get("blow", {}) as Dictionary).get("along", 0.0)))


# Whether one more system of a particle may begin (ParticleDefinition.dwMaxSystems, 0: as many as come): asked for what blows show.
var _made := {}      # particle -> those begun by blows
func _room_for(particle: int, most: int) -> bool:
	var live: Array = (_made.get(particle, []) as Array).filter(func(em): return is_instance_valid(em) and not (em as Node).is_queued_for_deletion())
	_made[particle] = live
	return most <= 0 or live.size() < most


# Where a hardpoint (k.points; {}: the body itself) of the body is, in ambient's frame.
func _place(body: Dictionary, point: Dictionary) -> Transform3D:
	var place: Transform3D = (body.node as Node3D).transform
	if (body.node as Node3D).get_parent() != ambient and ambient.is_inside_tree() and (body.node as Node3D).is_inside_tree():
		place = ambient.global_transform.affine_inverse() * (body.node as Node3D).global_transform      # (a part, a thing in a hand)
	var skel = body.skel
	if not point.is_empty() and String(point.bone) == "":
		return place * Transform3D(Basis(point.rotation), point.position)
	if not point.is_empty() and skel is Skeleton3D and is_instance_valid(skel) and ambient.is_inside_tree() and (skel as Skeleton3D).is_inside_tree():
		var bone: int = (skel as Skeleton3D).find_bone(String(point.bone))
		if bone >= 0:
			place = ambient.global_transform.affine_inverse() * (skel as Skeleton3D).global_transform * (skel as Skeleton3D).get_bone_global_pose(bone) \
				* (skel as Skeleton3D).get_bone_global_rest(bone).affine_inverse() * Transform3D(Basis(point.rotation), point.position)
	return place


# The effects begun under a number end (TriggerEventDeleteObject at once, ..OutroObject by their own outro); 0 names none.
static func _end(holders: Array, number: int, at_once: bool) -> void:
	var those := holders.filter(func(h): return number != 0 and int(h.get("number", 0)) == number and is_instance_valid(h.em))
	if at_once:
		for h in those:
			h.em.queue_free()
	else:
		_let_go(those)


# The effect goes out within its tOutroDuration.
static func _let_go(holders: Array) -> void:
	for h in holders:
		if not is_instance_valid(h.em) or (h.em as Node).is_queued_for_deletion():
			continue
		if h.has("more"):
			h.em.let_go()
			continue
		var em: CPUParticles3D = h.em
		h["going"] = true
		if em.is_inside_tree():
			var out := em.create_tween()
			out.tween_property(em, "color:a", 0.0, float(h.sys.out))
			out.tween_callback(em.queue_free)
		else:
			em.queue_free()
	holders.clear()


# The body's glow: the flashes as they fade and the standing colour of its states.
func _color(body: Dictionary, dt: float) -> void:
	var glow := Vector3.ZERO
	var even := Vector3.ZERO
	var rim := Vector3.ZERO
	var shape := Vector2.ONE
	for f in (body.flash as Array).duplicate():
		f.left -= dt
		if float(f.left) <= 0.0:
			body.flash.erase(f)
		else:
			var part: float = 1.0 - float(f.left) / float(f.whole)
			var all: bool = f.get("all", false)
			var much: Vector3 = (f.color as Vector3) * lerpf(float(f.strong), 1.0, clampf(part / float(f.peak), 0.0, 1.0)) * pow(1.0 - part, 1.0 + int(f.curve)) * Rules.num("fight.flash_strength", 0.3)
			glow += Vector3.ZERO if all else much
			even += much * Rules.num("fight.flash_even", 0.5) if all else Vector3.ZERO
	var shade := Vector3.ONE
	var shade_all := 1.0
	for f in (body.get("shade", []) as Array).duplicate():
		f.left -= dt
		if float(f.left) <= 0.0:
			body.shade.erase(f)
		elif Rules.flag("fight.flash_shade", true):
			shade *= Vector3.ONE.lerp(f.color, float(f.by) * pow(float(f.left) / float(f.whole), 1.0 + int(f.curve)))
			shade_all = 1.0 if f.all else 0.0
	for s in body.on:
		var k: Dictionary = _kinds.get("%s:%d" % [s, int(body.actor)], {})
		glow += (k.get("color", Vector3.ZERO) as Vector3) * (Rules.num("fight.frozen_tint", 0.3) if s == "cc%d" % States.FREEZE else Rules.num("fight.state_tint", 0.0))
		for e in k.get("items", []):
			if e.has("rim"):
				rim += (e.rim as Vector3) * Rules.num("fight.flash_strength", 0.3)
				shape = e.shape
	if body.mat == null:
		if glow == Vector3.ZERO and rim == Vector3.ZERO and even == Vector3.ZERO and shade == Vector3.ONE:
			return
		if _shader == null:
			_shader = Shader.new()
			_shader.code = SHADER
		body.mat = ShaderMaterial.new()
		body.mat.shader = _shader
		for s in body.on:
			var said: Dictionary = _kinds.get("%s:%d" % [s, int(body.actor)], {})
			if float(said.get("flash_power", 0.0)) > 0.0 and Rules.flag("fight.flash_power", true):
				body.mat.set_shader_parameter("power", float(said.flash_power))
		_wear(body, body.mat)
	# (the multiplying pass hangs on the other, there only while there is something to multiply)
	if shade != Vector3.ONE:
		if body.mat.next_pass == null:
			if _shade_shader == null:
				_shade_shader = Shader.new()
				_shade_shader.code = SHADE
			body.mat.next_pass = ShaderMaterial.new()
			body.mat.next_pass.shader = _shade_shader
		body.mat.next_pass.set_shader_parameter("shade", shade)
		body.mat.next_pass.set_shader_parameter("whole", shade_all)
	elif body.mat.next_pass != null:
		body.mat.next_pass = null
	body.mat.set_shader_parameter("even", even)
	body.mat.set_shader_parameter("glow", glow)
	body.mat.set_shader_parameter("rim", rim)
	body.mat.set_shader_parameter("rim_shape", shape)


static func _wear(body: Dictionary, mat) -> void:
	if body.mat == null:
		return
	for m in (body.node as Node).find_children("*", "MeshInstance3D", true, false):
		if mat != null and (m as MeshInstance3D).material_overlay == null or mat == null and (m as MeshInstance3D).material_overlay == body.mat:
			(m as MeshInstance3D).material_overlay = mat


func clear() -> void:
	for id in _bodies:
		for s in _bodies[id].on:
			_let_go(_bodies[id].on[s])
		if is_instance_valid(_bodies[id].node):
			_wear(_bodies[id], null)
	_bodies.clear()
	_made.clear()
