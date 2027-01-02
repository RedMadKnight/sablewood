# S8 M8 (docs/10): a player hero's body from its parts (native actor_animations()["hero_parts"]):
# the first part is the class's base appearance (skeleton and bare body); each other part is its
# own GLB whose skeleton follows the base's pose by bone name (pose_follower.gd, docs/07 A14).
extends RefCounted

const PoseFollowerScript = preload("res://viewer/pose_follower.gd")
const ClothModifierScript = preload("res://viewer/cloth_modifier.gd")
const WornEffects = preload("res://viewer/worn_effects.gd")

static var _cloth_cache := {}   # appearance -> load_cloth's entry
static var _cloth_lock := Mutex.new()


# On a worker thread: the parts' GLB bytes, in order.
static func load_glbs(storage, parts: Array, lod := 0) -> Array:
	var out := []
	for p in parts:
		out.append(storage.model_glb(int(p.appearance), lod, 0))
	return out


# On a worker thread: each part's cloth pieces (docs/07 A10) at LOD 0 with their tuning (the
# first look's), as [piece, tClothTuning]; the small ones (a 4-particle body capsule) left out.
# Put in `info.cloth_parts` for assemble(), which runs them on each part's own skeleton: without
# them a coat's cloth bones keep their rest pose and the cloth stays stiff.
# `how`: FINE for a figure held up to the eye, or the kind of the mount ridden (mounts.gd MOUNT_TYPES): the look's terms for it.
const FINE := -2
static func load_cloth(storage, parts: Array, how := -1) -> Array:
	var out := []
	for p in parts:
		var app := int(p.appearance)
		_cloth_lock.lock()
		var hit = _cloth_cache.get(app)
		_cloth_lock.unlock()
		if hit == null:
			hit = cloth_of(storage, storage.model_info(app))
			_cloth_lock.lock()
			_cloth_cache[app] = hit
			_cloth_lock.unlock()
		out.append(hit if how == -1 else (hit as Array).map(func(pc): return worn_as(pc, how)))
	return out


# A10e: ptSOAs[].arMountedClothOverrides has a place for each kind of mount (HYPOTHESIS: in the order of MOUNT_TYPES, by the names of the
# terms in it: "horse", "cat", "chimera"; the fourth is of a kind we have not); snoHighQualityClothOverride. Without one: its own.
static func worn_as(pc: Array, how: int) -> Array:
	var other = pc[0].get("fine") if how == FINE else (pc[0].get("mounted", {}) as Dictionary).get(how)
	return [pc[0], other] if other is Dictionary and not (other as Dictionary).is_empty() else pc


static var _terms_read := {}        # ClothDefinition -> its terms (under _cloth_lock)
static func terms_of(storage, sno: int) -> Dictionary:
	if sno <= 0:
		return {}
	_cloth_lock.lock()
	var had = _terms_read.get(sno)
	_cloth_lock.unlock()
	if had == null:
		had = ClothModifierScript.tuning_of(JSON.parse_string(storage.record_json(sno)))
		_cloth_lock.lock()
		_terms_read[sno] = had
		_cloth_lock.unlock()
	return had


static func cloth_of(storage, minfo: Dictionary) -> Array:
	var out := []
	var seen := {}
	for c in minfo.get("cloth", []):
		if int(c.lod) != 0 or int(c.vertices) < 8 or seen.has(c.name):
			continue
		seen[c.name] = true
		var tuning := {}
		var tunings: PackedInt32Array = c.tuning
		if tunings.size() > 0 and tunings[0] > 0:
			tuning = terms_of(storage, tunings[0])
		# A10e: the look's other terms, in place of their records' numbers
		if c.get("fine") is int:
			c["fine"] = terms_of(storage, c.fine)
		if c.get("mounted") is PackedInt32Array:
			var by := {}
			for i in (c.mounted as PackedInt32Array).size():
				if c.mounted[i] > 0:
					by[i] = terms_of(storage, c.mounted[i])
			c["mounted"] = by
		if c.get("by_clip") is Array:
			var by := {}
			for o in c.by_clip:
				var one := {"tuning": terms_of(storage, int(o.cloth)), "blend": float(o.blend)}
				if not one.tuning.is_empty():
					for clip in o.clips:
						by[int(clip)] = one
			c["by_clip"] = by
		out.append([c, tuning])
	return out


# A part's nodes from its GLB, or null; on the worker too.
static func scene_of(glb: PackedByteArray) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		return null
	return WornEffects.sign(doc.generate_scene(state)) as Node3D


# On the main thread: one Node3D holding the base model and the parts that follow it. `info`:
# actor_animations() of the hero, for its skin (10 M10): the stand-in materials take the carrier's.
# `keys`: each GLB's key (marked on its part as "part_key"); `reuse`: key -> a part already made
# (from a body being replaced), taken over instead of made again; `made`: key -> its nodes, made
# ahead on the worker (scene_of).
static func assemble(glbs: Array, info := {}, keys := [], reuse := {}, made := {}) -> Node3D:
	var root := Node3D.new()
	root.name = "HeroBody"
	var base: Skeleton3D = null
	for gi in glbs.size():
		var glb: PackedByteArray = glbs[gi]
		if glb.is_empty():
			continue
		var key: String = String(keys[gi]) if gi < keys.size() else ""
		var scene: Node3D = null
		if key != "" and reuse.has(key) and is_instance_valid(reuse[key]):
			scene = reuse[key]
			reuse.erase(key)
			scene.get_parent().remove_child(scene)
			for f in scene.get_children():
				if f.get_script() == PoseFollowerScript:
					scene.remove_child(f)
					f.free()
			for f in scene.find_children("*", "SkeletonModifier3D", true, false):
				if f.get_script() == ClothModifierScript:
					f.get_parent().remove_child(f)
					f.free()
		elif key != "" and made.has(key):
			scene = made[key]
			made.erase(key)
		else:
			scene = scene_of(glb)
			if scene == null:
				continue
		if key != "":
			scene.set_meta("part_key", key)
		root.add_child(scene)
		var skels := scene.find_children("*", "Skeleton3D", true, false)
		if skels.is_empty():
			continue
		if base == null:
			base = skels[0]
		else:
			var follow = PoseFollowerScript.new()
			scene.add_child(follow)
			follow.setup(base, skels[0])
		var cloth: Array = info.get("cloth_parts", [])
		if gi < cloth.size():
			for pc in cloth[gi]:
				var m = ClothModifierScript.new()
				m.setup(pc[0], skels[0], pc[1])
				skels[0].add_child(m)
	_dress_skin(root, int(info.get("skin_carrier", -1)), info.get("skin_stand_ins", []))
	_soft_cutouts(root)
	return root


# The exporter gives alpha-tested materials (hair, lashes, fur: glTF MASK) a hard cut, so hair
# strands showed as jagged steps. The game's hair dithers its alpha (the materials' "Dithered
# Alpha Noise Range Scale"): Godot's alpha hash does the same. Blending them instead (a depth
# pre-pass) drew a mesh's own strands out of order and the dreadlocks of barM_H11 came out in
# blotches, the scalp showing through.
static func _soft_cutouts(root: Node3D) -> void:
	var done := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or done.has(m) or m.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
				continue
			done[m] = true
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH


# GLB materials are named "material_<SNO>" (model_export). The carrier is a 2-triangle quad in
# the face part: its material goes onto every stand-in surface, and the quad is hidden.
static func _dress_skin(root: Node3D, carrier: int, stand_ins: Array) -> void:
	if carrier < 0 or stand_ins.is_empty():
		return
	var want := "material_%d" % carrier
	var names := {}
	for m in stand_ins:
		names["material_%d" % int(m)] = true
	var skin: Material = null
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if m != null and m.resource_name == want:
				skin = m
				if mi.mesh.get_surface_count() == 1 and mi.mesh.surface_get_array_len(i) <= 8:
					mi.visible = false
	if skin == null:
		return
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if m != null and names.has(m.resource_name):
				mi.set_surface_override_material(i, skin)
