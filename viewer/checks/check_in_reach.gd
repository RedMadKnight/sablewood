# The thing in focus (ambient.gd focus) is chosen among the few in whose reach the hero may soon be: it is the one a look at all
# gives, as he walks and things come and go; and the cells (near.gd) are those made anew when things came. Made up. No game files.
#   Godot --headless --path <repo> res://viewer/checks/check_in_reach.tscn
extends Node3D

const Ambient = preload("res://viewer/ambient.gd")
const Near = preload("res://viewer/near.gd")
var bad := 0


class Store:
	func record_json(_i): return "null"
	func info(): return {}
	func sno_info(_i): return {}
	func sno_name(_i): return "x"
	func toc_entries(_g): return []


class Hero extends Node3D:
	var talk_spots := []
	var player = null


# The records' part: some kinds reach far, most by their own body.
class Facts extends Ambient.Stats:
	func facts(actor: int) -> Dictionary:
		return {"reach": {3: 5.0, 4: 2.5}.get(actor, 0.0), "monster": false, "radius": -1.0}


func _all(amb, p: Vector3, spots: Array) -> Dictionary:
	var best := {}
	var best_d := INF
	for a in amb.actors:
		var o: Vector3 = a.node.position
		var d := Vector2(p.x - o.x, p.y - o.y).length()
		if d < best_d and absf(p.z - o.z) <= 2.5 and d <= amb.interact_distance(a) and amb.usable(a, spots):
			best_d = d
			best = a
	return best


func _ready() -> void:
	preload("res://viewer/stats.gd")._attributes = {"": {}}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var hero := Hero.new()
	add_child(hero)
	var amb = Ambient.new()
	add_child(amb)
	amb.set_process(false)
	amb.setup(Store.new(), [], null)
	amb.hero = hero
	amb.stats = Facts.new(Store.new())
	var part := Node3D.new()
	add_child(part)
	var some := func(n: int) -> Array:
		var out := []
		for i in n:
			var node := Node3D.new()
			part.add_child(node)
			node.position = Vector3(rng.randf_range(0, 40), rng.randf_range(0, 40), 0)
			out.append({"node": node, "holder": part, "clips": {}, "actor": rng.randi_range(1, 20)})
		return out
	amb.add(some.call(600))
	var wrong := 0
	var found := 0
	var cells := 0
	var p := Vector3(5, 5, 0)
	var go := Vector3(0.2, 0.13, 0)      # m a step: what a hero goes in a frame
	for step in 400:
		p += go
		if p.x < 0 or p.x > 40: go.x = -go.x
		if p.y < 0 or p.y > 40: go.y = -go.y
		if step % 7 == 0:
			amb.add(some.call(3))
		if step % 50 == 49:
			var gone = amb.actors[rng.randi() % amb.actors.size()]
			amb.actors = amb.actors.filter(func(a): return not is_same(a, gone))
		amb._look_where()
		var spots: Array = amb.actors.slice(step % 100, step % 100 + 250).map(func(a): return a.node.position)
		var a: Dictionary = amb.focus(p, spots)
		var b := _all(amb, p, spots)
		found += 0 if b.is_empty() else 1
		wrong += 0 if (a.is_empty() and b.is_empty()) or is_same(a, b) else 1
		if step % 10 == 0:
			var anew := Near.new()
			anew.refresh(amb.actors)
			if anew.near(p, 9.0) != amb._where.near(p, 9.0):
				cells += 1
	for l in [[wrong == 0 and found > 100, "%d of 400 steps have another thing in focus than a look at all gives (%d have one)" % [wrong, found]],
			[cells == 0, "%d of 40 looks at the cells give others than cells made anew" % cells]]:
		print("check: %s %s" % ["ok  " if l[0] else "FAIL", l[1]])
		bad += 0 if l[0] else 1
	print("check: all well" if bad == 0 else "check: failed")
	get_tree().quit(0 if bad == 0 else 1)
