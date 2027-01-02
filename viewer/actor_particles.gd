# Particles that are models: a missile's body, a ring, a whirlwind, a swipe, a splinter of stone. One node of this script is one
# system at play; read() is the worker's, begin() the main thread's. state_looks.gd plays them in fights, states, steps and bodies,
# Place stands for one of the world's own effects (scenes.gd) until it is near.
# From ParticleDefinition (group 27; of 47126 read 8874 name an actor):
#   eType 1: a model (8588 of 8594); 3: a piece of debris that falls (232 of 232: "flMass", "snoPhysics"); 8: a simulation kept in a
#     file of its own (snoHoudini, 51 with an actor), NOT DRAWN: its tracks are not read;
#   snoActor: its appearance, its AnimKey_Neutral clip, what it has put on it as it is made (message 1000); tLookLink: the look;
#   dwFlags bit 0: the system goes on; bit 8: its particles go with the emitter, else they stay where they were born (HYPOTHESIS: all 123
#     bodies of missiles that last as long as the missile have it, 1 in 100 pieces of debris has);
#   nFacing 2: along its motion (+X forward); 8: on the whole screen, not drawn; all others: the emitter's own axes. 1 and 7 (6506
#     records) are so by the models themselves: missiles lie along +X, their tails toward -X, whirlwinds and pillars stand along +Z.
#     HYPOTHESIS for the rest (0, for pictures "to the camera", 13, 3, 12, 19 and a few more);
#   tSystemDuration, tOutroDuration, tPrepumpDuration; path...: the curves named in CURVES, those of a system over its time, those of a
#     particle over its life; pathInitial... and the emitter's shape: as it is born.
# HYPOTHESIS: no count, burst and rate, or all of them nought (72 records: energy round a body, a portal's parts): one body. No pathParticleDuration: it lives as long as the system. A burst of a system that goes
#   on comes again with the system's time. unk_b92bb9a: how far it is stretched along its own three axes. pathParticleAlphaAux and
#   pathSystemAlphaAux: a second share of alpha, the lesser counts (1430 have a fading one and no other alpha at all).
#   pathInitialSourceRelativeSpread: half the angle of a cone. An axis of no length turns nothing.
# Materials: as the world's (igc_materials.gd); a "weaponTrail" one: swipes.gd, which is told of each body's age, life, second
#   alpha (pathParticleAlphaAux: it dissolves it) and pathParticleDistortionFactor; one that only bends or blurs what
#   is behind it ("distortion", "blur") is NOT DRAWN.
# OURS (rules effects.actor_particles...): the most bodies of a system and of all, how near a standing one must be; a piece of debris whose record has
#   no pathMotionWorldAcc falls at 9.81 m/s2 times its physics' flGravityMultiplier, on a flat floor, as one stiff body.
# NOT READ: dwShaderMapOverride (none in 99 of 100), the attractor, the vector field, the noise, the wind, pathCameraOffset,
#   pathSystemSpeed... (one whose bodies come by its speed alone stays empty), snoSpawnOnCollision, unk_68b6b45, unk_a8c5217, the sounds of a particle's actor.
extends Node3D

const Rules = preload("res://viewer/rules.gd")
const Curves = preload("res://viewer/effect_curves.gd")
const Swipes = preload("res://viewer/swipes.gd")
const IgcMat = preload("res://viewer/igc_materials.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const MODEL := 1                 # eType
const DEBRIS := 3
const FULL_SCREEN := 8           # nFacing
const ALONG := 2
const GOES_ON := 1               # dwFlags
const RIDES := 1 << 8
const DEPTH := 3                 # a model's own effects may be models again
const FALL := 9.81
const BRIGHT_MOST := 1.5         # as state_looks.gd
const SYSTEM := ["pathSystemCount", "pathSystemBurst", "pathSystemSpawnRate", "pathSystemScale", "pathSystemAlpha", "pathSystemAlphaAux", "pathSystemSpeedSpawnRate"]
const BIRTH := ["pathParticleDuration", "pathInitialScale", "pathInitialSourceRelativeVelocity", "pathInitialSourceRelativeSpread",
	"pathInitialWorldRelativeVelocity", "pathInitialAngularVelocity"]
const MOVES := ["pathMotionRelativeCartesianVel", "pathMotionRelativeCartesianAcc", "pathMotionWorldVel", "pathMotionWorldAcc", "pathMotionCylinderRadialVel",
	"pathMotionCylinderAngleVel", "pathMotionSphereRadialVel", "pathOrientationVelocity", "pathOrientationVelocity2", "pathAngularVelocity"]
const CURVES := SYSTEM + BIRTH + MOVES + ["pathMotionRelativeCartesianPos", "pathMotionWorldPos", "pathMotionCylinderAxis", "pathMotionCylinderRadialPos",
	"pathMotionSphereRadialPos", "pathOrientationAxis", "pathOrientationAxis2", "pathOrientationPosition", "pathOrientationPosition2", "pathAngularPosition",
	"pathParticleScale", "unk_b92bb9a", "pathParticleAlpha", "pathParticleAlphaAux", "pathParticleColor", "pathParticleColorIntensity", "pathParticleDistortionFactor"]
const NOUGHT := MOVES + ["pathInitialSourceRelativeVelocity", "pathInitialSourceRelativeSpread", "pathInitialWorldRelativeVelocity", "pathInitialAngularVelocity",
	"pathMotionRelativeCartesianPos", "pathMotionWorldPos", "pathMotionCylinderRadialPos", "pathMotionSphereRadialPos", "pathOrientationPosition",
	"pathOrientationPosition2", "pathAngularPosition"]
const ONES := {"pathParticleScale": 1.0, "pathInitialScale": 1.0, "pathSystemScale": 1.0, "pathSystemAlpha": 1.0, "pathSystemAlphaAux": 1.0, "pathParticleAlpha": 1.0,
	"pathParticleAlphaAux": 1.0, "pathParticleDistortionFactor": 1.0, "pathParticleColorIntensity": 1.0, "unk_b92bb9a": Vector3.ONE, "pathParticleColor": Color.WHITE}
const SHAPE := ["pathRadius", "pathHeight", "pathWedge", "pathCone", "pathBoxExtents"]


# What one actor in one look is made of, shared by all that show it.
class Model extends RefCounted:
	var parts := []              # [[mesh with its materials, its place in the model]]; of one without a clip
	var made: PackedScene = null # of one with a clip
	var anim: Animation = null
	var fx := {}                 # combat.gd made_effects: its fade
	var own := {}                # its own effects, as state_looks.gd keeps a kind's
	var physics := {}
	var swipe := false           # its meshes have a material of swipes.gd, which is told of every body's age
	var low := 0.0               # how deep it goes below its middle


class Kept extends RefCounted:
	var d := {}


static var _models := {}         # "actor:look:texture size" -> WeakRef to a Model
static var _nothing: Shader = null
static var _all := 0             # the bodies of all systems
static var _told := {}           # the records that were played: each is told of once
static var game: Node = null      # game.gd, found on the main thread by whoever asks the worker to read


# ---- the worker ----

## What particle `sno` is, {} when it is no model or none that can be drawn.
static func read(st, view: Node, sno: int, tex: int, depth := 0) -> Dictionary:
	var rec := Curves.record(st, sno)
	var type := int(rec.get("eType", -1))
	var actor := Curves.sno(rec.get("snoActor"))
	var facing := int(rec.get("nFacing", 0))
	if depth > DEPTH or actor <= 0 or not type in [MODEL, DEBRIS] or facing == FULL_SCREEN or not Rules.flag("effects.actor_particles", true):
		return {}
	var link = rec.get("tLookLink")
	var model := _model(st, view, actor, int(link.get("dwLookHash", 0)) if link is Dictionary else 0, tex, depth)
	if model == null:
		return {}
	var curves := {}
	for name in CURVES:
		var c := Curves.of(rec, name)
		if not c.is_empty():
			curves[name] = c
	var born = rec.get("ptEmitter")
	var em: Dictionary = born[0] if born is Array and not (born as Array).is_empty() and born[0] is Dictionary else {}
	for name in SHAPE:
		var c := Curves.of(em, name)
		if not c.is_empty():
			curves[name] = c
	var flags := int(rec.get("dwFlags", 0))
	var d := {"id": sno, "actor": actor, "type": type, "facing": facing, "goes_on": flags & GOES_ON != 0, "rides": flags & RIDES != 0,
		"seconds": maxf(0.05, float(rec.get("tSystemDuration", 1.0))), "out": maxf(0.05, float(rec.get("tOutroDuration", 0.25))),
		"prepump": clampf(float(rec.get("tPrepumpDuration", 0.0)), 0.0, 5.0), "emitter": String(em.get("__type", "")), "curves": curves, "model": model,
		"parts": model.parts, "view": weakref(view)}
	d["counted"] = ["pathSystemCount", "pathSystemBurst", "pathSystemSpawnRate"].any(func(n): return curves.has(n) and not _is_zero(curves[n])) \
		or curves.has("pathSystemSpeedSpawnRate") and not _is_zero(curves.pathSystemSpeedSpawnRate)
	d["lasts"] = d.goes_on and not curves.has("pathParticleDuration")
	d["still"] = d.lasts and d.rides and type == MODEL and not model.swipe and model.made == null and model.own.is_empty() and float(model.fx.get("fade", 0.0)) <= 0.0 \
		and not curves.has("pathSystemSpawnRate") and curves.keys().all(func(n): return (curves[n].keys as Array).size() == 1) \
		and (MOVES + ["pathInitialSourceRelativeVelocity", "pathInitialWorldRelativeVelocity", "pathInitialAngularVelocity"]).all(func(n): return not curves.has(n) or _is_zero(curves[n]))
	# what changes nothing is not reckoned with at every frame (most records name most curves, with noughts)
	for name in curves.keys():
		if name in NOUGHT and _is_zero(curves[name]) or ONES.has(name) and (curves[name].keys as Array).all(func(k): return k[1] == ONES[name] and k[2] == ONES[name]):
			curves.erase(name)
	for name in curves:
		if (curves[name].keys as Array).size() > 1:
			_bake(curves[name])
	d["set"] = ["pathOrientationVelocity", "pathOrientationVelocity2"].all(func(n): return not curves.has(n)) \
		and ["pathOrientationPosition", "pathOrientationPosition2", "pathOrientationAxis", "pathOrientationAxis2"].all(func(n): return not curves.has(n) or not curves[n].has("least"))
	d["coloured"] = curves.has("pathParticleColor") or curves.has("pathParticleColorIntensity")
	d["pulled"] = curves.has("pathMotionRelativeCartesianAcc") or curves.has("pathMotionWorldAcc") or type == DEBRIS
	d["round"] = ["pathMotionCylinderRadialVel", "pathMotionSphereRadialVel", "pathMotionCylinderAngleVel"].any(func(n): return curves.has(n))
	d["turns"] = ["pathOrientationPosition", "pathOrientationVelocity", "pathOrientationPosition2", "pathOrientationVelocity2"].map(func(n): return curves.has(n))
	var tint := _mean(curves)
	if not tint.is_equal_approx(Color.WHITE):
		d.parts = model.parts.map(func(p): return [_tinted(p[0], tint), p[1]])
	return d


# A curve of several keys as a table: its least and how much more there may be, at each of STEPS parts of the time. (Looking for the
# keys at every frame for every body took most of the time.)
const STEPS := 64
static func _bake(c: Dictionary) -> void:
	var least := []
	var more := []
	for i in STEPS + 2:
		var u := minf(1.0, float(i) / STEPS)
		var lo = _value(c, u, 0.0)
		least.append(lo)
		more.append(_value(c, u, 1.0) - lo)
	c["least"] = least
	c["more"] = more


static func _is_zero(c: Dictionary) -> bool:
	return (c.keys as Array).all(func(k): return (k[1].length() + k[2].length() if k[1] is Vector3 else absf(k[1]) + absf(k[2])) < 1e-4)


static func _model(st, view: Node, actor: int, look: int, tex: int, depth: int) -> Model:
	var key := "%d:%d:%d" % [actor, look, tex]
	var had = (_models[key] as WeakRef).get_ref() if _models.has(key) else null
	if had != null:
		return had
	if game == null or not is_instance_valid(game):
		return null
	var fight = load("res://viewer/combat.gd").new(st)
	var thrown = load("res://viewer/thrown.gd")
	st.set_texture_max_size(tex)
	var one: Dictionary = thrown._read_one(view, game, fight, {"actor": actor, "look": look}, 0, tex)
	if int((one.get("fx", {}) as Dictionary).get("look", -1)) > 0 and look == 0:      # (the look it is changed to as it is made)
		one = thrown._read_one(view, game, fight, {"actor": actor, "look": int(one.fx.look)}, 0, tex)
	var out := Model.new()
	out.fx = one.get("fx", {})
	out.physics = Ragdoll.physics(st, actor)
	out.own = _own(st, view, actor, depth)
	var scene: Node3D = (one.made as PackedScene).instantiate() if one.get("made") is PackedScene else null
	if scene != null:
		for c in scene.get_children():      # (the GLB's Y-up turn undone, as thrown.gd _put)
			if c is Node3D:
				(c as Node3D).transform = Transform3D.IDENTITY
		var moves: bool = one.has("anim") and (one.anim as Animation).length > 0.05
		_dress(st, scene)
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not range(mi.mesh.get_surface_count()).any(func(i): return not _draws_nothing(_worn(mi, i))):
				continue
			var at := Transform3D.IDENTITY
			var up: Node = mi
			while up != null and up != scene and mi.skin == null:
				if up is Node3D:
					at = (up as Node3D).transform * at
				up = up.get_parent()
			out.parts.append([_whole(mi), at])
			out.swipe = out.swipe or range(mi.mesh.get_surface_count()).any(func(i): return Swipes.is_swipe(_worn(mi, i)))
			out.low = maxf(out.low, -(at * mi.mesh.get_aabb()).position.z)
		if moves and not out.parts.is_empty():
			for n in scene.find_children("*", "", true, false):
				n.owner = scene
			out.made = PackedScene.new()
			out.made.pack(scene)
			out.anim = one.anim
		# (the worker frees it: a material that only an instance wears must outlive the instance, or the engine, drawing between the two,
		# looks for one that is gone: "Parameter "material" is null")
		var worn := []
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			for i in mi.get_surface_override_material_count():
				worn.append(mi.get_surface_override_material(i))
		scene.free()
		worn.clear()
	if out.parts.is_empty() and out.own.is_empty():
		return null
	_models[key] = weakref(out)
	return out


# What the actor's own record puts on it as it is made: as state_looks.gd keeps a kind; {} for nothing.
static func _own(st, view: Node, actor: int, depth: int) -> Dictionary:
	if depth >= DEPTH:
		return {}
	var looks = load("res://viewer/state_looks.gd")
	var more = load("res://viewer/more_effects.gd")
	var items := []
	looks._events(st, actor, 0.0, -1, false, 0, 0, Transform3D.IDENTITY, false, items)
	items = items.filter(func(e): return e.has("particle") or e.has("more") and not e.more.kind in ["look", "fade", "screen", "end"])
	var k := {"items": items, "defs": {}, "more": {}, "points": {}, "looks": {}, "streams": {}}
	for e in items:
		if e.has("particle") and not k.defs.has(int(e.particle)):
			k.defs[int(e.particle)] = looks._particle(st, view, int(e.particle), depth + 1)
		elif e.has("more"):
			k.more[more.key(e.more)] = more.read(st, e.more)
	k.items = items.filter(func(e): return not (k.defs[int(e.particle)] if e.has("particle") else k.more[more.key(e.more)]).is_empty())
	if k.items.is_empty():
		return {}
	var app := int(st.actor_animations(actor).get("appearance", -1))
	for h in st.model_info(app).get("hardpoints", []) if app > 0 else []:
		k.points[int(h.hash)] = {"bone": "", "position": h.position, "rotation": h.rotation}      # (its clip does not move them)
	return k


static func _worn(mi: MeshInstance3D, i: int) -> Material:
	var own := mi.get_surface_override_material(i)
	return own if own != null else mi.mesh.surface_get_material(i)


static func _draws_nothing(m: Material) -> bool:
	return m is ShaderMaterial and (m as ShaderMaterial).shader == _nothing


# The moving materials of effects on the surfaces of `scene`.
static func _dress(st, scene: Node) -> void:
	if _nothing == null:
		_nothing = Shader.new()
		_nothing.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled, depth_draw_never;\nvoid fragment() { discard; }\n"
	var ids := {}
	var mats := {}
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		IgcMat.vat_one(st, mi, ids, mats)
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if m == null or not m.resource_name.begins_with("material_"):
				continue
			var rec := Curves.record(st, int(m.resource_name.trim_prefix("material_")))
			var shader := IgcMat._shader_name(rec).to_lower() if rec.has("tUberMaterial") else ""
			if mi.get_surface_override_material(i) != null and not only_bends(shader):
				continue
			var own: Material = null
			if only_bends(shader):
				own = ShaderMaterial.new()
				own.shader = _nothing
			elif shader.contains("weapontrail") and IgcMat._tex(rec, 1).is_empty():
				own = Swipes.material_of(st, rec)
				if own == null:
					own = ShaderMaterial.new()
					own.shader = _nothing
			if own != null:
				mi.set_surface_override_material(i, own)


## Whether an actor's shader only bends or blurs what is already drawn (vfx_actor_blur, vfx_actor_distortionSphere, vfx_actor_post_...).
static func only_bends(shader: String) -> bool:
	var s := shader.to_lower()
	return s.contains("actor_blur") or s.contains("actor_distortion") or s.contains("actor_post_")


# A mesh that has its materials with it and takes each body's own colour and alpha.
static func _whole(mi: MeshInstance3D) -> Mesh:
	var out: Mesh = mi.mesh.duplicate()
	for i in out.get_surface_count():
		out.surface_set_material(i, _worn(mi, i))
	out = Swipes.plain(out)
	for i in out.get_surface_count():
		var m := out.surface_get_material(i)
		if m is BaseMaterial3D:
			m = m.duplicate()
			(m as BaseMaterial3D).vertex_color_use_as_albedo = true
		out.surface_set_material(i, m)
	return out


# A moving material does not take a body's own colour: it gets the record's (the mean of its keys) as its tint.
static func _tinted(mesh: Mesh, tint: Color) -> Mesh:
	if not range(mesh.get_surface_count()).any(func(i): return _takes_tint(mesh.surface_get_material(i))):
		return mesh
	var out: Mesh = mesh.duplicate()
	for i in out.get_surface_count():
		var m := mesh.surface_get_material(i)
		if _takes_tint(m):
			m = m.duplicate()
			var had = (m as ShaderMaterial).get_shader_parameter("tint")
			var t: Vector4 = had if had is Vector4 else Vector4.ONE
			(m as ShaderMaterial).set_shader_parameter("tint", Vector4(t.x * tint.r, t.y * tint.g, t.z * tint.b, t.w))
		out.surface_set_material(i, m)
	return out


static func _takes_tint(m: Material) -> bool:
	return m is ShaderMaterial and (m as ShaderMaterial).shader == preload("res://viewer/vfx_blend_unlit.gdshader")


static func _mean(curves: Dictionary) -> Color:
	var c := Color(0, 0, 0)
	var keys: Array = curves.get("pathParticleColor", {}).get("keys", [])
	for k in keys:
		if k[1] is Color:
			c += ((k[1] as Color) + (k[2] as Color)) * 0.5 / keys.size()
	if c.r + c.g + c.b <= 0.0:
		c = Color.WHITE
	var b := 0.0
	var bright: Array = curves.get("pathParticleColorIntensity", {}).get("keys", [])
	for k in bright:
		b += (float(k[1]) + float(k[2])) * 0.5 / bright.size()
	b = clampf(b, 0.0, BRIGHT_MOST) if not bright.is_empty() else 1.0
	return Color(c.r * b, c.g * b, c.b * b)


# ---- in play ----

var d := {}
var at := Transform3D.IDENTITY   # the emitter, in the parent's frame
var _inward := Basis.IDENTITY    # from the scene's axes to the emitter's
var bodies := []                 # the particles alive
var age := 0.0
var born := 0
var left_out := 0                # past the most
var _place := Callable()         # () -> Transform3D in the parent's frame, null once the body it is on is gone
var _scene := Basis.IDENTITY     # the parent's axes in the scene's
var _floor := Callable()         # (place in the parent's frame) -> the floor's height, or null
var _goes_on := false
var _life := 0.0                 # s the event gives the whole, 0: none
var _going := -1.0               # s since it was let go
var _many := []                  # a MultiMesh for each part
var _pick := {}                  # the system's own draw of each curve
var _sys_scale := 1.0            # the system's own curves now
var _sys_alpha := 1.0
var _owed := 0.0                 # of a rate
var _burst := -1.0               # the time till which the bursts are given, in turns of the system
var _looks = null                # state_looks.gd, for the models' own effects
var _ground = null


## A system begun under `parent`; `scene`: its axes in the scene's (Z up), where they are not the same. `place`: () -> Transform3D there; `scale_by`: of the event; `once`: it does
## not go on; `seconds`: how long the event lets it be.
static func begin(parent: Node, data: Dictionary, place: Callable, scale_by := 1.0, once := false, seconds := 0.0, floor_at := Callable(), scene := Basis.IDENTITY) -> Node3D:
	if data.is_empty() or parent == null:
		return null
	var n: Node3D = load("res://viewer/actor_particles.gd").new()
	n.name = "ModelParticle_%d" % int(data.id)
	n._scene = scene
	n._start(data, place, scale_by, once, seconds, floor_at)
	parent.add_child(n)
	n._step(0.0)
	var ahead: float = data.prepump if n._goes_on else 0.0
	while ahead > 0.0:
		n._step(0.1)
		ahead -= 0.1
	n._draw()
	if not _told.has(int(data.id)):
		_told[int(data.id)] = true
		print("model particles: %d (actor %d) begins: %d bodies of %d parts%s%s" % [int(data.id), int(data.actor), n.bodies.size(), (data.parts as Array).size(),
			", a clip" if (data.model as Model).made != null else "", ", effects of its own" if not (data.model as Model).own.is_empty() else ""])
	return n


func _start(data: Dictionary, place: Callable, scale_by: float, once: bool, seconds: float, floor_at: Callable) -> void:
	d = data
	_place = func():
		var xf = place.call()
		return Transform3D((xf as Transform3D).basis.orthonormalized().scaled_local(Vector3.ONE * scale_by), (xf as Transform3D).origin) if xf != null else null
	_floor = floor_at
	_goes_on = d.goes_on and not once
	_life = seconds
	for name in SYSTEM:
		_pick[name] = randf()
	_follow()
	if (d.model as Model).made != null:
		return
	for p in d.parts:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = (d.model as Model).swipe
		mm.mesh = p[0]
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # ours: an effect's model throws no shadow
		node.set_meta("vat_done", true)      # (scenes.gd _vat_step: it has its materials)
		add_child(node)
		_many.append(mm)


func _follow() -> void:
	var xf = _place.call()
	if xf != null:
		at = xf
		_inward = (_scene * at.basis).inverse()
	elif _going < 0.0:
		let_go()


## No new ones; those there are go out within tOutroDuration.
func let_go() -> void:
	if _going < 0.0:
		_going = 0.0
		set_process(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_all -= bodies.size()


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_step(minf(dt, 0.1))
	_draw()
	if _looks != null:
		_own_step(dt)
	if (_going >= float(d.out) or not _goes_on and age >= float(d.seconds) and bodies.is_empty()) and not is_queued_for_deletion():
		_end_own(bodies)
		queue_free()


func _step(dt: float) -> void:
	_follow()
	var before := age
	age += dt
	_sys_scale = _system("pathSystemScale", 1.0)
	_sys_alpha = minf(_system("pathSystemAlpha", 1.0), _system("pathSystemAlphaAux", 1.0))
	if _going >= 0.0:
		_going += dt
	elif _life > 0.0 and age >= _life:
		let_go()
	for b in bodies:
		_move(b, dt)
	var gone := bodies.filter(func(b): return b.age >= b.life)
	if not gone.is_empty():
		bodies = bodies.filter(func(b): return b.age < b.life)
		_all -= gone.size()
		_end_own(gone)
	if _going < 0.0 and (_goes_on or before < float(d.seconds)):
		for i in _due(before, dt):
			_bear()


# How many are born in this step.
func _due(before: float, dt: float) -> int:
	if not d.counted:
		return 1 if bodies.is_empty() and (born == 0 or _goes_on) else 0
	var n := 0
	var c: Dictionary = d.curves
	if c.has("pathSystemCount"):
		n += maxi(0, roundi(_system("pathSystemCount", 0.0)) - (bodies.size() if _goes_on else born))
	if c.has("pathSystemSpawnRate"):
		_owed += maxf(0.0, _system("pathSystemSpawnRate", 0.0)) * dt
		n += int(_owed)
		_owed -= int(_owed)
	if c.has("pathSystemBurst") and not (d.lasts and before > float(d.seconds)):
		var to := age / float(d.seconds)
		for k in c.pathSystemBurst.keys:
			# (each turn of the system's time gives its bursts anew)
			var t := float(k[0])
			var turn := maxf(0.0, floorf(_burst - t) + 1.0)
			if t + turn <= to + 1e-6 and (turn == 0.0 or _goes_on):
				n += roundi(lerpf(float(k[1]), float(k[2]), randf()))
		_burst = to + 1e-6
	var most := Rules.whole("effects.actor_particles_most", 48)
	# (each system has its first, however many there are in all)
	var may := maxi(0, maxi(mini(most - bodies.size(), Rules.whole("effects.actor_particles_all", 200) - _all), 1 - bodies.size()))
	left_out += maxi(0, n - may)
	return mini(n, may)


func _system(name: String, without):
	var c: Dictionary = d.curves.get(name, {})
	if c.is_empty():
		return without
	c = {"keys": c.keys, "from": c.from, "to": minf(1.0, c.to), "pick": _pick[name]}
	return Curves.now(c, age, float(d.seconds), _goes_on, without)


# A curve at the system's time, drawn anew: what one is born with. Each of a place's three numbers has a draw of its own.
func _birth(name: String, without):
	var c: Dictionary = d.curves.get(name, {})
	return _value(c, clampf(fmod(age / float(d.seconds), 1.0), 0.0, 1.0), _draw_of(c)) if not c.is_empty() else without


static func _draw_of(c: Dictionary):
	return Vector3(randf(), randf(), randf()) if c.keys[0][1] is Vector3 else randf()


static func _value(c: Dictionary, u: float, pick):
	var keys: Array = c.keys
	var i := 0
	while i < keys.size() and float(keys[i][0]) < u:
		i += 1
	var b: Array = keys[mini(i, keys.size() - 1)]
	var hi = b[1] + (b[2] - b[1]) * pick
	if i == 0 or i == keys.size():
		return hi
	var a: Array = keys[i - 1]
	return lerp(a[1] + (a[2] - a[1]) * pick, hi, (u - float(a[0])) / maxf(1e-6, float(b[0]) - float(a[0])))


# A curve of one body at its age.
func _now(b: Dictionary, name: String, without):
	var c: Dictionary = d.curves.get(name, {})
	if c.is_empty():
		return without
	if b.fixed.has(name):
		return b.fixed[name]
	if not b.pick.has(name):
		b.pick[name] = _draw_of(c)
	if (c.keys as Array).size() == 1:
		b.fixed[name] = _value(c, 0.0, b.pick[name])
		return b.fixed[name]
	var u: float = b.age / b.life
	if b.life == INF:
		u = b.age / float(d.seconds)
		var end := minf(1.0, c.to)
		if u > end:
			u = float(c.from) + fmod(u - float(c.from), end - float(c.from)) if end - float(c.from) > 0.01 else end
	u = clampf(u, 0.0, 1.0) * STEPS
	var i := int(u)
	var pick = b.pick[name]
	var from = c.least[i] + c.more[i] * pick
	return from + (c.least[i + 1] + c.more[i + 1] * pick - from) * (u - i)


func _bear() -> void:
	born += 1
	var life := maxf(0.02, _birth("pathParticleDuration", 0.0)) if d.curves.has("pathParticleDuration") else INF if _goes_on else float(d.seconds)
	var b := {"age": 0.0, "life": life, "pick": {}, "fixed": {}, "pos": _spot(), "v": Vector3.ZERO, "turn": Quaternion.IDENTITY, "a1": 0.0, "a2": 0.0, "roll": 0.0,
		"size": _birth("pathInitialScale", 1.0), "spin": _birth("pathInitialAngularVelocity", Vector3.ZERO), "base": at, "draw": randf(), "inward": _inward, "rest": false, "way": Vector3(1, 0, 0),
		"aside": Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()}
	var v: Vector3 = _birth("pathInitialSourceRelativeVelocity", Vector3.ZERO)
	var spread := absf(_birth("pathInitialSourceRelativeSpread", 0.0))
	if spread > 0.0 and v.length() > 0.001:
		var side := v.cross(b.aside)
		if side.length() > 0.001:
			v = v.rotated(side.normalized(), spread * sqrt(randf()))
	b.v = v + _inwards(b) * (_birth("pathInitialWorldRelativeVelocity", Vector3.ZERO) as Vector3)
	bodies.append(b)
	_all += 1
	if d.type == DEBRIS and _ground == null:
		_ground = _floor.call(at.origin) if _floor.is_valid() else null
		if _ground == null:
			_ground = at.origin.z
	if (d.model as Model).made != null:
		_stand(b)
	if not (d.model as Model).own.is_empty() and bodies.size() <= Rules.whole("effects.actor_particles_own", 8):
		_begin_own(b)


# The emitter's shape: a place in it, drawn.
func _spot() -> Vector3:
	match String(d.emitter):
		"EmitterCylinderData":
			var w := absf(_birth("pathWedge", PI))
			return Vector3(_birth("pathRadius", 0.0), 0, 0).rotated(Vector3(0, 0, 1), randf_range(-w, w)) + Vector3(0, 0, (randf() - 0.5) * _birth("pathHeight", 0.0))
		"EmitterSphericalCapData":
			var cone := clampf(absf(_birth("pathCone", PI)), 0.0, PI)
			var z := lerpf(1.0, cos(cone), randf())      # evenly over the cap, whose middle is +Z
			return Vector3(sqrt(maxf(0.0, 1.0 - z * z)), 0, z).rotated(Vector3(0, 0, 1), randf() * TAU) * _birth("pathRadius", 0.0)
		"EmitterBoxData":
			return _birth("pathBoxExtents", Vector3.ZERO)
	return Vector3.ZERO


# From the scene's axes to those a body moves in.
func _inwards(b: Dictionary) -> Basis:
	return _inward if d.rides else b.inward


func _move(b: Dictionary, dt: float) -> void:
	b.age += dt
	if b.rest or dt <= 0.0:
		return
	var zero := Vector3.ZERO
	var c: Dictionary = d.curves
	var inwards := _inwards(b) if d.pulled or c.has("pathMotionWorldVel") else Basis.IDENTITY
	if d.pulled:
		var pull: Vector3 = _now(b, "pathMotionWorldAcc", zero)
		if d.type == DEBRIS and pull.length() < 0.001:
			pull = Vector3(0, 0, -FALL * float((d.model as Model).physics.get("gravity", 1.0)))
		if d.type == DEBRIS:      # the air's hold on it, by its physics record
			var turned: Basis = (at if d.rides else b.base).basis.orthonormalized()
			pull += Ragdoll.pull((d.model as Model).physics, turned * (b.v as Vector3), _wind(), Vector3(0, 0, 1), dt)
		b.v += ((_now(b, "pathMotionRelativeCartesianAcc", zero) as Vector3) + inwards * pull) * dt
	var step: Vector3 = b.v * dt
	if c.has("pathMotionRelativeCartesianVel"):
		step += _now(b, "pathMotionRelativeCartesianVel", zero) * dt
	if c.has("pathMotionWorldVel"):
		step += inwards * (_now(b, "pathMotionWorldVel", zero) as Vector3) * dt
	var was: Vector3 = b.pos
	if d.round:
		var axis := _axis(b)
		step += _off_axis(b, axis) * (_now(b, "pathMotionCylinderRadialVel", 0.0) * dt) + _out(b) * (_now(b, "pathMotionSphereRadialVel", 0.0) * dt)
		b.pos = (was + step).rotated(axis, _now(b, "pathMotionCylinderAngleVel", 0.0) * dt)
	elif step != zero:
		b.pos = was + step
	if d.facing == ALONG and b.pos.distance_to(was) > 0.0001:
		b.way = (b.pos - was).normalized()
	if d.turns[1]:
		b.a1 += _now(b, "pathOrientationVelocity", 0.0) * dt
	if d.turns[3]:
		b.a2 += _now(b, "pathOrientationVelocity2", 0.0) * dt
	if c.has("pathAngularVelocity"):
		b.roll += _now(b, "pathAngularVelocity", 0.0) * dt
	var turns: Vector3 = b.spin * dt
	if turns != zero:
		b.turn = (b.turn * Quaternion(turns.normalized(), turns.length())).normalized()
	if d.type == DEBRIS:
		_land(b, inwards)


# The weather's wind in the world's axes.
func _wind() -> Vector3:
	var over := get_parent() as Node3D
	return over.global_basis.orthonormalized().inverse() * Ragdoll.Cloth.blows if over != null and over.is_inside_tree() else Vector3.ZERO


# OURS: debris ends on a flat floor, after the bounces of its physics record (one that meets nothing has none).
func _land(b: Dictionary, inwards: Basis) -> void:
	if not (d.model as Model).physics.get("floor", true):
		return
	var from: Transform3D = at if d.rides else b.base
	var here := from * (b.pos as Vector3)
	var low: float = float(_ground) + minf(0.5, (d.model as Model).low * b.size * from.basis.x.length())
	var v: Vector3 = from.basis * (b.v as Vector3)
	if here.z > low or v.z > 0.0:
		return
	var phys: Dictionary = (d.model as Model).physics
	var keeps := clampf(1.0 - float(phys.get("friction", 0.5)), 0.0, 1.0)
	v = Vector3(v.x * keeps, v.y * keeps, -v.z * clampf(float(phys.get("bounce", 0.0)), 0.0, 0.9))
	b.pos = from.affine_inverse() * Vector3(here.x, here.y, low)
	b.v = inwards * v
	b.spin = b.spin * keeps
	b.rest = v.length() < 0.6


func _axis(b: Dictionary) -> Vector3:
	var a: Vector3 = _now(b, "pathMotionCylinderAxis", Vector3(0, 0, 1))
	return a.normalized() if a.length() > 0.001 else Vector3(0, 0, 1)


func _off_axis(b: Dictionary, axis: Vector3) -> Vector3:
	var o: Vector3 = b.pos - axis * axis.dot(b.pos)
	if o.length() < 0.001:
		o = b.aside - axis * axis.dot(b.aside)
	return o.normalized()


func _out(b: Dictionary) -> Vector3:
	return (b.pos as Vector3).normalized() if (b.pos as Vector3).length() > 0.001 else b.aside


# A body's place in the parent's frame.
func _xf(b: Dictionary) -> Transform3D:
	var pos: Vector3 = b.pos
	if d.curves.has("pathMotionRelativeCartesianPos"):
		pos += _now(b, "pathMotionRelativeCartesianPos", Vector3.ZERO)
	if d.curves.has("pathMotionWorldPos"):
		pos += _inwards(b) * (_now(b, "pathMotionWorldPos", Vector3.ZERO) as Vector3)
	if d.curves.has("pathMotionCylinderRadialPos"):
		pos += _off_axis(b, _axis(b)) * _now(b, "pathMotionCylinderRadialPos", 0.0)
	if d.curves.has("pathMotionSphereRadialPos"):
		pos += _out(b) * _now(b, "pathMotionSphereRadialPos", 0.0)
	var turn := Basis.IDENTITY
	if d.facing == ALONG:
		var side := Vector3(0, 0, 1).cross(b.way)
		side = side.normalized() if side.length() > 0.001 else Vector3(0, 1, 0)
		turn = Basis(b.way, side, (b.way as Vector3).cross(side))
	if b.turn != Quaternion.IDENTITY:
		turn = turn * Basis(b.turn)
	if d.set and b.has("set"):
		turn = turn * (b.set as Basis)
	else:
		var own := Basis.IDENTITY
		if d.turns[0] or d.turns[1]:
			own = _about(b, "pathOrientationAxis", "pathOrientationPosition", b.a1)
		if d.turns[2] or d.turns[3]:
			own = own * _about(b, "pathOrientationAxis2", "pathOrientationPosition2", b.a2)
		b["set"] = own
		turn = turn * own
	var roll: float = b.roll + (_now(b, "pathAngularPosition", 0.0) if d.curves.has("pathAngularPosition") else 0.0)
	if roll != 0.0:
		turn = turn * Basis(Vector3(0, 0, 1), roll)
	var size: float = b.size * _now(b, "pathParticleScale", 1.0) * _sys_scale
	var three: Vector3 = _now(b, "unk_b92bb9a", Vector3.ONE)
	if three.x <= 0.0 or three.y <= 0.0 or three.z <= 0.0:
		three = Vector3.ONE
	return (at if d.rides else b.base) * Transform3D(turn.scaled_local(three * maxf(0.0001, size)), pos)


func _about(b: Dictionary, axis: String, angle: String, more: float) -> Basis:
	var a: float = _now(b, angle, 0.0) + more
	var n: Vector3 = _now(b, axis, Vector3(0, 0, 1))
	return Basis(n.normalized(), a) if absf(a) > 1e-5 and n.length() > 0.001 else Basis.IDENTITY


func _colour(b: Dictionary) -> Color:
	var c := Color.WHITE
	var bright := 1.0
	if d.coloured:
		c = _now(b, "pathParticleColor", Color.WHITE)
		bright = clampf(_now(b, "pathParticleColorIntensity", 1.0), 0.0, BRIGHT_MOST)
	# (the second alpha dissolves a swipe: _told_of)
	var a: float = _now(b, "pathParticleAlpha", 1.0) * _system("pathSystemAlpha", 1.0) if (d.model as Model).swipe \
		else minf(_now(b, "pathParticleAlpha", 1.0), _now(b, "pathParticleAlphaAux", 1.0)) * _sys_alpha
	var fx: Dictionary = (d.model as Model).fx
	if float(fx.get("fade", 0.0)) > 0.0:
		a *= 1.0 - clampf((b.age - float(fx.get("fade_delay", 0.0))) / float(fx.fade), 0.0, 1.0)
	if _going >= 0.0:
		a *= clampf(1.0 - _going / float(d.out), 0.0, 1.0)
	return Color(c.r * bright, c.g * bright, c.b * bright, clampf(a, 0.0, 1.0))


# What a swipe's material is told of a body.
func _told_of(b: Dictionary) -> Color:
	return Swipes.body(b.age, b.life if b.life < 1e6 else 0.0, _now(b, "pathParticleAlphaAux", 1.0) * _system("pathSystemAlphaAux", 1.0),
		b.get("draw", 0.0), _now(b, "pathParticleDistortionFactor", 1.0))


func _draw() -> void:
	var swipe: bool = (d.model as Model).swipe
	for mm: MultiMesh in _many:
		if mm.instance_count < bodies.size():
			mm.instance_count = maxi(bodies.size(), mm.instance_count * 2)
		mm.visible_instance_count = bodies.size()
	for i in bodies.size():
		var b: Dictionary = bodies[i]
		var xf := _xf(b)
		var c := _colour(b)
		for k in _many.size():
			# a solid material has no alpha: one all but gone is not drawn
			_many[k].set_instance_transform(i, xf * (d.parts[k][1] as Transform3D) if c.a > 0.01 else Transform3D(Basis.from_scale(Vector3.ONE * 1e-5), xf.origin))
			_many[k].set_instance_color(i, c)
			if swipe:
				_many[k].set_instance_custom_data(i, _told_of(b))
		if b.has("node"):
			b.node.transform = xf
			b.node.visible = c.a > 0.01
			for g: GeometryInstance3D in b.shown:
				g.transparency = 1.0 - c.a
			for m in b.get("swipes", []):
				m.set_shader_parameter("body", _told_of(b))
			for m in b.mats:
				m[0].albedo_color = Color(m[1].r * c.r, m[1].g * c.g, m[1].b * c.b, m[1].a)
		if b.has("anchor"):
			b.anchor.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)


# One with a clip stands by itself. HYPOTHESIS: the clip comes again for as long as it lives.
func _stand(b: Dictionary) -> void:
	var model: Model = d.model
	var n: Node3D = model.made.instantiate()
	b["node"] = n
	b["shown"] = n.find_children("*", "GeometryInstance3D", true, false)
	b["mats"] = []
	b["swipes"] = []
	var coloured: bool = d.curves.has("pathParticleColor") or d.curves.has("pathParticleColorIntensity")
	for g: GeometryInstance3D in b.shown:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.set_meta("vat_done", true)
		if g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
			for i in (g as MeshInstance3D).mesh.get_surface_count():
				if Swipes.is_swipe(_worn(g, i)):
					var own: ShaderMaterial = _worn(g, i).duplicate()
					own.set_shader_parameter("alone", true)
					(g as MeshInstance3D).set_surface_override_material(i, own)
					b.swipes.append(own)
		if coloured and g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
			for i in (g as MeshInstance3D).mesh.get_surface_count():
				var m := _worn(g, i)
				if m is BaseMaterial3D:
					m = m.duplicate()
					(g as MeshInstance3D).set_surface_override_material(i, m)
					b.mats.append([m, (m as BaseMaterial3D).albedo_color])
	add_child(n)
	var player := AnimationPlayer.new()
	n.add_child(player)
	var lib := AnimationLibrary.new()
	var anim: Animation = model.anim
	if b.life > anim.length:
		anim = anim.duplicate()
		anim.loop_mode = Animation.LOOP_LINEAR
	lib.add_animation("own", anim)
	player.add_animation_library("", lib)
	player.play("own")


# ---- a model's own effects ----

# (state_looks.gd plays them under this node, as it does under ambient.gd)
func _view() -> Node:
	return (d.view as WeakRef).get_ref()


func _begin_own(b: Dictionary) -> void:
	if _looks == null:
		_looks = load("res://viewer/state_looks.gd").new()
		_looks.ambient = self
	if not is_inside_tree() or _looks._view() == null:
		return
	var anchor := Node3D.new()
	add_child(anchor)
	var xf := _xf(b)
	anchor.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	b["anchor"] = anchor
	b["held"] = []
	b["body"] = {"node": anchor, "actor": int(d.actor), "hero": false, "radius": 0.2, "on": {"own": b.held}, "flash": [], "mat": null, "skel": null}
	for e in (d.model as Model).own.items:
		_looks._begin(b.body, (d.model as Model).own, e, b.held)


func _end_own(those: Array) -> void:
	for b in those:
		if b.has("node") and is_instance_valid(b.node):
			b.node.queue_free()
		if b.has("anchor") and is_instance_valid(b.anchor):
			_looks._let_go(b.held)
			b.body.on = {}
			b.anchor.queue_free()


func _own_step(dt: float) -> void:
	for b in bodies:
		if b.has("anchor"):
			for h in b.held:
				_looks._follow(b.body, h)
				_looks._drive(h, dt)


# ---- one that stands in the world ----

# Read when it is first seen near, gone again when it is far.
class Place extends Node3D:
	static var _had := {}        # particle -> WeakRef to a Kept
	static var _asked := {}      # those the worker reads
	static var _none := {}       # those that came to nothing
	var sno := 0
	var spot := Transform3D.IDENTITY
	var size := 1.0
	var once := false
	var laid := {}              # what its marker lays over the materials (laid_values.gd)
	var view: Node = null
	var kept: Kept = null
	var system: Node3D = null
	var _wait := 0.0

	func setup(p_view: Node, p: Dictionary, p_once := false) -> void:
		view = p_view
		sno = int(p.particle)
		spot = Transform3D(Basis(p.rotation as Quaternion), p.position)
		size = float(p.scale)
		once = p_once
		laid = p.get("laid", {})
		name = "ModelPlace_%d" % sno
		_wait = 0.0 if once else randf() * 0.5

	func _process(dt: float) -> void:
		_wait -= dt
		if _wait > 0.0:
			return
		_wait = 0.1 if once else 0.5
		if not is_visible_in_tree() or not is_instance_valid(view):
			return
		if _none.has(sno):
			queue_free()
			return
		var far := Rules.num("effects.actor_particles_far", 60.0)
		var eye := get_viewport().get_camera_3d()
		var off := eye.global_position.distance_to(global_transform * spot.origin) if eye != null else 0.0
		if system != null and is_instance_valid(system):
			if off > far * 1.25:
				system.queue_free()
				system = null
				kept = null
			return
		if off > far:
			return
		if system != null:      # it ended by itself
			if once:
				queue_free()
			else:
				set_process(false)
			return
		kept = _had[sno].get_ref() if _had.has(sno) else null
		if kept != null:
			var here := spot
			var own = load("res://viewer/actor_particles.gd")
			# (an object of a film, a piece of the world: each has axes and a middle of its own)
			var up := Transform3D.IDENTITY
			if view.get("world") is Node3D and (view.world as Node3D).is_inside_tree():
				up = (view.world as Node3D).global_transform.affine_inverse() * global_transform
			var ground: Callable = own.floor_of(view)
			system = own.begin(self, kept.d, func(): return here, size, once, 0.0, func(p: Vector3):
				var on: Vector3 = up * p
				var f = ground.call(on)
				return (up.affine_inverse() * Vector3(on.x, on.y, f)).z if f != null else null, up.basis)
			if not laid.is_empty() and view.get("laid") != null:
				view.laid.add(system, laid, true)
			if kept.d.still:
				system.set_process(false)
		elif not _asked.has(sno):
			_ask()

	func _ask() -> void:
		var game := get_node_or_null("/root/Game")
		if game == null or game.busy or game.storage == null:
			return
		var own = load("res://viewer/actor_particles.gd")
		own.game = game
		var st = game.storage
		var id := sno
		var by := view
		var tex: int = game.scene_texture_size() if int(view.tex_max) < 0 else int(view.tex_max)
		_asked[id] = true
		var runs: bool = game.run(func() -> Dictionary:
				var got: Dictionary = own.read(st, by, id, tex)
				st.set_texture_max_size(0)
				return got,
			func(got):
				_asked.erase(id)
				if not (got is Dictionary) or (got as Dictionary).is_empty():
					_none[id] = true
				else:
					var k := Kept.new()
					k.d = got
					_had[id] = weakref(k)
					Place._hold(k))
		if not runs:
			_asked.erase(id)

	# (it is held till those that wait for it have looked again)
	static func _hold(k: Kept) -> void:
		(Engine.get_main_loop() as SceneTree).create_timer(2.0).timeout.connect(func(): k.get_reference_count())


## The floor's height under a place, by the view's walk grid; null where there is none.
static func floor_of(view: Node) -> Callable:
	return func(p: Vector3):
		var f = view.level_floor(p) if is_instance_valid(view) and view.has_method("level_floor") else null
		return f.z if f != null else null
