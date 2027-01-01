# Particles that are models (viewer/actor_particles.gd): what is read of them, how they stand, move and go. No window.
#   Godot --headless --path <repo> res://viewer/checks/check_actor_particles.tscn -- <game dir> <definitions.json> [census]
# `census`: a few hundred of the records, which of them come to nothing and why.
extends Node

const ActorParticles = preload("res://viewer/actor_particles.gd")
const StateLooks = preload("res://viewer/state_looks.gd")
const Curves = preload("res://viewer/effect_curves.gd")
var _fails := 0
var _view: Node = null
var _st = null


# The place effects are put in, as ambient.gd.
class Stage extends Node3D:
	var storage = null
	var view: Node = null
	func _view() -> Node:
		return view


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not _st.open(args[0]) or not _st.load_definitions(args[1]):
		print("check: FAIL <game dir> <definitions.json>")
		get_tree().quit(1)
		return
	var game := get_node("/root/Game")
	game.storage = _st
	ActorParticles.game = game
	_view = load("res://viewer/scenes.gd").new()
	var ids := {}
	for e in _st.toc_entries(27):
		ids[String(e.name)] = int(e.id)
	var stage := Stage.new()
	stage.storage = _st
	stage.view = _view
	add_child(stage)
	_missile(stage)
	_falls(stage, ids)
	_others(stage, ids)
	if "census" in args:
		_census(ids)
	await _stands(stage, ids)
	await get_tree().process_frame
	stage.free()
	_say(ActorParticles._all == 0, "none is left in the count: %d" % ActorParticles._all)
	print("check: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)


func _run(n: Node3D, seconds: float) -> void:
	for i in int(seconds / 0.05):
		n._step(0.05)
	n._draw()


# The drowned one's missile: the body goes with it for as long as it flies, turned as it is, and is gone after its outro.
func _missile(stage: Node3D) -> void:
	var d := ActorParticles.read(_st, _view, 219394, 128)
	_say(not d.is_empty() and d.rides and d.lasts and not (d.parts as Array).is_empty(), "the drowned one's missile has a body: %s" % [[d.get("rides"), d.get("lasts"), (d.get("parts", []) as Array).size()]])
	if d.is_empty():
		return
	var flies := [Transform3D(Basis(Vector3(0, 0, 1), PI / 2), Vector3(1, 2, 3))]
	var n := ActorParticles.begin(stage, d, func(): return flies[0])
	_run(n, 3.0)
	_say(n.bodies.size() == 1 and n.born == 1, "one body, not born anew with each second: %d of %d" % [n.bodies.size(), n.born])
	flies[0] = Transform3D(Basis(Vector3(0, 0, 1), PI / 2), Vector3(5, 2, 3))
	_run(n, 0.1)
	var xf: Transform3D = n._xf(n.bodies[0])
	_say(xf.origin.distance_to(Vector3(5, 2, 3)) < 0.01, "it is where the missile is: %s" % xf.origin)
	_say(xf.basis.x.normalized().distance_to(Vector3(0, 0, 1)) < 0.01 and absf(xf.basis.x.length() - 1.2) < 0.05, "turned and sized by its record: %s, %.2f" % [xf.basis.x.normalized(), xf.basis.x.length()])
	n.let_go()
	_run(n, 0.1)
	_say(n._colour(n.bodies[0]).a < 0.05, "gone within its outro")
	n.queue_free()
	# as a fight shows it: by the missile's effect group
	var looks = StateLooks.new()
	looks.ambient = stage
	StateLooks._tex = 128
	var body := Node3D.new()
	stage.add_child(body)
	body.position = Vector3(0, 0, 1)
	var k: Dictionary = StateLooks._read(_st, _view, "fx219300@0", 208572, false, 128)
	var held := []
	var b := {"node": body, "actor": 208572, "hero": false, "radius": 0.2, "on": {"x": held}, "flash": [], "mat": null, "skel": null}
	for e in k.items:
		looks._begin(b, k, e, held)
	var models := held.filter(func(h): return h.em is ActorParticles)
	_say(models.size() == 1, "its effect group brings it: %d effects held, %d a model" % [held.size(), models.size()])
	StateLooks._let_go(held)
	body.free()


# Debris falls to the floor and lies there.
func _falls(stage: Node3D, ids: Dictionary) -> void:
	var seen := 0
	var lie := 0
	var until := Time.get_ticks_msec() + 20000
	var told := []
	for name in ids:
		if seen >= 5 or Time.get_ticks_msec() > until:
			break
		if not ["chunk", "debris", "phys", "gib"].any(func(w): return String(name).to_lower().contains(w)) or int(Curves.record(_st, ids[name]).get("eType", -1)) != ActorParticles.DEBRIS:
			continue
		var d := ActorParticles.read(_st, _view, ids[name], 32)
		# (one driven up by a speed of its own all its life, as scos_pumpkin_chunks, does not come down)
		if d.is_empty() or (d.parts as Array).is_empty() or ["pathMotionWorldVel", "pathMotionWorldAcc"].any(func(c): return d.curves.has(c) and not ActorParticles._is_zero(d.curves[c])):
			continue
		var n := ActorParticles.begin(stage, d, func(): return Transform3D(Basis.IDENTITY, Vector3(0, 0, 11)), 1.0, true, 0.0, func(_p): return 10.0)
		if n.bodies.is_empty():
			n.free()
			continue
		seen += 1
		for b in n.bodies:
			b.life = INF
		_run(n, 8.0)
		var z: Array = n.bodies.map(func(b): return (n._xf(b) as Transform3D).origin.z)
		if z.all(func(h): return h > 9.9 and h < 10.8) and n.bodies.any(func(b): return b.rest):
			lie += 1
		else:
			told.append([name, z.slice(0, 4)])
		n.free()
	_say(seen >= 3 and lie == seen, "of %d kinds of debris %d fall to the floor and lie on it %s" % [seen, lie, told])


func _others(stage: Node3D, ids: Dictionary) -> void:
	# what is no model, a simulation from a file, one over the whole screen
	var sims := 0
	for name in ids:
		if String(name).to_lower().contains("petal") and sims < 1:
			var rec := Curves.record(_st, ids[name])
			if int(rec.get("eType", -1)) == 8 and Curves.sno(rec.get("snoActor")) > 0:
				sims += 1
				_say(ActorParticles.read(_st, _view, ids[name], 32).is_empty(), "%s, a simulation in a file, is not drawn" % name)
	_say(int(_st.particle(219394).get("actor", -1)) == 1666042, "the storage tells a particle's actor")
	# many at once, each on its own way; no more than the rule's most
	var ice := ActorParticles.read(_st, _view, ids.get("fallen_shaman_cold_projectile_cast_icePieces", -1), 32)
	var n := ActorParticles.begin(stage, ice, func(): return Transform3D.IDENTITY, 1.0, true)
	if n != null:
		_run(n, 0.1)
		_say(n.bodies.size() == 1 and n.born == 1, "a burst of one piece of ice is one: %d" % n.bodies.size())
		n._process(0.0)
		for i in 400:
			if not n.is_queued_for_deletion():
				n._step(0.05)
				n._process(0.0)
		_say(n.is_queued_for_deletion(), "they are gone when their time is over (%d were born)" % n.born)
	else:
		_say(false, "a piece of ice")
	var chunks := ActorParticles.begin(stage, ActorParticles.read(_st, _view, ids.get("scos_pumpkin_chunks", -1), 32), func(): return Transform3D.IDENTITY, 1.0, true)
	if chunks != null:
		_run(chunks, 0.3)
		var places := {}
		for b in chunks.bodies:
			places[(b.pos as Vector3).snapped(Vector3.ONE * 0.001)] = true
		_say(chunks.bodies.size() in range(2, 6) and places.size() == chunks.bodies.size(), "pieces of a pumpkin: %d (2 to 5 by the record), each on its own way" % chunks.bodies.size())
		chunks.free()
	# what a full system costs
	for name in ["scos_pumpkin_chunks", "Scos_GiantCauldron_Pool_bubblesActorParticle", "fallen_shaman_cold_projectile_cast_icePieces"]:
		var heavy := ActorParticles.begin(stage, ActorParticles.read(_st, _view, ids.get(name, -1), 32), func(): return Transform3D.IDENTITY)
		while heavy.bodies.size() < 48:
			heavy._bear()
		var t := Time.get_ticks_usec()
		for i in 100:
			heavy._step(0.001)
			heavy._draw()
		print("check: 48 bodies of %s take %.2f ms a frame" % [name, (Time.get_ticks_usec() - t) / 100000.0])
		heavy.free()
	# a swipe has its colours from slot 89
	var swipe := ActorParticles.read(_st, _view, ids.get("goatmanAbom_attack_swipes_RtoL", 421775), 64)
	var mats := []
	for p in swipe.get("parts", []):
		for i in (p[0] as Mesh).get_surface_count():
			mats.append((p[0] as Mesh).surface_get_material(i))
	_say(mats.any(func(m): return ActorParticles.Swipes.is_swipe(m) and m.get_shader_parameter("along") == true), "a swipe's mesh has the swipe's material: %d surfaces" % mats.size())
	_bash(stage)
	_say(ActorParticles.only_bends("vfx_actor_distortionSphere_singlePass") and ActorParticles.only_bends("vfx_actor_blur") and not ActorParticles.only_bends("vfx_actor_weaponTrail_blur"), "what only bends the picture is known by its shader")


# One of the world's own effects: read by the worker when it is seen, then there.
func _stands(stage: Node3D, ids: Dictionary) -> void:
	var game := get_node("/root/Game")
	var place = ActorParticles.Place.new()
	place.setup(_view, {"particle": ids.get("Scos_GiantCauldron_Pool_bubblesActorParticle", 150543), "position": Vector3(1, 2, 3), "rotation": Quaternion.IDENTITY, "scale": 1.0})
	stage.add_child(place)
	for i in 1200:
		await get_tree().process_frame
		if place.system != null:
			break
	_say(place.system != null and is_instance_valid(place.system), "a standing one is read and begins%s" % ("" if not game.busy else " (the worker is still busy)"))
	if place.system != null:
		await get_tree().create_timer(1.5).timeout
		_say(place.system.bodies.size() > 0 and (place.system.at as Transform3D).origin.is_equal_approx(Vector3(1, 2, 3)), "it has %d bodies at its place" % place.system.bodies.size())
	place.queue_free()
	# as an object of a film or the world's effects ask for one
	var holder := Node3D.new()
	stage.add_child(holder)
	_view.particle_defs[150543] = _st.particle(150543)      # (else it waits for the worker)
	_view.spawn_particle(150543, Vector3.ZERO, holder)
	_say(holder.get_child_count() == 1 and holder.get_child(0) is ActorParticles.Place, "the view puts down a place for a model")
	_view.particle_defs[-1] = {"id": -1, "actor": -1}
	_say(_view._model_particle({"particle": -1}) == null and _view._model_particle({"particle": -2}) == null, "and none for a picture or what is not read")
	holder.free()
	_view.free()


func _census(ids: Dictionary) -> void:
	var names: Array = ids.keys()
	seed(11)
	names.shuffle()
	var until := Time.get_ticks_msec() + 200000
	var all := 0
	var none := []
	var own := 0
	var clips := 0
	var still := 0
	var slow := []
	for name in names:
		if Time.get_ticks_msec() > until or all >= 400:
			break
		var rec := Curves.record(_st, ids[name])
		if Curves.sno(rec.get("snoActor")) <= 0:
			continue
		all += 1
		var t := Time.get_ticks_msec()
		var d := ActorParticles.read(_st, _view, ids[name], 64)
		slow.append([Time.get_ticks_msec() - t, name])
		if d.is_empty():
			none.append([name, int(rec.eType), int(rec.nFacing)])
			continue
		own += int(not d.model.own.is_empty())
		clips += int(d.model.made != null)
		still += int(d.still)
	slow.sort_custom(func(a, b): return a[0] > b[0])
	print("census: %d particles with an actor: %d come to nothing, %d have effects of their own, %d a clip, %d stand still; the slowest %s, the middle one %s ms" % [all, none.size(), own, clips, still,
		slow.slice(0, 5), slow[slow.size() / 2][0] if not slow.is_empty() else 0])
	print("census: nothing: ", none.slice(0, 40))


# The swipe of the barbarian's Bash (314240, material 594308) goes by its record.
func _bash(stage: Node3D) -> void:
	var Swipes = ActorParticles.Swipes
	_say((Swipes.SwipeShader as Shader).get_shader_uniform_list().size() > 20, "the swipes' shader is sound")
	var rec: Dictionary = ActorParticles.Curves.record(_st, 594308)
	var sees: Dictionary = Swipes._pass_of(_st, rec)
	_say([12, 14, 16, 42, 89, 94].all(func(s): return sees.slots.has(s)) and not sees.slots.has(97) and sees.defaults.get(94, 0) == 43244, "its shader looks at 16 and 42, not at 97, and dissolves by dissolve_Noise_01")
	var m: ShaderMaterial = Swipes.material_of(_st, rec)
	var clock: Image = (m.get_shader_parameter("clock") as Texture2D).get_image()
	var v := func(u: float): return clock.get_pixel(roundi(u * (Swipes.STEPS - 1)), 1).g
	_say(absf(v.call(0.0) + 1.2) < 0.01 and v.call(0.28) < -0.3 and v.call(0.4) > 1.0, "the shape runs over it between 0.3 and 0.38 of its life: %.2f, %.2f, %.2f" % [v.call(0.0), v.call(0.28), v.call(0.4)])
	_say(absf(clock.get_pixel(0, 8).r - 1.5) < 0.01 and absf(clock.get_pixel(Swipes.STEPS - 1, 8).r - 0.7) < 0.01, "its colour goes from 1.5 to 0.7 by the value's curve")
	_say(m.get_shader_parameter("by_life") and not m.get_shader_parameter("again"), "its time is the particle's life, once")
	var ends: Vector4 = m.get_shader_parameter("ends")
	_say(ends == Vector4.ONE, "neither shape goes round")
	var bash := ActorParticles.begin(stage, ActorParticles.read(_st, _view, 314240, 64), func(): return Transform3D.IDENTITY, 1.0, true)
	_run(bash, 0.3)
	var told: Color = bash._told_of(bash.bodies[0])      # (without a picture the engine keeps none)
	_say(bash._many[0].use_custom_data and absf(told.g - 0.6588) < 0.01 and absf(told.r - 0.3) < 0.05 and told.b > 0.99, "the material is told of its age and life: %.2f of %.2f s" % [told.r, told.g])
	bash.free()
	var drawn := 0
	var none := 0
	for id in [594308, 1854960, 1281627, 1324318, 1854973, 564428, 568116, 163000, 1037575, 509045, 149265]:
		if Swipes.material_of(_st, ActorParticles.Curves.record(_st, id)) != null:
			drawn += 1
		else:
			none += 1
	_say(none == 0, "swipes of every kind are read: %d" % drawn)
