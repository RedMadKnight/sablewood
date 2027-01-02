extends SceneTree
# What hangs and sways (viewer/hanging.gd; docs/10 "What hangs"): every actor whose physics holds it all the time.
#   Godot --headless --path . --script res://viewer/checks/check_hanging.gd -- <game dir> <definitions.json> [every n-th]
const Hanging = preload("res://viewer/hanging.gd")
const Cloth = preload("res://viewer/cloth_modifier.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const ACTORS := 1              # CoreTOC group of actors
var bad := 0
var good := 0


func _say(ok: bool, text: String) -> void:
	good += int(ok)
	bad += int(not ok)
	print("%s: %s" % ["ok" if ok else "FAIL", text])


func _init() -> void:
	_run.call_deferred()


# The skeleton of a model's record, stood up as the game's models are (Z up there).
func _skeleton(info: Dictionary) -> Skeleton3D:
	var skel := Skeleton3D.new()
	var n := 0
	for b in info.get("skeleton", []):
		skel.add_bone("bone_%d" % n)
		n += 1
	n = 0
	for b in info.get("skeleton", []):
		var t := Transform3D(Basis((b.rotation as Quaternion).normalized()), b.position)
		if int(b.parent) >= 0:
			skel.set_bone_parent(n, int(b.parent))
		skel.set_bone_rest(n, t)
		skel.set_bone_pose(n, t)
		n += 1
	skel.rotation = Vector3(-PI / 2, 0, 0)
	return skel


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	var every := maxi(1, int(a[2]) if a.size() > 2 else 1)
	var found := []
	var i := 0
	for e in st.toc_entries(ACTORS):
		if not String(e.name).to_lower().contains("lantern") and not String(e.name).to_lower().contains("chime") and not String(e.name).to_lower().contains("dyn") and not String(e.name).to_lower().contains("banner"):
			continue
		i += 1
		if i % every != 0:
			continue
		var d := Hanging.read(st, int(e.id))
		if not d.is_empty():
			found.append([e, d])
	_say(found.size() > 0, "%d of %d things by these names hang" % [found.size(), i])
	Cloth.seconds = 1.0 / 60.0
	var settled := []
	var windy := 0
	var moved := 0
	var calm := 0
	var chains := 0
	var ropes := 0
	var clothed := 0
	var points := 0
	var spent := 0
	var steps := 0
	var longest := [0.0, ""]
	var strayed := [0.0, ""]
	var wrong := 0
	for f in found:
		var d: Dictionary = f[1]
		var name := "%d %s" % [int(f[0].id), f[0].name]
		var pieces: Array = HeroBody.load_cloth(st, [{"appearance": int(d.appearance)}])[0]
		clothed += int(not pieces.is_empty())
		if (d.chain as Dictionary).is_empty():
			if pieces.is_empty():
				print("   nothing to sway: ", name)
			continue
		var skel := _skeleton(st.model_info(int(d.appearance)))
		root.add_child(skel)
		var s = Hanging.Sway.new()
		s.hang(d, skel)
		s.active = false
		skel.add_child(s)
		for b in d.chain.follower:
			wrong += int(b >= skel.get_bone_count())
		chains += 1
		ropes += int(Array(d.chain.inv_mass).count(0.0) > 3)
		points += int(d.chain.vertices)
		Cloth.blows = Vector3.ZERO
		for k in 900:
			s._process_modification()
		var was: PackedVector3Array = s.particles()
		for v in was.size():
			settled.append([was[v].distance_to(d.chain.bind[v]), name])
		Cloth.blows = Vector3(4, 0, 0)
		Cloth.spent = 0
		var most := 0.0
		for k in 600:
			s._process_modification()
			var now: PackedVector3Array = s.particles()
			for v in now.size():
				most = maxf(most, now[v].distance_to(was[v]))
			for c in d.chain.lengths.size():
				var len: float = now[d.chain.constraints[c * 2]].distance_to(now[d.chain.constraints[c * 2 + 1]])
				if len - d.chain.lengths[c] > longest[0]:
					longest = [len - d.chain.lengths[c], name]
		spent += Cloth.spent
		steps += 600
		var b0: int = d.chain.follower[0]
		if skel.get_bone_global_pose(b0).origin.distance_to(s.particles()[0]) > strayed[0]:
			strayed = [skel.get_bone_global_pose(b0).origin.distance_to(s.particles()[0]), name]
		if d.physics.blown and float(d.wind) >= 0.1:
			windy += 1
			moved += int(most > 0.005)
			if most <= 0.005:
				print("   still in the wind: ", name, " ", most, " wind ", d.wind)
		Cloth.blows = Vector3.ZERO
		for k in 1800:
			s._process_modification()
		var last: PackedVector3Array = s.particles()
		s._process_modification()
		var stirs := 0.0
		for v in last.size():
			stirs = maxf(stirs, last[v].distance_to(s.particles()[v]))
		calm += int(stirs < 0.0005)
		if stirs >= 0.0005:
			print("   still moving: ", name, " ", stirs)
		root.remove_child(skel)
		skel.free()
	settled.sort_custom(func(x, y): return x[0] > y[0])
	var told := {}
	for x in settled:
		if told.size() < 14 and not told.has(x[1]):
			told[x[1]] = snappedf(x[0], 0.01)
	print("furthest from the pose at rest without a wind, m: ", told)
	if chains > 0:
		print("the middle point: %.3f m; %d things, %d of them held at more than one place, %d points, %d with cloth" % [settled[settled.size() / 2][0], chains, ropes, points, clothed])
		_say(wrong == 0, "their bones are the model's")
		_say(moved >= windy * 0.9, "%d of %d the wind has a tenth's hold of sway in 4 m/s" % [moved, windy])
		_say(longest[0] < 0.05, "no distance in them grows by more than %.3f m (%s)" % longest)
		_say(strayed[0] < 0.001, "the bones stand where the points are")
		_say(calm >= chains * 0.95, "%d of %d are still again half a minute after the wind" % [calm, chains])
		print("cost: %.1f us a thing in a step" % (float(spent) / steps))
	print("hanging: %d passed, %d failed" % [good, bad])
	quit(1 if bad else 0)
