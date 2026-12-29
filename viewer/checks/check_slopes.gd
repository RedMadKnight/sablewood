# Foes that stand on slopes (viewer/combat.gd _way, off the walk grid): how the places the game's files give foes lie to the walk
# grid of the world, and that each of them finds a way to a hero near it. No window.
#   Godot --headless --path <repo> res://viewer/checks/check_slopes.tscn -- <game dir> <definitions.json> [world=69068] [zone=Frac_] [nth=0 | at=<x>,<y>] [radius=80]
extends Node

const Combat = preload("res://viewer/combat.gd")
const HeroWay = preload("res://viewer/hero_way.gd")
const Reach = preload("res://viewer/reach.gd")


class Stage extends Node:
	var storage
	var actors := []
	func way_near(from: Vector3, dest: Vector3, most: int) -> Dictionary:
		return HeroWay.search(storage, from, dest, from.distance_to(dest), false, most)


# Where the hero's way to a foe ends (hero.gd: against its body, 0.4 m at most between them): is each within the other's reach?
func _beside(s, fight, places: Array) -> bool:
	const FOE := 0.45
	const HERO := 0.38
	const WARG := 1252106
	var reach: float = fight.monster(WARG).attack.reach
	var hers := 1.0      # (hero.gd: a basic attack's reach without one of its own)
	var n := 0
	var steep := 0
	var no_foe := 0
	var no_hero := 0
	var worst := 0.0
	var before := 0
	for p in places:
		var at = s.nav_floor(p, 2)
		if at == null:
			continue
		for k in 16:
			for off in [0.05, 0.4]:
				var q: Vector3 = at + Vector3(FOE + HERO + off, 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 16.0)
				var g = s.nav_floor(q, 0)
				if g == null or absf(g.z - at.z) > 1.5 or not s.nav_straight(at, Vector3(q.x, q.y, g.z)):
					continue
				n += 1
				# (as reach.gd counts it, and as it was counted before: in a straight line)
				var far: float = Reach.apart(Vector3(q.x, q.y, g.z), at) - FOE - HERO
				before += int(Vector3(q.x, q.y, g.z).distance_to(at) - FOE - HERO > minf(reach, hers))
				worst = maxf(worst, far)
				steep += int(absf(g.z - at.z) >= 0.5)
				no_foe += int(far > reach)
				no_hero += int(far > hers)
	print("check: %d places beside them, %d with a rise of 0.5 m or more: out of a warg's reach (%.1f m) at %d, out of a hero's of %.1f m at %d; the farthest %.2f m; by the straight line %d were out of reach" % [n, steep, reach, no_foe, hers, no_hero, worst, before])
	return n > 0 and no_foe + no_hero == 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check: FAIL <game dir> <definitions.json>")
		get_tree().quit(1)
		return
	var world := 69068
	var at := Vector2.INF
	var radius := 80.0
	var nth := 0
	for a in args:
		if a.begins_with("world="):
			world = int(a.substr(6))
		elif a.begins_with("at="):
			at = Vector2(float(a.substr(3).get_slice(",", 0)), float(a.substr(3).get_slice(",", 1)))
		elif a.begins_with("nth="):
			nth = int(a.substr(4))
		elif a.begins_with("radius="):
			radius = float(a.substr(7))
	# the world's own places, of the subzones named so
	var zone := "Frac_"
	for a in args:
		if a.begins_with("zone="):
			zone = a.substr(5)
	var sets := PackedInt32Array()
	var scenes := {}      # (a tile's own places are in its frame, not the world's)
	for e in s.toc_entries(33):
		scenes[String(e.name)] = true
	for e in s.toc_entries(24):
		if not scenes.has(String(e.name).get_slice(" (", 0)) and String(e.name).begins_with(zone) and String(e.name).contains(" (Population"):
			sets.append(int(e.id))
	var d: Dictionary = s.marker_sets_layout(sets) if not sets.is_empty() else {}
	var wild := []
	var there: PackedFloat32Array = d.get("spawn_at", PackedFloat32Array())
	for i in there.size() / 4:
		var p := Vector3(there[i * 4], there[i * 4 + 1], there[i * 4 + 2])
		wild.append(p)
	if at == Vector2.INF:      # where most stand
		var by := {}
		for p in wild:
			var k := Vector2i(floori(p.x / 96.0), floori(p.y / 96.0))
			by[k] = int(by.get(k, 0)) + 1
		var keys: Array = by.keys()
		keys.sort_custom(func(x, y): return by[x] > by[y] or (by[x] == by[y] and x < y))
		var k: Vector2i = keys[nth] if nth < keys.size() else Vector2i.ZERO
		at = Vector2(k.x * 96.0 + 48.0, k.y * 96.0 + 48.0)
		print("check: %d places in %d sets of %s; the %d. fullest square, round %s, has %d" % [wild.size(), sets.size(), zone, nth, at, by.get(k, 0)])
	var w: Dictionary = s.world_layout(world)
	var chunks := []
	for c in w.chunks:
		if Vector2(c.position.x + 48.0, c.position.y + 48.0).distance_to(at) < radius:
			chunks.append(c)
	var t := Time.get_ticks_msec()
	var cols: int = s.nav_build(chunks)
	print("check: %d chunks round %s, %d columns, %d ms" % [chunks.size(), at, cols, Time.get_ticks_msec() - t])
	var fight := Combat.new(s)
	var foes: Array = wild.filter(func(p): return Vector2(p.x, p.y).distance_to(at) < 48.0).map(func(p): return [0, p])
	var is_foe := {}
	for c in chunks:
		var l: Dictionary = s.scene_layout(int(c.scene))
		var acts: PackedInt32Array = l.get("instance_actors", PackedInt32Array())
		var xf: PackedFloat32Array = l.transforms
		var put := Transform3D(Basis(c.rotation as Quaternion), c.position as Vector3)
		for i in acts.size():
			var who := acts[i]
			if who <= 0:
				continue
			if not is_foe.has(who):
				is_foe[who] = not fight.monster(who).is_empty()
			if is_foe[who]:
				foes.append([who, put * Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])])
		var kinds: PackedInt64Array = l.get("spawn_kinds", PackedInt64Array())
		var sp: PackedFloat32Array = l.get("spawn_at", PackedFloat32Array())
		for i in kinds.size():
			foes.append([0, put * Vector3(sp[i * 4], sp[i * 4 + 1], sp[i * 4 + 2])])
	var stage := Stage.new()
	stage.storage = s
	add_child(stage)
	var hero := Node3D.new()
	add_child(hero)
	fight.ambient = stage
	fight.hero = hero
	var on := 0
	var off := []          # no standing place in its own column within 1 m of its feet
	var was_none := 0      # the search from its own place gives no way
	var now_none := []
	for f in foes:
		var p: Vector3 = f[1]
		var own = s.nav_floor(p, 0)
		var stands: bool = own != null and absf(own.z - p.z) <= 1.0
		on += int(stands)
		# a hero 6 to 12 m off on open ground
		var from = null
		for k in 16:
			var g = s.nav_stand(p + Vector3(8, 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 16.0), 2)
			if g != null and absf(g.z - p.z) < 6.0:
				from = g
				break
		if from == null:
			continue
		var before: Dictionary = stage.way_near(p, from, 4000)
		var none: bool = (before.path as PackedVector3Array).size() < 2
		if not stands or none:
			off.append("%d at %s, grid %s, %s" % [f[0], p.snapped(Vector3.ONE * 0.1), own, "no way" if none else "a way"])
		was_none += int(none)
		var a := {"node": Node3D.new(), "path": PackedVector3Array(), "path_i": 0}
		add_child(a.node)
		a.node.position = p
		fight._places_left = 4000
		fight._way(a, from)
		if (a.path as PackedVector3Array).size() < 2:
			now_none.append(p)
	print("check: %d places of foes, %d on the grid; %d without a way from their own place before, %d now" % [foes.size(), on, was_none, now_none.size()])
	for o in off.slice(0, 25):
		print("  ", o)
	var by := _beside(s, fight, foes.map(func(f): return f[1]))
	print("check: ", "all passed" if by and not foes.is_empty() and now_none.size() * 20 <= foes.size() else "FAILED: %s" % [now_none.slice(0, 10)])
	get_tree().quit(0 if by and not foes.is_empty() and now_none.size() * 20 <= foes.size() else 1)
