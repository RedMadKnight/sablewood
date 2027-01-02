extends RefCounted
# Crowds (docs/14 "Crowds"): CrowdDefinition (group 172) names its people (templates, group 173) and where they stand
# (placements, group 174). Named by a TriggerEventAddObject: of a cutscene (igc_player.gd), or of an effect group that
# stands in the world (the layout's `crowds`, scenes.gd).
#   CrowdTemplatesDefinition.templateActors[]: actor, its own place (unk_bc55e69), animationSet + power + animationPermutation
#     (the clip), animationStartTime (s), animationSpeedScale, randomSeed.
#   CrowdDefinition.placements[]: {placement, offset}; CrowdPlacementsDefinition.actorInstances[]: {templateActorIndex, position}.
# All bodies of one template have one clip, one start and one speed: one skeleton poses them all. The bodies nearest to the
# camera are skinned meshes on it; the others are instanced (MultiMesh) in the pose the clip begins with.

const Rules = preload("res://viewer/rules.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const OneSkeleton = preload("res://viewer/one_skeleton.gd")
const PoseFollower = preload("res://viewer/pose_follower.gd")
const Reading = preload("res://viewer/reading.gd")
const NpcDyes = preload("res://viewer/npc_dyes.gd")

const GROUP := 172
const NEUTRAL := 42754      # AnimKey_Neutral


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _record(st, id: int) -> Dictionary:
	var r = JSON.parse_string(st.record_json(id)) if id > 0 else null
	return r if r is Dictionary else {}


static func _place(t) -> Transform3D:
	if not (t is Dictionary):
		return Transform3D.IDENTITY
	var q: Dictionary = t.get("q", {})
	var wp: Array = t.get("wp", [0, 0, 0])
	return Transform3D(Basis(Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1))).normalized()),
		Vector3(float(wp[0]), float(wp[1]), float(wp[2])))


## Who stands where: {"name", "kinds": [the template actors], "bodies": [[number of its kind, its place], …]}. The kinds nobody
## uses are left empty. HYPOTHESIS: `templates` alone (lowSpecTemplates and lowSpecPlacements are empty in all the files).
static func layout(st, crowd: int) -> Dictionary:
	var c := _record(st, crowd)
	var kinds: Array = _record(st, _sno(c.get("templates"))).get("templateActors", [])
	var bodies := []
	for p in c.get("placements", []):
		var off := _place(p.get("offset"))
		for b in _record(st, _sno(p.get("placement"))).get("actorInstances", []):
			var k := int(b.get("templateActorIndex", -1))
			if k >= 0 and k < kinds.size():
				bodies.append([k, off * _place(b.get("position")) * _place(kinds[k].get("unk_bc55e69"))])
	return {"name": String(st.sno_info(crowd).get("name", "")), "kinds": kinds, "bodies": bodies}


## The clip a template names: [animation, permutation], [-1, 0] when there is none. A set without the power (the set of
## IGC_AQS_CrowdTemplates_3100 has no AnimKey_IGC_AQS_Crowd_Idle_01): the actor's own AnimKey_Neutral (HYPOTHESIS).
## HYPOTHESIS: a permutation past the last goes round (many templates name number 1 of a clip that has one).
static func clip_of(st, kind: Dictionary, female: bool) -> Array:
	var anim := -1
	var power := _sno(kind.get("power"))
	for e in _record(st, _sno(kind.get("animationSet"))).get("ptPowerEntryList", []):
		if _sno(e.get("snoPower")) == power:
			anim = _sno(e.get("snoFemaleOverrideAnim")) if female and _sno(e.get("snoFemaleOverrideAnim")) > 0 else _sno(e.get("snoAnim"))
			break
	if anim <= 0:
		anim = int((st.actor_animations(_sno(kind.get("actor"))).get("animations", {}) as Dictionary).get("AnimKey_Neutral", -1))
	if anim <= 0:
		return [-1, 0]
	var n := (_record(st, anim).get("ptPermutations", []) as Array).size()
	return [anim, int(kind.get("animationPermutation", 0)) % maxi(n, 1)]


## Worker: all a crowd is made of; `glb` gives a model's bytes by its appearance and, of a dressed part, npc_dyes.gd's entry (kept on the disk by the caller). `made`:
## appearance -> its scene; the kinds, and the crowds of one film, share heads, robes and bodies.
static func read(st, crowd: int, glb: Callable, made := {}) -> Dictionary:
	var out := layout(st, crowd)
	var used := {}
	for b in out.bodies:
		used[int(b[0])] = true
	var kinds := []
	var scene := func(app: int, part := {}) -> PackedScene:
		var key := "%d%s" % [app, NpcDyes.key_of(part) if not part.is_empty() else ""]
		if not made.has(key):
			made[key] = _packed(glb.call(app, part))
		return made[key]
	for i in (out.kinds as Array).size():
		var k: Dictionary = out.kinds[i]
		var actor := _sno(k.get("actor"))
		if not used.has(i) or actor <= 0:
			kinds.append({})
			continue
		var app := int(st.actor_animations(actor).get("appearance", -1))
		var looks := int((st.npc(actor, 0) as Dictionary).get("looks", 1))
		# HYPOTHESIS: the seed picks one of the looks a townsperson of this kind may have; how the game's draw goes from
		# the seed to the look is not in the files. Ours: the rest of the division.
		var look := posmod(int(k.get("randomSeed", 0)), maxi(looks, 1))
		var parts := NpcDyes.dress(st, actor, look).map(func(p): return scene.call(int(p.appearance), p))
		var female := int(_record(st, actor).get("eGender", 0)) == 1 or String(st.sno_info(app).get("name", "")).begins_with("npcF")
		var clip := clip_of(st, k, female)
		kinds.append({"actor": actor, "app": app, "model": scene.call(app), "parts": parts,
			"anim": clip[0], "clip": st.animation_clip(clip[0], app, clip[1]) if clip[0] > 0 else {},
			"start": float(k.get("animationStartTime", 0.0)), "speed": float(k.get("animationSpeedScale", 1.0))})
	out.kinds = kinds
	return out


# A model's scene from its bytes, made on the worker (as scenes.gd _packed), in model space (Z up).
static func _packed(glb: PackedByteArray) -> PackedScene:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if glb.is_empty() or doc.append_from_buffer(glb, "", state) != OK:
		return null
	var s := doc.generate_scene(state)
	if s == null:
		return null
	for c in s.get_children():
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	var out := PackedScene.new()
	var ok := out.pack(s) == OK
	s.free()
	return out if ok else null


## Main thread: the crowd as a node; `dress` is given each model (its textures and materials: the caller's own).
static func build(data: Dictionary, dress := Callable()) -> Crowd:
	var c := Crowd.new()
	c.name = "Crowd_" + String(data.get("name", ""))
	c.setup(data, dress)
	return c


# A crowd that stands in the world: read (on the worker) and made when it is first to be seen.
class Place extends Node3D:
	var crowd := -1
	var tex := 0
	var asked := false
	var made: Crowd = null

	func setup(of: Dictionary, tex_max: int) -> void:
		crowd = int(of.crowd)
		tex = tex_max
		transform = Transform3D(Basis(of.rotation as Quaternion).scaled_local(Vector3.ONE * float(of.scale)), of.position)
		name = "CrowdPlace_%d" % crowd

	func _process(_delta: float) -> void:
		if asked or not is_visible_in_tree() or not Rules.flag("crowds.in_world", true):
			return
		asked = true
		set_process(false)
		var game := get_node_or_null("/root/Game")
		if game == null:
			return
		var st = game.storage
		var id := crowd
		var size := tex
		var own = load("res://viewer/crowds.gd")      # (an inner class does not see the script's functions)
		game.run_soon(self, func() -> Dictionary:
			st.set_texture_max_size(size)
			var d: Dictionary = own.read(st, id, func(app: int, part := {}) -> PackedByteArray:
				return game.glb_cached("s_%d_0_0_%d" % [app, size] + (NpcDyes.key_of(part) if not part.is_empty() else ""),
					func(): return NpcDyes.model_of(st, part, 0) if not part.is_empty() else st.model_glb(app, 0, 0)))
			st.set_texture_max_size(0)
			return d,
			func(d: Dictionary):
				if is_inside_tree() and made == null:
					made = own.build(d, game.share_textures)
					add_child(made)
					print("crowds: %s: %d bodies of %d kinds" % [made.name, made.bodies, made.kinds.size()]))


class Crowd extends Node3D:
	# One kind: {"node", "meshes": [[MeshInstance3D, its place in the model]], "many": [MultiMeshInstance3D], "bodies": [places],
	# "near": {number: [MeshInstance3D]}, "spare": [[MeshInstance3D]]}
	var kinds := []
	var bodies := 0                # drawn
	var left_out := 0              # past the rule crowds.most
	var moving := 0
	var not_made := 0              # bodies whose model did not come out
	var _next := 0.0

	func setup(data: Dictionary, dress: Callable) -> void:
		# ours (rule crowds.most): the most bodies of one crowd, evenly from its list; 0: all
		var most := Rules.whole("crowds.most", 0)
		var all: Array = data.get("bodies", [])
		var places := {}
		for i in all.size():
			if most > 0 and all.size() > most and i * most / all.size() == (i + 1) * most / all.size():
				left_out += 1
				continue
			(places.get_or_add(int(all[i][0]), []) as Array).append(all[i][1])
		for i in (data.get("kinds", []) as Array).size():
			if not places.has(i):
				continue
			var kind := _kind(data.kinds[i], dress)
			if kind.is_empty():
				not_made += (places[i] as Array).size()
				continue
			kind["bodies"] = places[i]
			bodies += (places[i] as Array).size()
			kinds.append(kind)
		if bodies > Rules.whole("crowds.most_moving", 60):
			for kind in kinds:
				_still(kind)

	static func _scene(of, dress: Callable) -> Node3D:
		var s := (of as PackedScene).instantiate() as Node3D if of is PackedScene else null
		if s != null and dress.is_valid():
			dress.call(s)
		return s

	# The one of its kind that is posed; it is not seen itself.
	func _kind(k: Dictionary, dress: Callable) -> Dictionary:
		if k.is_empty():
			return {}
		var model := _scene(k.model, dress)
		if model == null:
			return {}
		var skels := model.find_children("*", "Skeleton3D", true, false)
		if skels.is_empty():
			model.free()
			return {}
		var skel: Skeleton3D = skels[0]
		add_child(model)
		for g in k.parts:
			var part := _scene(g, dress)
			var own := part.find_children("*", "Skeleton3D", true, false) if part != null else []
			if own.is_empty():
				if part != null:
					part.free()
				continue
			model.add_child(part)
			if not OneSkeleton.hang(skel, part, own[0], str(k.actor)):
				var f := PoseFollower.new()
				part.add_child(f)
				f.setup(skel, own[0])
		var clip: Dictionary = k.clip
		if int(clip.get("keys", 0)) > 0:
			var player := AnimationPlayer.new()
			model.add_child(player)
			var anim: Animation = ClipAnim.build(clip, model, skel)[0]
			anim.loop_mode = Animation.LOOP_LINEAR
			var lib := AnimationLibrary.new()
			lib.add_animation("c", anim)
			player.add_animation_library("", lib)
			player.play("c", 0.0, float(k.speed))
			player.seek(fmod(float(k.start), maxf(anim.length, 0.001)), true)
		skel.force_update_all_bone_transforms()
		var meshes := []
		for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if m.mesh == null or not m.visible:
				continue
			var at := Transform3D.IDENTITY
			var n: Node = m
			while n != model:
				if n is Node3D:
					at = (n as Node3D).transform * at
				n = n.get_parent()
			meshes.append([m, at])
			m.visible = false
		if meshes.is_empty():
			model.queue_free()
			return {}
		return {"node": model, "meshes": meshes, "many": [], "near": {}, "spare": []}

	# A mesh as it stands in the pose of its skeleton, without bones (SwPose.skinned_arrays; an older library: in its rest).
	static func _posed(mi: MeshInstance3D) -> ArrayMesh:
		var bones := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		var at := []
		if mi.skin != null and bones != null:
			for i in mi.skin.get_bind_count():
				var b := bones.find_bone(mi.skin.get_bind_name(i)) if mi.skin.get_bind_name(i) != &"" else mi.skin.get_bind_bone(i)
				at.append(bones.get_bone_global_pose(b) * mi.skin.get_bind_pose(i) if b >= 0 else mi.skin.get_bind_pose(i))
		var pose = ClassDB.instantiate("SwPose") if ClassDB.class_exists("SwPose") else null
		var out := ArrayMesh.new()
		for s in mi.mesh.get_surface_count():
			var a: Array = mi.mesh.surface_get_arrays(s)
			if pose != null and pose.has_method("skinned_arrays") and not at.is_empty():
				a = pose.skinned_arrays(a, at)
			else:
				a[Mesh.ARRAY_BONES] = null
				a[Mesh.ARRAY_WEIGHTS] = null
			out.add_surface_from_arrays((mi.mesh as ArrayMesh).surface_get_primitive_type(s), a)
			out.surface_set_material(s, mi.get_active_material(s))
		return out

	# The bodies' still pictures.
	func _still(kind: Dictionary) -> void:
		for m in kind.meshes:
			var mi: MeshInstance3D = m[0]
			var mesh := _posed(mi)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = (kind.bodies as Array).size()
			for i in mm.instance_count:
				mm.set_instance_transform(i, (kind.bodies[i] as Transform3D) * (m[1] as Transform3D))
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			add_child(node)
			(kind.many as Array).append([node, m[1]])

	func _enter_tree() -> void:
		_next = 0.0

	func _process(delta: float) -> void:
		_next -= delta
		if _next > 0.0 or not is_visible_in_tree():
			return
		_next = Rules.num("crowds.choose_every", 0.25)      # ours: s between two choices of the nearest
		choose()

	## The `crowds.most_moving` bodies nearest to the camera move, the others stand as they began (ours).
	func choose() -> void:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		var eye := global_transform.affine_inverse() * cam.global_position if cam != null else Vector3.ZERO
		var most := Rules.whole("crowds.most_moving", 60)
		var order := []
		for k in kinds.size():
			if bodies > most and (kinds[k].many as Array).is_empty():
				_still(kinds[k])
			for i in (kinds[k].bodies as Array).size():
				order.append([(kinds[k].bodies[i] as Transform3D).origin.distance_squared_to(eye), k, i])
		order.sort_custom(func(a, b): return a[0] < b[0])
		var near := {}
		for o in order.slice(0, most):
			near[Vector2i(o[1], o[2])] = true
		for k in kinds.size():
			for i in (kinds[k].near as Dictionary).keys():
				if not near.has(Vector2i(k, i)):
					_let_go(kinds[k], i)
			for i in (kinds[k].bodies as Array).size():
				if near.has(Vector2i(k, i)) and not (kinds[k].near as Dictionary).has(i):
					_take(kinds[k], i)
		moving = near.size()

	func _take(kind: Dictionary, i: int) -> void:
		var set: Array = kind.spare.pop_back() if not (kind.spare as Array).is_empty() else []
		if set.is_empty():
			for m in kind.meshes:
				var from: MeshInstance3D = m[0]
				var mi := MeshInstance3D.new()
				mi.mesh = from.mesh
				mi.skin = from.skin
				for s in from.get_surface_override_material_count():
					mi.set_surface_override_material(s, from.get_surface_override_material(s))
				mi.material_override = from.material_override
				mi.cast_shadow = from.cast_shadow
				add_child(mi)
				var bones := from.get_node_or_null(from.skeleton)
				if bones is Skeleton3D:
					mi.skeleton = mi.get_path_to(bones)
				set.append(mi)
		for j in set.size():
			(set[j] as MeshInstance3D).transform = (kind.bodies[i] as Transform3D) * (kind.meshes[j][1] as Transform3D)
			(set[j] as MeshInstance3D).visible = true
		kind.near[i] = set
		for m in kind.many:
			(m[0] as MultiMeshInstance3D).multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))

	func _let_go(kind: Dictionary, i: int) -> void:
		var set: Array = kind.near[i]
		(kind.near as Dictionary).erase(i)
		for mi: MeshInstance3D in set:
			mi.visible = false
		(kind.spare as Array).append(set)
		for m in kind.many:
			(m[0] as MultiMeshInstance3D).multimesh.set_instance_transform(i, (kind.bodies[i] as Transform3D) * (m[1] as Transform3D))
