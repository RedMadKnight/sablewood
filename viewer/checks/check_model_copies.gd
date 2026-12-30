# A model's copies made out of its packed scene (scenes.gd _copy_of) are what duplicate() gives: the same nodes under the same
# names, every kept property, meta and shared resource alike. A made-up model. No game files, no window.
#   Godot --headless --path <repo> res://viewer/checks/check_model_copies.tscn
extends Node3D

const Scenes = preload("res://viewer/scenes.gd")
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


# What differs between two trees, by the property.
static func differs(a: Node, b: Node, at := ".") -> Array:
	var out := []
	if a.get_class() != b.get_class() or a.name != b.name or a.get_child_count() != b.get_child_count() or a.get_groups() != b.get_groups():
		return ["%s: %s %s with %d children, %s %s with %d" % [at, a.get_class(), a.name, a.get_child_count(), b.get_class(), b.name, b.get_child_count()]]
	for p in a.get_property_list():
		if (int(p.usage) & PROPERTY_USAGE_STORAGE) and not (String(p.name) in ["owner", "scene_file_path"]):
			var x = a.get(p.name)
			var y = b.get(p.name)
			if not (is_same(x, y) or typeof(x) == typeof(y) and not x is Object and x == y):
				out.append("%s:%s %s | %s" % [at, p.name, x, y])
	for i in a.get_child_count():
		out.append_array(differs(a.get_child(i), b.get_child(i), at + "/" + String(a.get_child(i).name)))
	return out


func _model() -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	root.set_meta("still", true)
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	root.add_child(skel)
	for i in 4:
		skel.add_bone("bone%d" % i)
		skel.set_bone_parent(i, i - 1)
		skel.set_bone_rest(i, Transform3D(Basis(Vector3.UP, 0.1 * i), Vector3(0, i, 0)))
		skel.set_bone_pose_position(i, Vector3(0, i, 0.5))
	for i in 3:
		var m := MeshInstance3D.new()
		m.name = "part %d" % i
		m.mesh = BoxMesh.new()
		m.set_surface_override_material(0, StandardMaterial3D.new())
		m.layers = 1 << i
		m.visible = i != 1
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if i == 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		m.set_meta("fade", i)
		m.position = Vector3(i, 0, 0)
		if i > 0:
			m.skin = Skin.new()
			m.skeleton = NodePath("..")
			skel.add_child(m)
		else:
			root.add_child(m)
	return root


func _ready() -> void:
	var sc = Scenes.new()
	var model := _model()
	var first: Node3D = sc._copy_of(model)
	sc._copy_of(model).free()
	var packed: Node3D = sc._copy_of(model)
	_say(sc._packs.get(model.get_instance_id()) is PackedScene, "from the third on out of its packed scene")
	var d := differs(first, packed)
	_say(d.is_empty() and packed.find_children("*", "", true, false).size() == 4, "the copy is as duplicate() gives it %s" % [d.slice(0, 5)])
	var skin: MeshInstance3D = packed.find_child("part 2", true, false)
	_say(skin != null and skin.get_node_or_null(skin.skeleton) is Skeleton3D, "its skin finds its own skeleton")
	model.free()
	_say(packed.get_meta("still") and is_instance_valid(packed), "it outlives the model")
	first.free()
	packed.free()
	sc.free()
	print("check: all well" if bad == 0 else "check: %d failed" % bad)
	get_tree().quit(0 if bad == 0 else 1)
