extends Node3D
## Whether the dead hold together: each foe dies by its own clip, physics takes it as in the game (ragdoll.gd), and after three
## seconds every body is measured against the one it hangs on: how far their joint's place (the record's localFrame2) lies from
## where it was on the other body at the death; the same for a body with no joint that is held to one it touches.
## No window; run it with a fixed step, so three seconds take less.
##   Godot --headless --fixed-fps 60 --path <repo> res://viewer/checks/check_ragdoll.tscn -- <game dir> <definitions.json> [actor ... | list=<file of numbers>] [part=<n>/<of>] [most=<metres>] [ratio=<ragdoll.mass_ratio_most>] [all]
## "all" counts the joints a death lets go too (they lie apart by the record's will).
## With no actors: the foes population.json puts into the first two acts (its zones Frac*, Scos*).
const Ragdoll = preload("res://viewer/ragdoll.gd")
const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
var with_clip := true
const SECONDS := 3.0
const AT_ONCE := 10       # fewer than ragdoll.most, so none is made still
const APART := 40.0       # m between two of them

var st
var most := 0.1           # m a joint may stand open
var let_go := false     # "all"
var found := []           # [worst gap, actor, name, what]
var failed := 0


func _ready() -> void:
	_run.call_deferred()


func _scene(glb: PackedByteArray) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if glb.is_empty() or doc.append_from_buffer(glb, "", state) != OK:
		return null
	return doc.generate_scene(state) as Node3D


func _acts() -> Array:
	var t: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://viewer/population.json"))
	var names := {}
	for z in t.zones:
		if String(z).begins_with("Frac") or String(z).begins_with("Scos"):
			for f in (t.zones[z].packs as Array) + (t.zones[z].wild as Array):
				names.merge(t.families.get(f, {}))
	return st.toc_entries(1).filter(func(e): return names.has(String(e.name))).map(func(e): return int(e.id))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	st = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not st.open(args[0]) or not st.load_definitions(args[1]):
		print("FAIL the game does not open")
		get_tree().quit(1)
		return
	var actors := []
	var part := [0, 1]
	for a in args.slice(2):
		if a.begins_with("part="):
			part = Array(a.substr(5).split("/")).map(func(x): return int(x))
		elif a.begins_with("most="):
			most = float(a.substr(5))
		elif a.begins_with("ratio="):
			Ragdoll.mass_ratio = float(a.substr(6))
		elif a == "noclip":      # without the clip's own speed, to compare
			with_clip = false
		elif a == "all":
			let_go = true
		elif a.begins_with("list="):
			actors.append_array(Array(FileAccess.get_file_as_string(a.substr(5)).split("\n", false)).map(func(x): return int(x)))
		else:
			actors.append(int(a))
	if actors.is_empty():
		actors = _acts()
	seed(1)      # the same joints go each time
	var fight = Combat.new(st)
	var live := []
	var none := 0
	for i in range(int(part[0]), actors.size(), int(part[1])):
		var b := _die(fight, int(actors[i]), live.size())
		if b.is_empty():
			none += 1
		else:
			live.append(b)
		if live.size() >= AT_ONCE:
			await _wait(live)
	await _wait(live)
	found.sort_custom(func(x, y): return x[0] > y[0])
	for f in found:
		var bad: bool = f[0] > most
		failed += int(bad)
		print("%s %.3f m  %d %s: %s" % ["  FAIL" if bad else "  ok  ", f[0], f[1], f[2], f[3]])
	print("check_ragdoll: %d fell by physics, %d come apart by more than %.2f m, %d have no solids or no such death" % [found.size(), failed, most, none])
	get_tree().quit(1 if failed > 0 or found.is_empty() else 0)


func _die(fight, act: int, slot: int) -> Dictionary:
	var info: Dictionary = st.actor_animations(act)
	var app := int(info.get("appearance", -1))
	var an: Dictionary = info.get("animations", {})
	var dd: Dictionary = fight.deaths(an, fight.topology_of(act), act)
	var d: Dictionary = dd.get(-1, {})
	if d.is_empty() or not ((d.fx as Dictionary).get("ragdoll", false) or (d.fx as Dictionary).has("falls")):
		return {}
	var data: Dictionary = Ragdoll.read(st, app)
	var body := _scene(st.model_glb(app, 0, 0, false)) if not data.is_empty() else null
	if body == null:
		return {}
	body.position = Vector3(slot * APART, 0, 0)
	add_child(body)
	var skels := body.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		body.queue_free()
		return {}
	var skel: Skeleton3D = skels[0]
	var player := AnimationPlayer.new()
	body.add_child(player)
	var lib := AnimationLibrary.new()
	var clip = ClipAnim.build(st.animation_clip(int(d.anim), app), body, skel)
	if clip is Array and not clip.is_empty() and clip[0] != null:
		lib.add_animation("death", clip[0])
		player.add_animation_library("", lib)
		player.play("death")
		player.seek(float(d.fx.get("delay", 0.0)) if d.fx.get("ragdoll", false) else float(d.fx.falls), true)
		player.pause()
	var by := {}
	if with_clip and player.has_animation("death"):
		by = {"clip": player.get_animation("death"), "at": float(d.fx.get("delay", 0.0)) if d.fx.get("ragdoll", false) else float(d.fx.falls)}
	var n: int = Ragdoll.start(skel, data, Ragdoll.physics(st, act), Vector3(1, 0, 0.3), d.fx, body.global_position, by)
	if n == 0:
		body.queue_free()
		return {}
	return {"node": body, "skel": skel, "data": data, "actor": act, "sim": skel.get_node_or_null("Ragdoll"), "first": _stands(skel, data)}


# Where the bones with solids are as the body dies.
func _stands(skel: Skeleton3D, data: Dictionary) -> Dictionary:
	var by := {}
	for i in skel.get_bone_count():
		by[int(skel.get_bone_name(i).get_slice("_", 1))] = i
	var out := {}
	for b in data.bones:
		if by.has(int(b.index)):
			out[int(b.index)] = (skel.global_transform * skel.get_bone_global_pose(by[int(b.index)])).orthonormalized()
	return out


func _places(skel: Skeleton3D) -> Dictionary:
	var out := {}
	for pb in skel.find_children("pb_*", "PhysicalBone3D", true, false):
		out[int(String(pb.name).substr(3))] = (pb as Node3D).global_transform.orthonormalized()
	return out


func _wait(live: Array) -> void:
	for f in int(SECONDS * Engine.physics_ticks_per_second) + 2:
		await get_tree().physics_frame
	for b in live:
		_measure(b)
		b.node.queue_free()
	live.clear()
	await get_tree().process_frame


func _measure(b: Dictionary) -> void:
	var now := _places(b.skel)
	var scale: float = absf((b.skel as Skeleton3D).global_transform.basis.get_scale().x)
	var worst := 0.0
	var what := ""
	var gaps := []
	var root := -1
	var alone := 0
	var gone: Dictionary = b.sim.get_meta("loose", {}) if is_instance_valid(b.sim) else {}
	for bone in b.data.bones:
		var i := int(bone.index)
		if not now.has(i):
			continue
		var j: Dictionary = bone.joint
		var on := int(j.get("other", -1))
		var held := "kind %d" % int(j.get("type", -1))
		var at := Vector3.ZERO      # the joint's place in this body's space
		if j.is_empty() or not now.has(on):
			if root < 0:
				root = i
				continue
			var weld: Array = bone.get("weld", [])
			on = int(weld[0]) if not weld.is_empty() else root
			held = "no joint"
			if not let_go and (weld.is_empty() or float(weld[1]) > Rules.num("ragdoll.weld_gap", 0.05)):
				alone += 1      # what stands off, and pieces, fall by themselves
				continue
		else:
			at = (j.frame as Transform3D).origin * scale
			if gone.has(int(j.hash)) and not let_go:
				continue
		var was: Vector3 = (b.first[on] as Transform3D).affine_inverse() * ((b.first[i] as Transform3D) * at)
		gaps.append([((now[on] as Transform3D) * was).distance_to((now[i] as Transform3D) * at), "%d on %d, %s" % [i, on, held]])
	gaps.sort_custom(func(x, y): return x[0] > y[0])
	var few := gaps.slice(0, 4).map(func(g): return "%.3f (%s)" % g)
	found.append([gaps[0][0] if not gaps.is_empty() else 0.0, b.actor, st.sno_name(b.actor), "%d bodies, %d joints let go, %d fall by themselves; %s" % [now.size(), gone.size(), alone, "; ".join(few)]])
