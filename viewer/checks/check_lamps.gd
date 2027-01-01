# A check of the lights placed in the world (docs/09_world.md W7b, W7c; lamps.gd): a light's curve, its period, the hours of
# the day, its scale and its fall, and that a frame works out nothing but the few that change. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_lamps.gd -- <game dir> <definitions.json>
extends SceneTree

const Lamps = preload("res://viewer/lamps.gd")
const Weather = preload("res://viewer/weather.gd")
var failed := 0


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func near(a: float, b: float, share := 0.01) -> bool:
	return absf(a - b) <= maxf(absf(b) * share, 1e-5)


static func energy(n: Light3D, d: float) -> float:
	return n.light_energy * pow(d, -float(n.get(&"omni_attenuation" if n is OmniLight3D else &"spot_attenuation")))


static func light(more := {}) -> Dictionary:
	var l := {"type": 1, "position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "color": Color.WHITE, "intensity": 100.0, "radius": 10.0,
		"falloff": 0.785, "hotspot": 0.26, "exponent": 8.0, "bias": 0.0, "affects": 0, "sno": 1, "condition": -1}
	l.merge(more, true)
	return l


func _initialize() -> void:
	create_timer(80.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	_by_hand()
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_lamps: cannot open the game")
		quit(2)
		return
	_by_the_game(s)
	print("check_lamps: %d failed" % failed)
	quit(1 if failed > 0 else 0)


static func _lit(w, l: Dictionary) -> Light3D:
	var n: Light3D = w.world_light(l)
	w.tick(0.0, Vector3.ZERO)
	return n


func _by_hand() -> void:
	var unit := Weather.LIGHT_UNIT * Weather.LAMP_SHARE * Lamps.WORLD_SHARE
	# the fall
	ok(Lamps.falloff(10.0, 0.0) == Vector2(1, 2), "without a bias a light falls as 1 / d^2")
	var f := Lamps.falloff(10.0, 2.0)
	ok(near(f.x * pow(1.0, -f.y), 1.0 / 5.0) and near(f.x * pow(5.0, -f.y), 1.0 / 29.0), "with one as 1 / (d^2 + bias^2), at half the bias and half the radius")
	# the scale
	var w := Lamps.new()
	w.set_weather(0.0, 0.0)
	w.tick(0.0, Vector3.ZERO)
	var weak := w.world_light(light({"intensity": 1.0}))
	ok(weak.light_energy == 0.0, "a new light waits for its turn, dark")
	w.tick(0.0, Vector3.ZERO)
	ok(near(energy(weak, 5.0), unit / 25.0, 0.1), "a weak light: its intensity by the cutscenes' unit, at 5 m")
	var low := energy(weak, 5.0)
	w.set_weather(4.0, 0.0)
	ok(near(energy(weak, 5.0), low), "a new exposure waits for its turn")
	w.tick(0.0, Vector3.ZERO)
	ok(near(energy(weak, 5.0), 16.0 * low, 0.15), "four stops are 16 times the light")
	var last := 0.0
	var least := true
	var under := true
	for i in [1.0, 30.0, 100.0, 400.0, 2000.0, 30000.0, 1e12]:
		var e := energy(_lit(w, light({"intensity": i})), 3.0)
		least = least and e > last
		under = under and e < Lamps.BRIGHTEST * 1.05
		last = e
	ok(least, "400 and more no longer shine alike: each stronger light gives more")
	ok(under, "none gives more than lights.brightest, 3 m from it")
	var burnt := []
	for i in [10.0, 150.0, 2000.0, 14000.0]:
		for r in [0.5, 6.0, 20.0]:
			var n := _lit(w, light({"intensity": i, "radius": r}))
			for d in [0.3, 0.5, 1.0]:
				if d < r and energy(n, d) > Lamps.BRIGHTEST * 1.01:
					burnt.append([i, r, d, snappedf(energy(n, d), 0.01)])
	ok(burnt.is_empty(), "nor beside it, 0.3 to 1 m: %s" % [burnt])
	ok(w.world_light(light({"intensity": 0.0})) == null and w.world_light(light({"type": 0})) == null,
		"none for one never lit, and for a type not drawn")
	var mist = w.world_light(light({"affects": 6}))
	ok(mist is Light3D and mist.light_cull_mask == 0, "one for the fog alone lights the fog and no thing")
	# the hours
	var day := PackedVector2Array([Vector2(0.222, 750), Vector2(0.265, 14000)])     # 1643429
	ok(Lamps.value_at(day, Lamps.day_time(0.265, 0.0)) == 750 and Lamps.value_at(day, Lamps.day_time(0.265, 0.5)) == 14000 \
		and Lamps.value_at(day, Lamps.day_time(0.265, 0.9)) == 750, "a curve that ends by noon comes back in the evening: 750, 14000, 750")
	var whole := PackedVector2Array([Vector2(0, 40), Vector2(0.25, 40), Vector2(0.25, 130), Vector2(0.75, 130), Vector2(0.75, 40), Vector2(1, 40)])
	ok(Lamps.value_at(whole, Lamps.day_time(1.0, 0.1)) == 40 and Lamps.value_at(whole, Lamps.day_time(1.0, 0.6)) == 130 and Lamps.value_at(whole, Lamps.day_time(1.0, 0.8)) == 40,
		"a curve of the whole day is read as it stands, its steps too")
	# the seconds
	ok(near(Lamps.turn_time(4.0, 3.0, Vector2(0, 1)), 1.0 / 3.0), "a curve of 3 s is a third on after 4 s")
	ok(near(Lamps.turn_time(9.5, 10.0, Vector2(0.2, 0.9)), 0.25), "past the loop's end it goes on from the loop's start")
	ok(Lamps.turn_time(50.0, 10.0, Vector2(1, 1)) == 1.0, "a loop of no length stays at its end")
	# who is asked
	var v := Lamps.new()
	var under_root := Node3D.new()
	root.add_child(under_root)
	var wave := PackedVector2Array([Vector2(0, 50), Vector2(0.5, 100), Vector2(1, 50)])
	var dark: Light3D = null
	var first: Light3D = null
	for i in 40:
		var n: Light3D
		if i < 30:
			n = v.world_light(light())
		elif i < 34:
			n = v.world_light(light({"intensities": wave, "period": 10.0, "loop": Vector2(0, 1), "by_day": true}))
		else:
			n = v.world_light(light({"intensities": wave, "period": 2.0, "loop": Vector2(0, 1), "by_day": false, "position": Vector3(500, 0, 0) if i > 37 else Vector3.ZERO}))
			first = n if first == null else first
			dark = n
			if i == 37:
				n.visible = false
		under_root.add_child(n)
	v.tick(0.5, Vector3.ZERO)
	ok(v.asked == 3, "of 40 lights 3 are worked out in a frame: 6 go round, one is hidden and two are 500 m off (%d)" % v.asked)
	var e0 := first.light_energy
	v.tick(0.5, Vector3.ZERO)
	ok(near(first.light_energy / e0, 100.0 / 75.0), "and those follow their curve: 75 after half a second of 2, 100 after one")
	under_root.free()
	v.tick(1.0, Vector3.ZERO)
	v.tidy()
	ok(v.asked == 0 and v.count().all == 0 and v.count().moving == 0, "those of a place left behind are forgotten")


func _by_the_game(s) -> void:
	var r = JSON.parse_string(s.record_json(1643429))
	ok(r is Dictionary and (int(r.tInstanceData.dwFlags) & 0x1000) != 0, "a light definition with its keys at dawn (1643429) has the bit of the day")
	var sets := {}
	for e in s.toc_entries(24):
		sets[String(e.name)] = int(e.id)
	for c in [["Sanctuary_Eastern_Continent_S12_E03 (Lighting)", true], ["Cave_Teg_N_Entrance_SpiritRealm_01 (Lighting_SpiritRealm)", false]]:
		var l: Dictionary = s.marker_sets_layout(PackedInt32Array([sets.get(c[0], 0)]))
		var lights: Array = l.get("lights", [])
		var w := Lamps.new()
		var nodes := Node3D.new()
		root.add_child(nodes)
		var t0 := Time.get_ticks_usec()
		for x in lights:
			var n := w.world_light(x)
			if n != null:
				nodes.add_child(n)
		var t1 := Time.get_ticks_usec()
		var n := w.count()
		ok(lights.size() > 0 and (n.by_day > 0 if c[1] else n.moving > 0), "%s: %d lights, %d by day, %d go round; made in %.2f ms" % [c[0], lights.size(), n.by_day, n.moving, (t1 - t0) / 1000.0])
		nodes.free()
