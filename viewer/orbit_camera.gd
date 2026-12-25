class_name OrbitCamera
extends Camera3D
## Left drag: orbit. Right or middle drag: pan. Wheel: zoom. F: frame the model again.
## By analogy with arpg-engine's viewer/orbit_camera.gd (its plain orbit mode only).

var target := Vector3.ZERO
var distance := 5.0
var yaw := 0.6
var pitch := -0.35
var framed := AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))
var _drag := 0


func frame(box: AABB) -> void:
	framed = box
	target = box.get_center()
	# The box's bounding sphere fills the view's height, with a margin.
	distance = maxf(box.size.length() * 0.5 / tan(deg_to_rad(fov) * 0.5) * 1.15, 0.05)
	near = maxf(distance / 1000.0, 0.001)
	far = maxf(distance * 100.0, 100.0)
	_apply()


func handle(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_WHEEL_UP and b.pressed:
			distance = maxf(distance * 0.88, near * 2.0)
		elif b.button_index == MOUSE_BUTTON_WHEEL_DOWN and b.pressed:
			distance *= 1.0 / 0.88
		elif b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_drag = b.button_index if b.pressed else 0
		else:
			return false
		_apply()
		return true
	if event is InputEventMouseMotion and _drag != 0:
		var m := event as InputEventMouseMotion
		if _drag == MOUSE_BUTTON_LEFT:
			yaw -= m.relative.x * 0.008
			pitch = clampf(pitch - m.relative.y * 0.008, -1.5, 1.5)
		else:
			var s := distance * 0.0015
			target += (-global_transform.basis.x * m.relative.x + global_transform.basis.y * m.relative.y) * s
		_apply()
		return true
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_F:
		frame(framed)
		return true
	return false


func _apply() -> void:
	var dir := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw))
	look_at_from_position(target + dir * distance, target, Vector3.UP)
