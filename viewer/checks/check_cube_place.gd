# Where the Horadric Cube stands and whether one can walk up to it.
#   godot --headless --path . res://viewer/checks/check_cube_place.tscn -- <game> <defs>
# The marker set Skov_Temis (Town_Temis_Base) holds the actor HoradricCube, shown once its
# snoPhasingVisibilityCondition is met. The ground is built from the chunks round it; the way goes
# from the nearest other craftsman of the same set.
extends Node

const Vendors := preload("res://viewer/vendors.gd")
const Items := preload("res://viewer/items.gd")
const Ambient := preload("res://viewer/ambient.gd")
const CUBE := 2330743
const TOWN_SET := 2125791
const WORLD := 69068             # Sanctuary_Eastern_Continent
const ROUND := 100.0             # metres of ground round the cube
var _bad := 0


func _ok(what: String, yes: bool, more = "") -> void:
	print("%s  %s%s" % ["ok  " if yes else "BAD ", what, "  (" + str(more) + ")" if str(more) != "" else ""])
	_bad += 0 if yes else 1


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	s.open(a[0])
	s.load_definitions(a[1])
	s.set_locale("plpl")
	var vendors := Vendors.new(s, Items.new(s))
	var at := Vector3.INF
	var cond := 0
	var others := []                  # [position, actor] of the other craftsmen and keepers
	for m in JSON.parse_string(s.record_json(TOWN_SET)).tMarkerSet:
		if not (m.get("snoname") is Dictionary) or int(m.snoname.get("group", 0)) != 1:
			continue
		var p := Vector3(m.transform.wp[0], m.transform.wp[1], m.transform.wp[2])
		var sno := int(m.snoname.sno)
		if sno == CUBE:
			at = p
			var server: Array = m.ptBase[0].ptServerData
			if not server.is_empty() and server[0].snoPhasingVisibilityCondition is Dictionary:
				cond = int(server[0].snoPhasingVisibilityCondition.sno)
		elif vendors.category(sno) != "":
			others.append([p, sno])
	_ok("the cube stands in the town's set", at != Vector3.INF, at)
	_ok("it is shown by a condition", cond > 0, s.sno_info(cond).get("name", ""))
	_ok("it offers a service", vendors.category(CUBE) != "", vendors.kind(CUBE))
	if at == Vector3.INF:
		get_tree().quit(1)
		return
	others.sort_custom(func(x, y): return x[0].distance_to(at) < y[0].distance_to(at))
	print("   nearest: ", others.slice(0, 5).map(func(o): return "%s %.1f m" % [s.sno_info(o[1]).name, o[0].distance_to(at)]))
	# the set is a layer of the common world (Skov_Temis is a level area of it), at world places
	var chunks := []
	var r := Rect2(at.x - ROUND, at.y - ROUND, 2 * ROUND, 2 * ROUND)
	for c in s.world_layout(WORLD).get("chunks", []):
		if Rect2(c.position.x, c.position.y, 96, 96).intersects(r):
			var mine: Dictionary = c.duplicate()
			mine["by_grid"] = true
			chunks.append(mine)
	_ok("the common world has ground there", not chunks.is_empty(), chunks.map(func(c): return s.sno_name(int(c.scene))))
	if not chunks.is_empty():
		s.nav_build(chunks, PackedInt32Array([TOWN_SET]))
		var reach := 1.5 + Ambient.GIZMO_REACH          # a body's radius is added in play
		var roads := 0
		for o in others + others.map(func(o): return [o[0] + Vector3(0, -2.0, 0), o[1]]) + others.map(func(o): return [o[0] + Vector3(2.0, 0, 0), o[1]]):
			var way: PackedVector3Array = s.nav_path(o[0], at, 3.0)
			var end: float = Vector2(way[-1].x, way[-1].y).distance_to(Vector2(at.x, at.y)) if not way.is_empty() else INF
			if end <= reach:
				roads += 1
				print("   from %s, %.0f m off: %d points, ends %.2f m from it" % [s.sno_info(o[1]).name, o[0].distance_to(at), way.size(), end])
		# (a craftsman stands behind his bench, where no way begins: the places beside him are tried too)
		_ok("one walks to it from several of the town's people", roads >= 3, roads)
	print("check_cube_place: %s" % ("all well" if _bad == 0 else "%d BAD" % _bad))
	get_tree().quit(1 if _bad > 0 else 0)
