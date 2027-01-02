# The cloth's other terms (docs/07 A10e): the two events, and what a look says for a clip, a mount and a figure seen near.
#   godot --headless --path . --script res://viewer/checks/check_cloth_events.gd -- <game> <definitions> [every n-th group]
extends SceneTree

const BodyEvents = preload("res://viewer/body_events.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const TYPES := ["TriggerEventChangeClothParameters", "TriggerEventRelaxCloth"]
const CAPE := "barM_base03_TRS"                       # the piece the barbarian's leap names
const LEAP := "Barb_2HD_attk_leap_pp_Start"

var _good := 0
var _bad := 0


func _say(ok: bool, what: String) -> void:
	_good += int(ok)
	_bad += int(not ok)
	print("  ok   " if ok else "  FAIL ", what)


func _initialize() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	_events(st, maxi(1, int(a[2]) if a.size() > 2 else 1))
	await _moves(st)
	print("check_cloth_events: %d passed, %d failed" % [_good, _bad])
	quit(1 if _bad else 0)


func _id(st, group: int, name: String) -> int:
	for e in st.toc_entries(group):
		if String(e.name) == name:
			return int(e.id)
	return -1


func _walk(v, out: Array) -> void:
	if v is Array:
		for x in v:
			_walk(x, out)
	elif v is Dictionary:
		if String(v.get("__type", "")) in TYPES:
			out.append(v)
		for x in v.values():
			if x is Array or x is Dictionary:
				_walk(x, out)


func _events(st, every: int) -> void:
	var n := {"cloth": 0, "relax": 0, "named": 0, "own back": 0, "over": 0, "not read": 0, "bad": 0}
	var i := 0
	for e in st.toc_entries(14):
		i += 1
		if i % every:
			continue
		var text: String = st.record_json(int(e.id))
		if not (text.contains("ClothParameters\"") or text.contains("RelaxCloth\"")):
			continue
		var all := []
		_walk(JSON.parse_string(text), all)
		for ev in all:
			var m := MoreEffects.of_event(ev)
			if m.is_empty():
				n.bad += 1
				continue
			n[m.kind] += 1
			if m.kind == "relax":
				n.bad += int(int(m.steps) < 0)
				continue
			var d := MoreEffects.read(st, m)
			n["not read"] += int(d.is_empty())
			n["named"] += int(int(m.piece) != 0)
			n["over"] += int(not m.over.is_empty())
			n["own back"] += int(int(m.id) == 0 and m.over.is_empty())
	print("  events: ", n)
	_say(n.cloth > 0 and n.bad == 0, "every one is known")
	_say(n["not read"] * 10 < n.cloth, "their terms are read (%d name a record there is not)" % n["not read"])


func _moves(st) -> void:
	var app := _id(st, 9, CAPE)
	var pieces: Array = HeroBody.load_cloth(st, [{"appearance": app}])[0]
	var ev := []
	_walk(JSON.parse_string(st.record_json(_id(st, 14, LEAP))), ev)
	var m := MoreEffects.of_event(ev[0])
	_say(pieces.any(func(pc): return int(pc[0].get("piece", 0)) == int(m.piece)), "the leap's event names the cape of %s" % CAPE)
	var c: Dictionary = pieces.filter(func(pc): return int(pc[0].get("piece", 0)) == int(m.piece))[0][0]
	print("  %s: clips with terms of their own %d, mounts %s, fine %s" % [CAPE, (c.get("by_clip", {}) as Dictionary).size(), str((c.get("mounted", {}) as Dictionary).keys()), c.has("fine")])
	var body := Node3D.new()
	root.add_child(body)
	var model := HeroBody.scene_of(st.model_glb(app, 0, 0))
	body.add_child(model)
	var skel: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var player := AnimationPlayer.new()
	body.add_child(player)
	var lib := AnimationLibrary.new()
	var still := Animation.new()
	still.length = 60.0
	var own := still.duplicate()
	var clips: Dictionary = c.get("by_clip", {})
	if clips.is_empty():      # (ours, where the look names none)
		clips = {1: {"tuning": MoreEffects.read(st, m).tuning, "blend": 0.1}}
		c["by_clip"] = clips
	own.set_meta("sno", clips.keys()[0])
	lib.add_animation("still", still)
	lib.add_animation("own", own)
	player.add_animation_library("", lib)
	player.play("still")
	var mods := []
	for pc in pieces:
		var x = Cloth.new()
		x.setup(pc[0], skel, pc[1])
		skel.add_child(x)
		mods.append(x)
	var cape = mods.filter(func(x): return int(x.cloth.get("piece", 0)) == int(m.piece))[0]
	Cloth.seconds = 1.0 / 60.0
	for i in 60:
		await process_frame
	_say(cape.retunes == 0, "nothing told: nothing changes")
	var mine: Dictionary = cape._base
	var d := MoreEffects.read(st, m)
	_say(BodyEvents.to_cloth(body, m, d) == 1, "the event reaches the one piece it names")
	for i in 3:
		await process_frame
	var half: float = cape._now.flDampingFactor
	print("  damping %.2f -> %.2f, after 3 of %d steps %.2f" % [mine.flDampingFactor, d.tuning.flDampingFactor, roundi(float(m.seconds) * 60.0), half])
	for i in 20:
		await process_frame
	_say(cape._now == d.tuning, "over its time it goes by the new terms")
	_say(cape._native is Object or not ClassDB.class_exists("SwPose"), "the native step takes them under way")
	BodyEvents.to_cloth(body, m.merged({"id": 0, "over": {}}, true), {"nothing": true})
	for i in 20:
		await process_frame
	_say(cape._now == mine, "without a record it has its own back")
	BodyEvents.to_cloth(body, m.merged({"id": 0, "over": {"flBlendHertz": 10.0}}, true), {"nothing": true})
	for i in 20:
		await process_frame
	_say(float(cape._now.flBlendHertz) == 10.0 and cape._now.flDampingFactor == mine.flDampingFactor, "an override alone changes its one number")
	cape.tell(null, 0.0)
	await process_frame
	await process_frame
	player.play("own")
	for i in 40:
		await process_frame
	_say(cape._now == clips.values()[0].tuning, "a clip the look names brings its terms")
	player.play("still")
	for i in 40:
		await process_frame
	_say(cape._now == mine, "and takes them away with it")
	# the cloth settles at once: after a turn of the body it lies as it would after seconds
	var far := func(p: PackedVector3Array, q: PackedVector3Array) -> float:
		var most := 0.0
		for i in p.size():
			most = maxf(most, p[i].distance_to(q[i]))
		return most
	for i in 300:
		await process_frame
	var rest: PackedVector3Array = cape.particles()
	cape.reset()
	await process_frame
	var fresh: PackedVector3Array = cape.particles()
	var t := Cloth.spent
	for x in mods:
		x.reset()
	BodyEvents.to_cloth(body, {"kind": "relax", "steps": 100}, {})
	var frames := 0
	while mods.any(func(x): return x._rests > 0) and frames < 200:
		await process_frame
		frames += 1
	t = Cloth.spent - t
	var now: PackedVector3Array = cape.particles()
	print("  from rest: put there %.3f m, relaxed by 100 steps %.3f m; %.1f ms in %d frames for %d pieces" % [far.call(fresh, rest), far.call(now, rest), t / 1000.0, frames, mods.size()])
	_say(far.call(now, rest) < 0.5 * far.call(fresh, rest) + 0.005, "relaxed, it lies near where it comes to rest")
	Cloth.seconds = 0.0
