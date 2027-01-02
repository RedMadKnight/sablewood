# The lights of effects (effect_lights.gd, docs/14 E9) and what the world's say besides (lamps.gd, docs/09 W7h).
#   godot --headless --path . --script res://viewer/checks/check_effect_lights.gd -- <game> <definitions> [every n-th definition]
extends SceneTree

const Lights = preload("res://viewer/effect_lights.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const Lamps = preload("res://viewer/lamps.gd")
const Rules = preload("res://viewer/rules.gd")

var _good := 0
var _bad := 0


func _say(ok: bool, what: String) -> void:
	_good += int(ok)
	_bad += int(not ok)
	print("  ok   " if ok else "  FAIL ", what)


func _path(keys: Array) -> Dictionary:
	return {"tHeader": {"tLoopPointStart": 0.0, "tLoopPointEnd": 1.0}, "ptArrayNodes": keys.map(func(k): return {"tTime": k[0], "tValueMin": k[1], "tValueMax": k[1]})}


func _made(strength: Array, more := {}, top := {}) -> Dictionary:
	var li := {"eType": 1.0, "nSystemDuration": 1.0, "flOutroDuration": 0.5, "tStateA": {"pathIntensity": _path(strength), "pathRadius": _path([[0.0, 4.0], [1.0, 8.0]]),
		"pathColor": {"ptArrayNodes": [{"tTime": 0.0, "tValueMin": [255.0, 0.0, 0.0, 255.0]}, {"tTime": 1.0, "tValueMin": [0.0, 0.0, 255.0, 255.0]}]}}}
	return Lights.of_instance(li.merged(more, true)).merged({"most": 0, "priority": 0.0}).merged(top, true)


func _initialize() -> void:
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	var here := func(): return [Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))]
	var m := {"kind": "light", "id": 7, "strong": 1.0, "far": 1.0, "seconds": 0.0}
	var flash = Lights.begin(world, _made([[0.0, 100.0], [1.0, 0.0]]), m, here)
	flash.set_process(false)
	var lamp: Light3D = flash._node
	var first := lamp.light_energy
	flash.step(0.5)
	_say(first > 0.0 and lamp.light_energy < first and flash.position == Vector3(1, 2, 3), "a flash stands at its place and fades by its curve")
	_say(is_equal_approx(lamp.get(&"omni_range"), 6.0) and lamp.light_color.b > 0.4, "its reach and its colour go by theirs")
	flash.step(0.51)
	flash.step(0.51)
	_say(flash.is_queued_for_deletion(), "its curve ends at nothing: it is over after nSystemDuration and its outro")
	var glow = Lights.begin(world, _made([[0.0, 100.0]], {}, {"radius": PackedVector2Array([Vector2(0, 5)])}), m, here)
	glow.set_process(false)
	for i in 100:
		glow.step(0.1)
	var full: float = glow._node.light_energy
	_say(glow._out < 0.0 and full > 0.0, "a steady one shines on")
	glow.let_go()
	glow.step(0.25)
	_say(absf(glow._node.light_energy / full - 0.5) < 0.01, "let go, it goes out over flOutroDuration")
	glow.step(0.3)
	_say(glow.is_queued_for_deletion(), "and is gone")
	var few := []
	for i in 4:
		few.append(Lights.begin(world, _made([[0.0, 100.0]], {}, {"most": 2}), m, here))
	_say(Lights.living() == 2 and few[0].is_queued_for_deletion() and not few[3].is_queued_for_deletion(), "no more than dwMaxInstances at once, the oldest goes")
	for i in 40:
		Lights.begin(world, _made([[0.0, 100.0]], {}, {"priority": 5.0}), m.merged({"id": 100 + i}, true), here)
	_say(Lights.living() == Rules.whole("lights.effects_most", 12), "and no more of all than the rule says")
	_say(Lights.begin(world, _made([[0.0, 100.0]]), m, here) == null, "one of a lower nPriority does not push them out")
	var t := Time.get_ticks_usec()
	for x in Lights._living:
		x._moves = false      # (as nine of ten)
		for i in 1000:
			x.step(0.0)
	print("  cost: %.1f us a light a frame" % ((Time.get_ticks_usec() - t) / 1000.0 / Lights.living()))
	for x in Lights._living:
		x.queue_free()
	_say(Lights.of_instance({"eType": 1.0, "tStateA": {"pathIntensity": _path([[0.0, 0.0]])}}).is_empty(), "one that never shines is none")
	_kinds()
	_hours(world)
	var a := OS.get_cmdline_user_args()
	if a.size() > 1:
		_records(a)
	print("check_effect_lights: %d passed, %d failed" % [_good, _bad])
	quit(1 if _bad else 0)


func _kinds() -> void:
	var body := MeshInstance3D.new()
	var up := Node3D.new()
	up.add_child(body)
	Lamps.mark(up, Lamps.LIVING)
	var on := func(affects: int) -> bool: return Lamps.lit_by(affects) & body.layers != 0
	_say(on.call(0) and not on.call(1) and on.call(2) and not on.call(3) and not on.call(5) and not on.call(6), "a monster is lit by what lights all or the monsters alone")
	Lamps.mark(up, Lamps.HEROES)
	_say(body.layers == Lamps.LIVING, "(marked once)")
	up.free()


func _hours(world: Node3D) -> void:
	var w := Lamps.new()
	w.set_weather(1.0, 0.5)
	var l := {"type": 1, "intensity": 100.0, "radius": 5.0, "bias": 0.0, "falloff": 0.5, "hotspot": 0.3, "color": Color.WHITE, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}
	var day = w.world_light(l.merged({"hours": 1}))
	var night = w.world_light(l.merged({"hours": 2}))
	var grows = w.world_light(l.merged({"period": 2.0, "loop": Vector2(0, 1), "by_day": false, "radii": PackedVector2Array([Vector2(0, 2), Vector2(1, 6)])}))
	for n in [day, night, grows]:
		world.add_child(n)
	_say(day.get_child(0).visible and not night.get_child(0).visible, "by day the lights of the day are lit")
	w.set_weather(1.0, 0.95)
	_say(not day.get_child(0).visible and night.get_child(0).visible, "by night those of the night")
	w.set_weather(1.0, -1.0)
	_say(night.get_child(0).visible, "a film's weather does not move the clock")
	w.tick(0.5, Vector3.ZERO)
	w.tick(0.5, Vector3.ZERO)
	_say(is_equal_approx(grows.get(&"omni_range"), 4.0), "a radius that changes does (%.2f of 4)" % grows.get(&"omni_range"))


func _records(a: PackedStringArray) -> void:
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	var every := maxi(1, int(a[2]) if a.size() > 2 else 8)
	var n := {"read": 0, "flash": 0, "goes on": 0, "not drawn": 0, "flicker": 0, "limited": 0}
	var i := 0
	for e in st.toc_entries(23):
		i += 1
		if i % every:
			continue
		var d := MoreEffects.read(st, {"kind": "light", "id": int(e.id)})
		if d.is_empty():
			n["not drawn"] += 1
			continue
		n.read += 1
		n["flash" if d.flash else "goes on"] += 1
		n.flicker += int(d.flicker != Vector2.ZERO)
		n.limited += int(int(d.most) > 0)
	print("  definitions: ", n)
	_say(n.read > 20 * n["not drawn"], "nearly every definition gives a light")
	var found := 0
	var lit := 0
	i = 0
	for e in st.toc_entries(14):
		i += 1
		if i % (every * 8):
			continue
		var rec = JSON.parse_string(st.record_json(int(e.id))) if st.record_json(int(e.id)).contains("TriggerEventAddObject") else null
		for p in rec.get("ptEffects", []) if rec is Dictionary else []:
			for ev in p.get("tMsgTriggeredEvents", {}).get("ptTriggerEvent", []):
				var m := MoreEffects.of_event(ev)
				if m.get("kind", "") == "light":
					found += 1
					lit += int(not MoreEffects.read(st, m).is_empty())
	print("  events with a light in every %d-th group: %d, read %d" % [every * 8, found, lit])
	_say(found > 0 and lit * 10 >= found * 9, "the events' lights are read")
