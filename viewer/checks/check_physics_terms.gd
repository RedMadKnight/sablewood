# A check of what the PhysicsDefinitions say (ragdoll.gd terms_of, pull): whether a thing falls, how it is borne up, the air's hold on
# it, the wind, whether it meets the floor; by hand, on a real body given to physics, and over all records of the kind. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_physics_terms.gd -- <game dir> <definitions.json>
extends SceneTree

const Ragdoll = preload("res://viewer/ragdoll.gd")
const Ropes = preload("res://viewer/ropes.gd")
const Rules = preload("res://viewer/rules.gd")
const UP := Vector3.UP
var failed := 0
var s


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(110.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_physics_terms: cannot open the game")
		quit(2)
		return
	_by_hand()
	var by := _records()
	await _body(by)
	print("check_physics_terms: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _by_hand() -> void:
	var wind := Vector3(3, 0, 0)
	var still := Ragdoll.terms_of({"dwFlags": 0x420014, "flGravityMultiplier": 1.5, "wCollisionMask": 0x8071})
	ok(still.gravity == 1.5 and still.floor and not still.blown, "flag 0x4: it falls by its multiplier, and has a floor")
	ok(Ragdoll.pull(still, Vector3(9, 0, 0), wind, UP, 0.01) == Vector3.ZERO, "without a hold for the air nothing is added")
	ok(Ragdoll.terms_of({"dwFlags": 0x10, "flGravityMultiplier": 1.0}).gravity == 0.0, "without flag 0x4 it does not fall")
	var held := Ragdoll.terms_of({"dwFlags": 4, "flDragCoeff": 0.1})
	ok(Ragdoll.pull(held, Vector3(10, 0, 0), wind, UP, 0.01).is_equal_approx(Vector3(-10, 0, 0)), "flDragCoeff holds it by the square of its speed")
	ok(Ragdoll.pull(Ragdoll.terms_of({"flDragCoeff": 1.0}), Vector3(1000, 0, 0), wind, UP, 0.1).is_equal_approx(Vector3(-10000, 0, 0)), "and never throws it back")
	ok(Ragdoll.pull(Ragdoll.terms_of({"flAirBuoyancy": 25}), Vector3.ZERO, wind, UP, 0.01) == Vector3(0, 25, 0), "flAirBuoyancy bears it up")
	ok(Ragdoll.pull(Ragdoll.terms_of({"dwFlags": 12}), Vector3.ZERO, wind, UP, 0.01).x > 0.0, "flag 0x8: the wind moves it")
	ok(not Ragdoll.terms_of({"wCollisionMask": 0x8000, "dwFlags": 4}).floor and Ragdoll.terms_of({"wCollisionMask": 0x4000, "dwFlags": 6}).floor,
		"bits 14 and 15 alone meet nothing; one simulated in part keeps its floor")


func _records() -> Dictionary:
	var by := {}
	var blown := 0
	var odd := []
	var all := 0
	for e in s.toc_entries(28):
		var r = JSON.parse_string(s.record_json(int(e.id)))
		if not (r is Dictionary):
			continue
		all += 1
		var t := Ragdoll.terms_of(r)
		by[String(e.name)] = t
		blown += int(t.blown)
		if not int(r.dwFlags) & Ragdoll.FALLS and float(r.flGravityMultiplier) != 0.0:
			odd.append(e.name)
	ok(all >= 200 and blown >= 20, "%d records read, %d of them moved by the wind" % [all, blown])
	ok(odd.is_empty(), "none without flag 0x4 has a fall of its own %s" % [odd])
	ok(by.has("Ragdoll_Ambient") and by.Ragdoll_Ambient.blown and not by.Ragdoll_Ambient_NoWind.blown, "Ragdoll_Ambient goes with the wind, Ragdoll_Ambient_NoWind does not")
	ok(not by.Ragdoll_NoCollision.floor and by.Ragdoll.floor and by.RagdollPartial_NoCollision.floor, "Ragdoll_NoCollision meets no floor, Ragdoll does")
	return by


# Where the middle of a body is some seconds after physics took it, from where it was. `phys`: its terms; `wind`: m/s.
func _after(data: Dictionary, glb: PackedByteArray, phys: Dictionary, wind: Vector3, seconds: float) -> Vector3:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		return Vector3.INF
	var body := doc.generate_scene(state) as Node3D
	root.add_child(body)
	Ragdoll.Cloth.blows = wind
	var skel: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
	var n := Ragdoll.start(skel, data, phys, Vector3.ZERO, {}, Vector3.ZERO)
	await process_frame
	await physics_frame
	var was := _middle(skel)
	for i in int(seconds * Engine.physics_ticks_per_second):
		await physics_frame
	var to := _middle(skel) - was if n > 0 else Vector3.INF
	Ragdoll.Cloth.blows = Vector3.ZERO
	body.queue_free()
	await process_frame
	return to


func _middle(skel: Skeleton3D) -> Vector3:
	var all := skel.find_children("pb_*", "PhysicalBone3D", true, false)
	var sum := Vector3.ZERO
	for pb in all:
		sum += (pb as Node3D).global_position / all.size()
	return sum


func _body(by: Dictionary) -> void:
	var act := -1
	for e in s.toc_entries(1):
		if String(e.name) == "ghost_melee_male_unique_DGN_Scos_JalalsVigil":
			act = int(e.id)
	var app := int(s.actor_animations(act).get("appearance", -1)) if act > 0 else -1
	var data: Dictionary = Ragdoll.read(s, app)
	var glb: PackedByteArray = s.model_glb(app, 0, 0, false) if not data.is_empty() else PackedByteArray()
	if glb.is_empty():
		ok(false, "a ghost of the game has solids to give to physics")
		return
	var phys: Dictionary = Ragdoll.physics(s, act)
	ok(phys.get("rise", 0.0) == 25.0 and phys.gravity == 0.0 and not phys.floor, "a ghost's record: no fall, borne up by 25, no floor")
	var up: Vector3 = await _after(data, glb, phys, Vector3.ZERO, 1.0)
	ok(up.y > 1.5 and up.y < 6.0, "a dead ghost rises (%.2f m in a second)" % up.y)
	var fell: Vector3 = await _after(data, glb, by.Ragdoll, Vector3.ZERO, 1.5)
	ok(fell.y < 0.0 and fell.y > -2.0, "the same body by the record Ragdoll lies on the floor (%.2f m)" % fell.y)
	var through: Vector3 = await _after(data, glb, by.Ragdoll_NoCollision, Vector3.ZERO, 1.5)
	ok(through.y < -3.0, "by Ragdoll_NoCollision it falls through it (%.2f m)" % through.y)
	var loose: Dictionary = (by.Ragdoll_Ambient as Dictionary).merged({"gravity": 0.0}, true)
	var calm: Vector3 = await _after(data, glb, loose, Vector3.ZERO, 1.0)
	var blown: Vector3 = await _after(data, glb, loose, Vector3(5, 0, 0), 1.0)
	ok(blown.x - calm.x > 0.3, "the wind takes one with flag 0x8 along (%.2f m, %.2f in a calm)" % [blown.x, calm.x])
	var not_it: Vector3 = await _after(data, glb, (by.Ragdoll_Ambient_NoWind as Dictionary).merged({"gravity": 0.0}, true), Vector3(5, 0, 0), 1.0)
	ok(absf(not_it.x - calm.x) < 0.1, "and leaves one without it (%.2f m)" % not_it.x)
