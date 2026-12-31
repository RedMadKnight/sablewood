# What a kill leaves lies on the ground till the hero takes it.
#
# From the game's files:
#   the item's snoActor                         the model that lies there (each item has one: a sword its own, a ring a "flippy")
#   globals (group 21) GlobalFlippyData 1880866
#     arFlippyHangTime[quality]                 s it flies from the body to its place
#     tItemConfiguration.tLootBeams[quality].snoEffects[tier], tUniqueLootBeam, tSetLootBeam, tMythicLootBeam
#                                               the effect group that stands over it: the beam, the motes, the sound round it
#     ...snoLandSoundEffects[quality], snoUnique/Set/MythicLandSoundEffect    the sound as it lands
#     ...snoPickupEffects[quality], snoUnique/Set/MythicPickupEffect          the effect as it is taken
#   GlobalData flItemCylinderRadius, flItemCylinderHeight                     what a click on it hits
# HYPOTHESIS: snoEffects' places are the item's tiers (their names: _switch, _sacred, _ancestral): 0 plain, 2 ancestral.
# OURS: the height of the flight's arc (loot.arc), the place it falls to (monster_casts.gd _spot), how long it lies
# (loot.lies, 0: till taken), the name over it, and that a bot takes what lies about by itself. Gold goes to the purse at once.
extends Node3D

const Rules = preload("res://viewer/rules.gd")
const AreaSound = preload("res://viewer/area_sound.gd")

const FLIPPY := 1880866
const GLOBALS := 1360
const UNIQUE := 4      # items.gd QUALITY_…
const MYTHIC := 5
const SET := 6

signal taken(thing: Dictionary)      # {item, gold, actor}

var inventory = null
var ambient = null
var combat = null
var item_sound = null
var font: Font = null         # the game's own, for the names
var alone := false            # a bot plays: it takes what lies near

var _lie := []                # [{node, actor, radius, fallen: the item, on, from, to, t, hang, down}] (ambient.gd extra_things)
var _gone := []               # [{node, on, left}]: the effect of the taking
var _models := {}             # an item's actor -> thrown.gd _read_one's
var _asked := []
var _data := {}               # what the globals say (the worker's)
var _streams := {}
var _reading := false


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else int(v) if v is float or v is int else -1


## The globals' word on dropped things (the worker's, or a check's).
static func read(st) -> Dictionary:
	var g = JSON.parse_string(st.record_json(FLIPPY))
	var all = JSON.parse_string(st.record_json(GLOBALS))
	if not (g is Dictionary) or not (g.get("ptContent") is Array) or (g.ptContent as Array).is_empty():
		return {}
	var of: Dictionary = g.ptContent[0]
	var its: Dictionary = of.get("tItemConfiguration", {})
	var row := func(b) -> Array: return (b.get("snoEffects", []) as Array).map(_sno) if b is Dictionary else []
	var out := {"hang": of.get("arFlippyHangTime", []), "beams": (its.get("tLootBeams", []) as Array).map(row), "lands": (its.get("snoLandSoundEffects", []) as Array).map(_sno),
		"takes": (its.get("snoPickupEffects", []) as Array).map(_sno), "radius": 0.5, "height": 0.4}
	for k in [[UNIQUE, "Unique"], [SET, "Set"]]:
		out["beam%d" % k[0]] = row.call(its.get("t%sLootBeam" % k[1]))
	out["beam%d" % MYTHIC] = [_sno(its.get("tMythicLootBeam"))]
	for k in [[UNIQUE, "Unique"], [SET, "Set"], [MYTHIC, "Mythic"]]:
		out["land%d" % k[0]] = _sno(its.get("sno%sLandSoundEffect" % k[1]))
		out["take%d" % k[0]] = _sno(its.get("sno%sPickupEffect" % k[1]))
	if all is Dictionary and all.get("ptContent") is Array and not (all.ptContent as Array).is_empty():
		out.radius = float(all.ptContent[0].get("flItemCylinderRadius", 0.5))
		out.height = float(all.ptContent[0].get("flItemCylinderHeight", 0.4))
	return out


## {beam, land, take, hang} of an item of `quality`, `tier` 0 plain, 2 ancestral.
static func of_quality(data: Dictionary, quality: int, tier: int) -> Dictionary:
	if data.is_empty():
		return {}
	var plain := quality < UNIQUE
	var row: Array = (data.beams[quality] if quality < (data.beams as Array).size() else []) if plain else data["beam%d" % quality]
	var n := tier if tier < row.size() and int(row[tier]) > 0 else 0
	return {"beam": int(row[n]) if not row.is_empty() else -1,
		"land": int(data.lands[quality]) if plain and quality < (data.lands as Array).size() else -1 if plain else int(data["land%d" % quality]),
		"take": int(data.takes[quality]) if plain and quality < (data.takes as Array).size() else -1 if plain else int(data["take%d" % quality]),
		"hang": float(data.hang[mini(quality, (data.hang as Array).size() - 1)]) if not (data.hang as Array).is_empty() else 0.0}


## The item falls beside `from`, a place in ambient's frame. false: nothing can lie here (the caller gives it at once).
func put(item: Dictionary, by: int, from: Vector3) -> bool:
	if ambient == null or not is_instance_valid(ambient) or combat == null or item.is_empty():
		return false
	var body := Node3D.new()
	body.position = from
	var to: Vector3 = combat.casts._spot(combat, {"node": body, "radius": 0.3})
	(ambient as Node).add_child(body)
	var a := {"node": body, "actor": -1, "radius": float(_data.get("radius", 0.5)), "fallen": item, "by": by, "on": {}, "from": from, "to": to, "t": 0.0, "down": false,
		"worn": false}
	_lie.append(a)
	_ask()
	return true


# What the first drop needs and what each one's model is: the worker's, one job for all that wait.
func _ask() -> void:
	var view: Node = ambient._view() if ambient.has_method("_view") else null
	var game: Node = ambient._game() if ambient.has_method("_game") else null
	if _reading or view == null or game == null or game.busy:
		return
	var want := []
	for a in _lie:
		var sno := int(a.fallen.get("sno", 0))
		if not a.worn and not _models.has(sno) and not want.has(sno):
			want.append(sno)
	if want.is_empty() and not _data.is_empty():
		return
	var tex: int = game.scene_texture_size() if int(view.tex_max) < 0 else int(view.tex_max)
	var l := int(view.lod)
	var first := _data.is_empty()
	_reading = game.run(func():
			var out := {"models": {}, "data": read(game.storage) if first else {}, "streams": {}}
			var fight = load("res://viewer/combat.gd").new(game.storage)
			var thrown = load("res://viewer/thrown.gd")
			for sno in want:
				var act := _sno(fight._rec(sno).get("snoActor"))
				out.models[sno] = thrown._read_one(view, game, fight, {"actor": act, "look": 0}, l, tex) if act > 0 else {}
			if first and not (out.data as Dictionary).is_empty():
				for id in (out.data.lands as Array) + [out.data["land%d" % UNIQUE], out.data["land%d" % SET], out.data["land%d" % MYTHIC]]:
					var got: Array = AreaSound.read_shot(game.storage, int(id))
					if got[0] != null:
						out.streams[int(id)] = got[0]
			return out,
		func(r):
			_reading = false
			if r is Dictionary:
				_models.merge(r.models, true)
				_streams.merge(r.streams)
				if first:
					_data = r.data)


## Those that lie, as state_looks.gd shows them.
func bodies() -> Array:
	var most := Rules.whole("loot.beams_most", 10)
	return (_lie.filter(func(a): return a.down and a.on.has("shows")).slice(-most) + _gone).map(func(a): return [a.on, a.node, -1, false, 0.3])


## What a click may take (ambient.gd extra_things).
func things() -> Array:
	return _lie.filter(func(a): return a.down and is_instance_valid(a.node))


func tick(dt: float, hero) -> void:
	if ambient == null or not is_instance_valid(ambient):
		return
	_ask()
	for a in _lie:
		if not is_instance_valid(a.node):
			continue
		var q := int(a.fallen.get("quality", 0))
		var says := of_quality(_data, q, 2 if int(a.fallen.get("quality_modifier", 0)) == 2 else 0)
		var sno := int(a.fallen.get("sno", 0))
		if not a.worn and _models.has(sno):
			a.worn = true
			_wear(a, _models[sno])
		a.t += dt
		if a.down:
			continue
		var hang := maxf(0.05, float(says.get("hang", 0.5)))
		var part := clampf(float(a.t) / hang, 0.0, 1.0)
		(a.node as Node3D).position = (a.from as Vector3).lerp(a.to, part) + Vector3(0, 0, sin(part * PI) * Rules.num("loot.arc", 1.2))
		if part >= 1.0 and not says.is_empty():
			a.down = true
			if int(says.beam) > 0:
				a.on["shows"] = {"fx%d" % int(says.beam): {"left": INF, "clip": false}}
			_sound(int(says.land), a.to)
			if item_sound != null and is_instance_valid(item_sound):
				item_sound.act(a.fallen, "land")
			_name(a)
	for g in _gone:
		g.left -= dt
		if float(g.left) <= 0.0 and is_instance_valid(g.node):
			(g.node as Node).queue_free()
	_gone = _gone.filter(func(g): return float(g.left) > 0.0 and is_instance_valid(g.node))
	for a in _lie:      # (its world was left with it: OURS, it is in the bag then)
		if not is_instance_valid(a.node) and inventory != null:
			inventory.add(a.fallen)
	_lie = _lie.filter(func(a): return is_instance_valid(a.node))
	if hero is Node3D and is_instance_valid(hero):
		var near: float = Rules.num("loot.bot_takes", 30.0) if alone else Rules.num("loot.walk_over", 0.0)
		if near > 0.0:
			for a in things():
				if float(a.t) > 5.0 and (a.node as Node3D).position.distance_to((hero as Node3D).position) <= near:
					take(a)


func _wear(a: Dictionary, m: Dictionary) -> void:
	if not (m.get("made") is PackedScene):
		return
	var model := (m.made as PackedScene).instantiate() as Node3D
	for c in model.get_children():      # (the GLB's Y-up turn undone, as thrown.gd _put)
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	model.name = "Model"
	(a.node as Node3D).add_child(model)


func _name(a: Dictionary) -> void:
	if not Rules.flag("loot.names", true):
		return
	var l := Label3D.new()
	l.text = String(a.fallen.get("name", ""))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0006
	l.font_size = 26
	l.outline_size = 8
	if font != null:
		l.font = font
	l.position = Vector3(0, 0, 0.7)
	var colors: Array = load("res://viewer/ui_inventory.gd").QUALITY_COLORS
	var q := int(a.fallen.get("quality", 0))
	l.modulate = colors[q][1] if q >= 0 and q < colors.size() else Color.WHITE
	(a.node as Node3D).add_child(l)


func _sound(id: int, at: Vector3) -> void:
	var view: Node = ambient._view() if ambient.has_method("_view") else null
	if id <= 0 or not _streams.has(id) or view == null:
		return
	if view.area_sound != null and is_instance_valid(view.area_sound):
		view.area_sound.take_streams({id: _streams[id]})
	if view.clip_sound != null and is_instance_valid(view.clip_sound) and not view.clip_sound.muted:
		view.clip_sound._play(id, at, "a thing fallen")


## The hero takes it: into the bag, or it stays where it lies when there is no room. Whether it was taken.
func take(a: Dictionary) -> bool:
	if not a.has("fallen") or not _lie.any(func(o): return is_same(o, a)):
		return false
	if inventory != null and int(inventory.add(a.fallen)) != 0:
		if not a.has("no_room"):
			a["no_room"] = true
			print("loot: no room in the bag for %s" % String(a.fallen.get("name", "?")))
		return false
	_lie = _lie.filter(func(o): return not is_same(o, a))
	var says := of_quality(_data, int(a.fallen.get("quality", 0)), 0)
	a.on.erase("shows")
	for c in (a.node as Node).get_children():
		c.queue_free()
	if int(says.get("take", -1)) > 0:
		a.on["shows"] = {"fx%d" % int(says.take): {"left": INF, "clip": false}}
	a["left"] = 2.0
	_gone.append(a)
	print("loot: takes %s" % String(a.fallen.get("name", "?")))
	taken.emit({"item": a.fallen, "gold": 0, "actor": int(a.by)})
	return true


## Before a save that ends the play, or as the world is left: what still lies goes to the bag (OURS: the game leaves it).
func take_all() -> void:
	for a in _lie.duplicate():
		if is_instance_valid(a.node):
			take(a)
		elif inventory != null:
			inventory.add(a.fallen)
	_lie.clear()
