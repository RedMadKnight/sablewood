extends RefCounted
## Lights in surfaces that go by the time of day (docs/07_appearances.md A9w): a window glows at night and not at noon.
## The core says how strong and of what colour at each hour (a material's extras "sw_day", 24 times three); glb_blocks.gd
## registers the material here, weather.gd tells the time. Models are read on threads of their own, so with a lock.

const Rules = preload("res://viewer/rules.gd")
const STEP := 1.0 / 288.0      # of a day (5 minutes), OURS: a smaller change of the time is not worth going round all

static var _lock := Mutex.new()
static var _all := []          # [WeakRef to the material, its table]
static var _tod := 0.0


static func at(table: Array, tod: float) -> Color:
	var h := fposmod(tod, 1.0) * 24.0
	var a := int(h) % 24 * 3
	var b := (int(h) + 1) % 24 * 3
	return Color(table[a], table[a + 1], table[a + 2]).lerp(Color(table[b], table[b + 1], table[b + 2]), h - floorf(h))


static func add(m: BaseMaterial3D, table: Array) -> void:
	if table.size() != 72 or not Rules.flag("effects.day_glow", true):
		return
	_lock.lock()
	_all.append([weakref(m), table])
	_light(m, table)
	_lock.unlock()


# `tod`: 0-1 from midnight; below 0 (a film's own weather) stays as it was.
static func set_time(tod: float) -> void:
	if tod < 0.0 or absf(tod - _tod) < STEP:
		return
	_lock.lock()
	_tod = tod
	var left := []
	for e in _all:
		var m = e[0].get_ref()
		if m != null:
			_light(m, e[1])
			left.append(e)
	_all = left
	_lock.unlock()


static func count() -> int:
	return _all.size()


static func _light(m: BaseMaterial3D, table: Array) -> void:
	# (glTF's factor is linear, the engine's colour is not)
	m.emission = at(table, _tod).linear_to_srgb()
