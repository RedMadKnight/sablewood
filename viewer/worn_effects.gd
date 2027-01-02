# What a look wears about it: the wisps of an armour, the fire of a blade, the glow of a mount's trophy.
# From the game: AppearanceDefinition.ptAppearanceMaterials[].ptSOAs[<the look>].snoEffectGroup (2,116 appearances: mostly heroes'
#   armour, weapons, mounts with their trophies, a hundred and some monsters). The model's file names them (model_export.cpp, docs/07 A7e);
#   the group is played as any other on a body (state_looks.gd "fx<group>@0"), at the hardpoints of the model that wears it.
# OURS: effects.worn (whether), effects.worn_most (on how many models at once, the nearest to the hero), effects.worn_reach (m).
# NOT SHOWN: on the hero of the menus (the wardrobe, the inventory's doll: they have no state_looks.gd) and on what is drawn many
#   at a time without nodes of its own (things of the scenery).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const GROUP := "wears_effects"
const EACH := 0.5      # OURS: how often the nearest are chosen anew, s

var _on := {}          # instance id of the node -> its body, as state_looks.gd tick() takes it
var _left := 0.0


## After a model's nodes are made from its file, on any thread: the one that wears effects is put in the group (kept in a
## PackedScene too). Gives the scene back.
static func sign(scene: Node) -> Node:
	if scene != null:
		for n in [scene] + scene.get_children():
			var ex = n.get_meta("extras") if n.has_meta("extras") else null
			if ex is Dictionary and ex.has("worn_effects"):
				n.add_to_group(GROUP, true)
	return scene


## For state_looks.gd tick(): the models of `world` nearest to `hero` that wear effects.
func bodies(world: Node, hero: Node3D, dt: float) -> Array:
	_left -= dt
	if _left <= 0.0:
		_left = EACH
		_choose(world, hero)
	return _on.values().filter(func(b): return is_instance_valid(b[1]) and (b[1] as Node3D).is_visible_in_tree())


func _choose(world: Node, hero: Node3D) -> void:
	var near := []
	if Rules.flag("effects.worn", true) and world != null and world.is_inside_tree() and hero != null and hero.is_inside_tree():
		var reach := Rules.num("effects.worn_reach", 30.0)
		for n in world.get_tree().get_nodes_in_group(GROUP):
			if n is Node3D and world.is_ancestor_of(n) and (n as Node3D).is_visible_in_tree():
				var far: float = (n as Node3D).global_position.distance_to(hero.global_position)
				if far <= reach:
					near.append([far, n])
		near.sort_custom(func(a, b): return a[0] < b[0])
		near.resize(mini(near.size(), Rules.whole("effects.worn_most", 8)))
	var now := {}
	for e in near:
		var id: int = e[1].get_instance_id()
		now[id] = _on[id] if _on.has(id) else body_of(e[1])
	_on = now


## One model as a body. Its number is that of its appearance below 0: the hardpoints are the model's own.
static func body_of(n: Node3D) -> Array:
	var ex: Dictionary = n.get_meta("extras")
	var shows := {}
	for g in ex.worn_effects:
		shows["fx%d@0" % int(g)] = {"left": INF, "clip": false}
	return [{"shows": shows}, n, -int(ex.appearance), false, 0.5]
