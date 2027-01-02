extends RefCounted
# What is strewn over the ground (docs/09 W4g): grass, flowers, pebbles. A ground field tells at each of its points
# which of its layers' biomes grow there and how thickly; the layer's material names the biomes (arBiomeSettings),
# a biome its plants or stones (arBiomeClutters) with their size, turn, tilt and the slopes they stand on.
# Where exactly each one stands the files do not say: SwGround.strew throws them, the same at every load (OURS).
const Rules = preload("res://viewer/rules.gd")
const Plants = preload("res://viewer/plants.gd")
const ROW := 25                     # SwGround's STREW_ROW

static var _of := {}                # material -> [[biome's number in it, [appearance, look], row without its first two]...]
static var _numbers := {}           # "appearance:look" -> the number strew() gives back
static var _models := []            # by that number: [appearance, look, WeakRef of what is drawn]
static var ready := ClassDB.class_has_method("SwGround", "strew")


# Worker: the rows of SwGround.strew for the field's layers.
static func kinds(layers: PackedInt32Array, storage: Object) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for l in mini(layers.size(), 64):
		for k: Array in _of_material(layers[l], storage):
			var key := "%d:%d" % k[1]
			if not _numbers.has(key):
				_numbers[key] = _models.size()
				_models.append([k[1][0], k[1][1], null])
			out.append(l * 4 + int(k[0]))
			out.append(_numbers[key])
			out.append_array(k[2])
	return out


static func _record(storage: Object, id: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(id)) if id > 0 else null
	return r if r is Dictionary else {}


static func _sno(v) -> int:
	return int((v as Dictionary).get("sno", 0)) if v is Dictionary else 0


static func _of_material(material: int, storage: Object) -> Array:
	if _of.has(material):
		return _of[material]
	var out := []
	var settings: Array = _record(storage, material).get("arBiomeSettings", [])
	for b in mini(settings.size(), 4):
		for c: Dictionary in _record(storage, _sno(settings[b].get("snoBiome"))).get("arBiomeClutters", []):
			var app := _sno(c.get("snoClutter"))
			if app <= 0:
				continue
			var p: Dictionary = c.get("tParametricSettings", {})
			var row := PackedFloat32Array([c.flRadius, c.flChance])
			for f in ["tAllowedScaleRange", "tAllowedScaleRangeX", "tAllowedScaleRangeY", "tAllowedScaleRangeZ", "tAllowedVerticalOffsetRange"]:
				row.append_array(PackedFloat32Array([c[f][0], c[f][1]]))
			row.append_array(PackedFloat32Array([c.unk_2a8c4b6, c.unk_6ead041[0], c.unk_6ead041[1]]))      # the tilt and the turn, by their values
			row.append(0.0)
			var steep := int(p.get("fSlope", 0)) != 0
			row.append_array(PackedFloat32Array([p.get("flSlopeMin", 0.0) if steep else 0.0, p.get("flSlopeMax", 0.0) if steep else -1.0]))
			row.append_array(PackedFloat32Array([p.get("fDirection", 0), p.get("flDirectionAltitude", 0.0), p.get("flDirectionAzimuth", 0.0), p.get("flDirectionTolerance", 0.0)]))
			row.append(_falloff(settings[b].get("tClutterFalloff", {})))
			assert(row.size() == ROW - 2)
			out.append([b, [app, _look(storage, app, int(c.get("szLookName", 0)))], row])
	_of[material] = out
	return out


# How small the plants are where the biome only begins (the curve's first value; its last is 1 in all we read).
static func _falloff(curve: Dictionary) -> float:
	var nodes: Array = curve.get("ptArrayNodes", [])
	return clampf(float(nodes[0].get("tValueMin", 1.0)), 0.0, 1.0) if not nodes.is_empty() else 1.0


static func _look(storage: Object, app: int, look: int) -> int:
	if look == 0:
		return 0
	var looks: Array = _record(storage, app).get("ptAppearanceLooks", [])
	for k in looks.size():
		if int(looks[k].get("szLookName", 0)) == look:
			return k
	return 0


# Worker: the nodes of what is strewn over the field, to go under the field's own node. `model`(appearance, look)
# makes a model's nodes. None where the native library is older.
static func nodes(t: Dictionary, storage: Object, model: Callable) -> Array:
	var out := []
	var share := Rules.num("world.strewn_share", 1.0)
	if not ready or share <= 0.0 or not t.has("clutter"):
		return out
	var rows := kinds(t.get("layers", PackedInt32Array()), storage)
	if rows.is_empty():
		return out
	var p: Vector3 = t.position
	var side := maxi(1, int(Rules.num("world.strewn_piece_m", 32.0) * float(t.density)))
	for piece: Array in ClassDB.class_call_static("SwGround", "strew", t, rows, side, share, hash(Vector3i(p.round())) & 0x7FFFFFFF):
		for s: Array in piece:
			var kept := _parts(int(s[0]), model)
			for part: Array in kept.parts:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = part[0]
				var bed: Plants.Bed = Plants.Bed.new() if Plants.bends(part[0]) and (part[2] as Transform3D).is_equal_approx(Transform3D.IDENTITY) else null
				mm.use_custom_data = bed != null
				mm.instance_count = int(s[2])
				if bed != null:
					# (the first number set alone keeps them all on this side: else the engine fetches them from the card at the first plant pushed)
					mm.set_instance_custom_data(0, Color(0, 0, 0, 0))
					mm.buffer = Plants.wider(s[1], bed)
				elif (part[2] as Transform3D).is_equal_approx(Transform3D.IDENTITY):
					mm.buffer = s[1]
				else:
					for k in int(s[2]):
						var b: PackedFloat32Array = (s[1] as PackedFloat32Array).slice(k * 12, k * 12 + 12)
						mm.set_instance_transform(k, Transform3D(Vector3(b[0], b[4], b[8]), Vector3(b[1], b[5], b[9]), Vector3(b[2], b[6], b[10]), Vector3(b[3], b[7], b[11])) * (part[2] as Transform3D))
				var node := MultiMeshInstance3D.new()
				node.multimesh = mm
				node.material_override = part[1]
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				node.visibility_range_end = Rules.num("world.strewn_far_m", 60.0)
				node.set_meta("terrain", true)      # never in the hero's way (scenes.gd _cut_begin)
				node.set_meta("strewn", kept)       # keeps the model while a field has it
				if bed != null:
					bed.node = weakref(node)
					bed.d = (part[0] as Mesh).get_meta("plant")
					node.set_meta("bed", bed)
				out.append(node)
	return out


# A model's meshes: [[mesh, material over it, place in the model]...], kept as long as some field has them.
static func _parts(number: int, model: Callable) -> Kept:
	var m: Array = _models[number]
	var kept = (m[2] as WeakRef).get_ref() if m[2] != null else null
	if kept != null:
		return kept
	var out := []
	var scene: Node3D = model.call(m[0], m[1])
	if scene != null:
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not mi.visible:
				continue
			var at := mi.transform
			var up := mi.get_parent()
			while up != null and up != scene and up is Node3D:
				at = (up as Node3D).transform * at
				up = up.get_parent()
			out.append([mi.mesh, mi.material_override, at])
		scene.free()
	var k := Kept.new()
	k.parts = out
	m[2] = weakref(k)
	return k


class Kept extends RefCounted:
	var parts := []
