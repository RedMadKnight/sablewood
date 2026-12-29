extends Node
# A shadow left out (native SwShade, unseen_shadows.gd) is one that falls nowhere in the picture: from every caster left
# out the light's way is followed down to the lowest thing seen, and no place on it lies inside the picture.
# godot --headless --path . res://viewer/checks/check_shade.tscn
const UnseenShadows = preload("res://viewer/unseen_shadows.gd")
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


# The six planes of a picture taken from `at` (looking along its -Z), outwards.
func _planes(at: Transform3D) -> Array:
	var p := Projection.create_perspective(35.0, 1.63, 0.2, 200.0)
	return range(6).map(func(i): return at * p.get_projection_plane(i))


func _inside(planes: Array, p: Vector3) -> bool:
	return planes.all(func(pl): return not (pl as Plane).is_point_over(p))


func _ready() -> void:
	if not ClassDB.class_exists("SwShade"):
		print("check_shade: the library has no SwShade")
		get_tree().quit(2)
		return
	var shade = ClassDB.instantiate("SwShade")
	seed(7)
	var things := []
	for i in 900:
		var m := MeshInstance3D.new()
		m.mesh = BoxMesh.new()
		add_child(m)
		var size := Vector3(randf_range(0.5, 12), randf_range(0.5, 15), randf_range(0.5, 12))
		m.transform = Transform3D(Basis(Vector3.UP, randf() * TAU).scaled(size), Vector3(randf_range(-90, 90), size.y * 0.5 + randf_range(-3, 3), randf_range(-90, 90)))
		things.append(m)
		shade.add(m, m.mesh.get_aabb(), i % 9 != 0)
	var out_all := 0
	var wrong := 0
	var shown_out := 0
	var looks := 30
	for n in looks:
		var cam := Transform3D(Basis(Vector3.UP, randf() * TAU) * Basis(Vector3.RIGHT, -randf_range(0.3, 1.2)), Vector3(randf_range(-40, 40), randf_range(6, 30), randf_range(-40, 40)))
		var light := Vector3(randf_range(-1, 1), -randf_range(0.3, 1.5), randf_range(-1, 1)).normalized()
		var planes := _planes(cam)
		out_all += shade.look(planes, light, 0.0, sin(deg_to_rad(10.0)))
		var low: float = shade.floor()
		for i in things.size():
			if not shade.is_left_out(things[i]):
				continue
			if i % 9 == 0:
				shown_out += 1
			for k in 8:
				var p: Vector3 = things[i].transform * Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5)
				var way := maxf(0.0, p.y - low) / -light.y
				for step in 13:
					if _inside(planes, p + light * way * step / 12.0):
						wrong += 1
	_say(wrong == 0, "no shadow left out falls into the picture (%d looks, %.0f left out of %d each)" % [looks, out_all / float(looks), things.size()])
	_say(out_all > looks * 200, "many are left out")
	_say(shown_out == 0, "one that may not be left out never is")

	var cam := Transform3D(Basis(Vector3.RIGHT, -0.8), Vector3(0, 18, 18))
	var down := Vector3(0.3, -1.0, 0.1).normalized()
	var one: MeshInstance3D = things[1]
	one.transform = Transform3D(Basis(), Vector3(0, 1, -80))
	shade.add(one, one.mesh.get_aabb(), true)
	shade.look(_planes(cam), down, 3.0, 0.17)
	var was: bool = shade.is_left_out(one)
	_say(was, "one far behind the picture is left out")
	one.position = Vector3(0, 1, -81)
	for i in 30:
		shade.look(_planes(cam), down, 3.0, 0.17)
	_say(not shade.is_left_out(one), "one that has moved casts its shadow again")
	_say(shade.look(_planes(cam), Vector3(1, -0.1, 0).normalized(), 3.0, sin(deg_to_rad(10.0))) == 0, "a low sun leaves out none")
	_say(shade.look(_planes(cam), Vector3.UP, 3.0, 0.17) == 0, "nor does light from below")
	shade.look(_planes(cam), down, 3.0, 0.17)
	shade.restore()
	_say(not things.any(func(m): return shade.is_left_out(m)), "all are given back")
	var had: int = shade.count()
	for i in 300:
		things[i].free()
	things = things.slice(300)
	shade.leave(things[0])
	var asked := 0      # one put in the place of one that went may be asked twice: more looks than a round
	while asked < 90 and shade.count() > had - 301:
		shade.look(_planes(cam), down, 3.0, 0.17)
		asked += 1
	print("check: %d left of %d after %d looks" % [shade.count(), had, asked])
	_say(shade.count() == had - 301, "those gone are forgotten")
	var t := Time.get_ticks_usec()
	for i in 100:
		shade.look(_planes(cam), down, 3.0, 0.17)
	print("check: %d looked at in %.2f ms" % [shade.count(), (Time.get_ticks_usec() - t) / 100000.0])

	var m: MeshInstance3D = things[1]
	_say(UnseenShadows._still(m, m.mesh), "a still thing may be left out")
	m.material_override = ShaderMaterial.new()
	_say(not UnseenShadows._still(m, m.mesh), "one a shader draws may not")
	m.material_override = null
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_say(not UnseenShadows._still(m, m.mesh), "one that casts none is not asked about")
	print("check_shade: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)
