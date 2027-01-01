# A check of the cloths by their records (cloth_modifier.gd _terms, sw_pose.h cloth_tune; docs/07 A10d): the module and the script do
# the same by every term, and pieces of the game's models keep together, come to rest and answer to their fields. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_cloth_terms.gd -- <game dir> <definitions.json> [model ...]
extends SceneTree

const Cloth = preload("res://viewer/cloth_modifier.gd")
const Body = preload("res://viewer/hero_body.gd")
const MODELS := [2508544]      # the helm whose mail has the softest threads; the rest by name
const NAMES := ["npcF_tega_guard_01_LEG", "necM_dlux100_HLM", "rogM_stor268_TRS", "twoHandScythe_base02", "mnt_amor63_horse", "druM_stor151_LEG", "sorM_stor173_TRS"]
const TURNED := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))      # Z up to the engine's Y up
var failed := 0
var s


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(112.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_cloth_terms: cannot open the game")
		quit(2)
		return
	Cloth.seconds = 1.0 / 60.0
	var ids: Array = Array(args.slice(2)).map(func(x): return int(x))
	if ids.is_empty():
		ids = MODELS.duplicate()
		for e in s.toc_entries(9):
			if NAMES.has(String(e.name)):
				ids.append(int(e.id))
	var pieces := []
	for id in ids:
		var info: Dictionary = s.model_info(id)
		for c in Body.cloth_of(s, info):
			pieces.append([c[0], c[1], info, String(s.sno_info(id).get("name", "")) + ":" + String(c[0].name)])
	ok(pieces.size() >= 8 or args.size() > 2, "%d pieces of %d models" % [pieces.size(), ids.size()])
	_same(pieces)
	_real(pieces)
	_fields(pieces)
	print("check_cloth_terms: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _skeleton(info: Dictionary) -> Skeleton3D:
	var skel := Skeleton3D.new()
	var at := []
	for b in info.skeleton:
		var n := skel.add_bone("bone_%d" % skel.get_bone_count())
		at.append(Transform3D(Basis(b.rotation), b.position))
		var p := int(b.parent)
		if p >= 0 and p < n:
			skel.set_bone_parent(n, p)
		skel.set_bone_rest(n, ((at[p] as Transform3D).affine_inverse() if p >= 0 and p < n else Transform3D.IDENTITY) * at[n])
	skel.reset_bone_poses()
	skel.basis = TURNED
	root.add_child(skel)
	return skel


func _piece(p: Array, tuning := {}, more := {}) -> Array:
	var skel := _skeleton(p[2])
	var m = Cloth.new()
	m.setup((p[0] as Dictionary).merged(more, true), skel, (p[1] as Dictionary).merged(tuning, true))
	skel.add_child(m)
	return [skel, m]


# One step, from the animation's pose as in play: the engine takes back what the modifiers did to the bones after each frame.
func _step(a: Array, turn := 0.0) -> void:
	var skel: Skeleton3D = a[0]
	skel.reset_bone_poses()
	if turn != 0.0 and skel.get_bone_count() > 1:
		skel.set_bone_pose_rotation(1, skel.get_bone_rest(1).basis.get_rotation_quaternion() * Quaternion(Vector3(1, 0, 0), turn))
	a[1]._process_modification()


func _run(skel: Skeleton3D, i: int) -> void:      # 6 m/s round a bend
	var t := i / 60.0 * 1.5
	skel.transform = Transform3D(Basis(Vector3.UP, t) * TURNED, Vector3(sin(t) * 4.0, 0, cos(t) * 4.0))


# The same piece by the module and by the script, with every term at work and a plane under it.
func _same(pieces: Array) -> void:
	var worst := 0.0
	var moved := 0.0
	var ours := 0
	Cloth.blows = Vector3(2, 0, 1)
	for p in pieces.slice(0, 6):
		var low := INF
		for b in p[0].bind:
			low = minf(low, (b as Vector3).z)
		var terms := {"flBlendHertz": 1.5, "flBlendDampingRatio": 0.7, "flBlendHertzAdd": 1.0, "flAnimBlendFraction": 0.2, "flBoneTrackingFactor": 0.3, "flActorTrackingFactor": 0.4,
			"flLiftFactor": 0.5, "flWindFactor": 0.3, "flSkinOffset": 0.1, "flSkinExponent": 1.5, "flSkinStiffness": 0.5, "flFrictionScale": 1.0, "vSelfWind": [-2, 0, 0],
			"tSelfWindAmplitudeRange": [1, 1], "tSelfWindFrequencyRange": [0.5, 0.5]}
		var planes := {"planes": [{"bone": 0, "position": Vector3(0, 0, low - 0.01), "rotation": Quaternion.IDENTITY, "friction": 0.2}]}
		var a := _piece(p, terms, planes)
		var b := _piece(p, terms, planes)
		a[1]._native = false
		for i in 120:
			for k in [a, b]:
				_run(k[0], i)
				_step(k, 0.3 * sin(i * 0.1))
			var x: PackedVector3Array = a[1].particles()
			var y: PackedVector3Array = b[1].particles()
			for v in x.size():
				worst = maxf(worst, x[v].distance_to(y[v]))
				moved = maxf(moved, x[v].distance_to(p[0].bind[v]))
		ours += int(b[1]._native is Object)
		a[0].free()
		b[0].free()
	Cloth.blows = Vector3.ZERO
	ok(ours == mini(6, pieces.size()), "%d pieces are the module's" % ours)
	ok(worst < 0.005 and moved > 0.05, "module and script %.5f m apart at most, where the cloth went %.2f m" % [worst, moved])


func _real(pieces: Array) -> void:
	var longest := 0.0
	var restless := 0.0
	var bad := []
	for p in pieces:
		var a := _piece(p)
		var c: Dictionary = p[0]
		var was := PackedVector3Array()
		for i in 420:
			if i < 200:
				_run(a[0], i)
			_step(a)
			var x: PackedVector3Array = a[1].particles()
			if not Array(x).all(func(v): return (v as Vector3).is_finite()):
				bad.append(p[3])
				break
			var most := 0.0
			for k in (c.lengths as PackedFloat32Array).size():
				if c.kinds[k] < 2 and c.lengths[k] > 0.01 and i > 20:
					most = maxf(most, x[c.constraints[k * 2]].distance_to(x[c.constraints[k * 2 + 1]]) / c.lengths[k])
			if most > 2.0 and not bad.has(p[3]):
				bad.append(p[3])
			longest = maxf(longest, most)
			if i == 419:
				for v in x.size():
					restless = maxf(restless, x[v].distance_to(was[v]) * 60.0)
			was = x.duplicate()
		a[0].free()
	ok(bad.is_empty(), "no thread of %d pieces twice as long in a run at 6 m/s (%.2f at most) %s" % [pieces.size(), longest, bad])
	ok(restless < 0.25, "after it they rest (%.3f m/s)" % restless)


# The middle of the bones that go by the free particles after `frames`, the piece standing.
func _middle(p: Array, tuning: Dictionary, frames := 150, more := {}) -> Vector3:
	var a := _piece(p, tuning, more)
	for i in frames:
		_step(a)
	var sum := Vector3.ZERO
	var n := 0
	for v in (p[0].follower as PackedInt32Array).size():
		if p[0].inv_mass[v] > 0.0 and p[0].follower[v] >= 0:
			var b: int = a[1]._bone(p[0].follower[v])
			sum += a[0].get_bone_global_pose(b).origin if frames > 0 else p[0].bind[v]
			n += 1
	a[0].free()
	return sum / maxi(n, 1)


func _fields(pieces: Array) -> void:
	var p: Array = pieces[0]
	for q in pieces:      # the one with the most free particles
		if int(q[0].vertices) - int(q[0].kinematic) > int(p[0].vertices) - int(p[0].kinematic):
			p = q
	var bare := [p[0].merged({"capsules": [], "anim": PackedFloat32Array(), "planes": []}, true), p[1], p[2], p[3]]
	var calm := {"vSelfWind": [0, 0, 0], "tSelfWindAmplitudeRange": [0, 0], "flLiftFactor": 0.0, "flBlendHertz": 0.0, "flBlendHertzAdd": 0.0, "flAnimBlendFraction": 0.0,
		"flSkinStiffness": 0.0, "vGravity": [0, 0, -20], "flWindFactor": 0.3, "flWorldWindStrength": 1.0, "flDensity": 2.0, "fIsStatic": 0}
	var home := _middle(bare, calm, 0)
	var hung := _middle(bare, calm)
	ok(hung.distance_to(home) > 0.02, "%s hangs %.3f m from its place at rest by its fall alone" % [p[3], hung.distance_to(home)])
	var drawn := _middle(bare, calm.merged({"flBlendHertz": 4.0, "flBlendDampingRatio": 0.7}, true))
	ok(drawn.distance_to(home) < hung.distance_to(home) * 0.7, "flBlendHertz draws it back to the animation (%.3f m)" % drawn.distance_to(home))
	var wholly := _middle(bare, calm.merged({"flAnimBlendFraction": 1.0}, true))
	ok(wholly.distance_to(home) < 0.001, "flAnimBlendFraction 1 is the animation (%.4f m)" % wholly.distance_to(home))
	ok(_middle(bare, calm.merged({"fIsStatic": 1}, true)).distance_to(home) < 0.001, "fIsStatic stands still")
	var own := _middle(bare, calm.merged({"vSelfWind": [-4, 0, 0]}, true))
	ok(own.x < hung.x - 0.01, "vSelfWind blows it along (%.3f m)" % (own.x - hung.x))
	Cloth.blows = Vector3(6, 0, 0)
	var full := _middle(bare, calm)
	var half := _middle(bare, calm.merged({"flWorldWindStrength": 0.3}, true))
	var none := _middle(bare, calm.merged({"flWorldWindStrength": 0.0}, true))
	var heavy := _middle(bare, calm.merged({"flDensity": 8.0}, true))
	Cloth.blows = Vector3.ZERO
	ok(full.distance_to(hung) > half.distance_to(hung) and half.distance_to(hung) > 0.005 and none.distance_to(hung) < 0.002,
		"flWorldWindStrength: its share of the weather's wind (%.3f, %.3f, %.3f m)" % [full.distance_to(hung), half.distance_to(hung), none.distance_to(hung)])
	ok(heavy.distance_to(hung) < full.distance_to(hung) * 0.7, "flDensity: the heavier goes less with it (%.3f m)" % heavy.distance_to(hung))
	var low := INF
	for v in p[0].bind:
		low = minf(low, (v as Vector3).z)
	var on := {"planes": [{"bone": 0, "position": Vector3(0, 0, low + 0.1), "rotation": Quaternion.IDENTITY, "friction": 0.2}]}
	var a := _piece(bare, calm, on)
	for i in 150:
		_step(a)
	var under := 0.0
	var x: PackedVector3Array = a[1].particles()
	for v in x.size():
		if p[0].inv_mass[v] > 0.0:
			under = maxf(under, low + 0.1 - x[v].z)
	a[0].free()
	ok(under < 0.02, "a plane holds it up (%.3f m under it at most)" % under)
	var t := Cloth.tuning_of({"tClothTuning": {"flDensity": 3}, "flWorldWindStrength": 0.5})
	ok(t.get("flDensity") == 3 and t.get("flWorldWindStrength") == 0.5, "the wind's fields that stand beside the tuning come with it")
