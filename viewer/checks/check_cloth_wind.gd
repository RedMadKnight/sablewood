extends SceneTree
# The weather's wind on a cloth (viewer/cloth_modifier.gd): a thread of one free particle under a fixed one.
#   Godot --headless --path . --script res://viewer/checks/check_cloth_wind.gd
var bad := 0
var good := 0


func _say(ok: bool, text: String) -> void:
	good += int(ok)
	bad += int(not ok)
	print("%s: %s" % ["ok" if ok else "FAIL", text])


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var Cloth = load("res://viewer/cloth_modifier.gd")
	var tilt := {}
	for factor in [0.0, 0.1, 0.8]:
		for speed in [0.0, 4.0]:
			var skel := Skeleton3D.new()
			skel.add_bone("bone_0")
			skel.rotation = Vector3(0, 0, PI / 2)      # turned: the wind is the world's, not his
			root.add_child(skel)
			var m = Cloth.new()
			m.setup({"name": "thread", "vertices": 2, "inv_mass": PackedFloat32Array([0, 1]), "bind": PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -1)]),
				"drivers": PackedInt32Array([0, -1, -1, -1, 0, -1, -1, -1]), "weights": PackedFloat32Array([1, 0, 0, 0, 1, 0, 0, 0]),
				"constraints": PackedInt32Array([0, 1]), "lengths": PackedFloat32Array([1]), "follower": PackedInt32Array([-1, -1]), "tangent": PackedInt32Array([-1, -1]), "normal": PackedInt32Array([-1, -1])},
				skel, {"vGravity": [0, 0, -9.8], "flWindFactor": factor, "flDampingFactor": 1.0, "flDragFactor": 0.0, "flActorTrackingFactor": 1.0})
			skel.add_child(m)
			m._native = false
			Cloth.blows = Vector3(speed, 0, 0)
			for i in 600:
				m._step(skel)
			var at: Vector3 = skel.global_transform.basis * m._pos[1]
			tilt[[factor, speed]] = rad_to_deg(atan2(at.x, -at.z))
			_say(absf(at.y) < 0.01, "factor %.1f, wind %.0f m/s: hangs %.1f degrees off, none aside" % [factor, speed, tilt[[factor, speed]]])
			root.remove_child(skel)
			skel.free()
	_say(absf(tilt[[0.8, 0.0]]) < 0.5 and absf(tilt[[0.0, 4.0]]) < 0.5, "still air, or a cloth the air has no hold of: it hangs straight")
	_say(absf(tilt[[0.1, 4.0]] - rad_to_deg(atan(4.0 / 9.8))) < 1.5, "factor 0.1 in 4 m/s: the pull is a tenth of ten times the wind")
	_say(tilt[[0.8, 4.0]] > tilt[[0.1, 4.0]] + 20.0, "a tail flies higher than a skirt")
	var Weather = load("res://viewer/weather.gd")
	Weather.particles(null, {"wind": Vector3(3, 0, 0), "tod": 0.5})
	_say(Cloth.blows == Vector3.ZERO, "no scene: no wind")
	print("cloth wind: %d passed, %d failed" % [good, bad])
	quit(1 if bad else 0)
