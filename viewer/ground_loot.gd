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
# (loot.lies, 0: till taken), the name over it, and that a bot takes what lies about by itself.
#     arFlippyDefaultParticleSystems[quality]   what trails it as it flies, where its actor names nothing of its own (snoLootFlippyParticle)
#     ...snoDefaultGreaterAffixLandSoundEffect, snoMythicGreaterAffixLandSoundEffect   the sound as one with a greater affix lands
# Gold and the other currencies lie in heaps by the amount and are taken by walking near: ground_currency.gd.
extends Node3D

const Rules = preload("res://viewer/rules.gd")
const AreaSound = preload("res://viewer/area_sound.gd")
const Currency = preload("res://viewer/ground_currency.gd")

const FLIPPY := 1880866
const GLOBALS := 1360
const UNIQUE := 4      # items.gd QUALITY_…
const MYTHIC := 5
const SET := 6

signal taken(thing: Dictionary)      # {item, gold, actor}; of a currency besides {currency, amount}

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


static var _of_play: WeakRef = null      # the one in play (leave)


func _enter_tree() -> void:
	_of_play = weakref(self)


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
		"takes": (its.get("snoPickupEffects", []) as Array).map(_sno), "radius": 0.5, "height": 0.4,
		"trails": (of.get("arFlippyDefaultParticleSystems", []) as Array).map(_sno), "greater": _sno(its.get("snoDefaultGreaterAffixLandSoundEffect")),
		"greater_mythic": _sno(its.get("snoMythicGreaterAffixLandSoundEffect")), "currencies": Currency.read(st),
		"currency_takes": ((of.get("tCurrencyConfiguration", {}) as Dictionary).get("snoPickupEffects", []) as Array).map(_sno)}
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


## The sound of the greater affixes of an item that lands, -1 when it has none.
static func greater_sound(data: Dictionary, item: Dictionary) -> int:
	if not (item.get("affixes", []) as Array).any(func(x): return x is Dictionary and bool(x.get("is_greater_affix", false))):
		return -1
	return int(data.get("greater_mythic" if int(item.get("quality", 0)) == MYTHIC else "greater", -1))


## A heap of a currency falls beside `from`. false: nothing can lie here (the caller gives it at once).
func put_currency(currency: int, amount: int, by: int, from: Vector3) -> bool:
	return amount > 0 and put({"currency": currency, "amount": amount, "quality": 0, "name": ""}, by, from)


## What another thing than a kill leaves (a chest: {gold, items}) falls beside `from`, a place in ambient's frame, by the same rules as a
## kill's (loot.gold_to_purse, loot.items_to_bag). What of it could not lie comes back, of the same shape: the caller gives it at once.
## Static, so that the caller needs no word of the play's `ground`; with none in play everything comes back. `by`: the actor it comes of.
static func leave(goods: Dictionary, by: int, from: Vector3) -> Dictionary:
	var g = _of_play.get_ref() if _of_play != null else null
	if g == null or not is_instance_valid(g) or (g as Node).is_queued_for_deletion():
		return goods
	var rest := goods.duplicate()
	var gold := int(goods.get("gold", 0))
	if gold > 0 and not Rules.flag("loot.gold_to_purse", false) and g.put_currency(0, gold, by, from):
		rest["gold"] = 0
	if not Rules.flag("loot.items_to_bag", false):
		rest["items"] = (goods.get("items", []) as Array).filter(func(i): return not g.put(i, by, from))
	return rest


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
		if not a.fallen.has("sno"):
			continue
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
				var says := Currency.of_item(game.storage, sno)
				var one := func(act: int, look: int) -> Dictionary: return thrown._read_one(view, game, fight, {"actor": act, "look": look}, l, tex) if act > 0 else {}
				out.models[sno] = one.call(says.actor, 0)
				out.models[sno]["says"] = says
				for id in [says.hover, says.flies]:
					if int(id) > 0 and not _streams.has(int(id)):
						var heard: Array = AreaSound.read_shot(game.storage, int(id))
						if heard[0] != null:
							out.streams[int(id)] = heard[0]
				if says.flying > 0:
					out.models[sno]["flying"] = one.call(says.flying, 0)
				if says.still != 0:
					out.models[sno]["still"] = one.call(says.actor, says.still)
			if first and not (out.data as Dictionary).is_empty():
				for id in (out.data.lands as Array) + [out.data["land%d" % UNIQUE], out.data["land%d" % SET], out.data["land%d" % MYTHIC], out.data.greater, out.data.greater_mythic]:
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
	var seen := _lie.filter(func(a): return a.on.has("shows"))
	var things_first := seen.filter(func(a): return not a.fallen.has("amount")).slice(-most)
	var heaps := seen.filter(func(a): return a.fallen.has("amount"))
	return (_gone + things_first + heaps.slice(-maxi(0, most - things_first.size())) if things_first.size() < most else _gone + things_first).map(func(a): return [a.on, a.node, -1, false, 0.3])


## What a click may take (ambient.gd extra_things).
func things() -> Array:
	return _lie.filter(func(a): return a.down and is_instance_valid(a.node) and not _by_itself(a))


# Whether it is taken by walking near alone (bIsAutoPickup).
func _by_itself(a: Dictionary) -> bool:
	return a.fallen.has("amount") and bool(_data.get("currencies", {}).get(int(a.fallen.currency), {}).get("auto", true))


func tick(dt: float, hero) -> void:
	if ambient == null or not is_instance_valid(ambient):
		return
	_ask()
	for a in _lie:
		if not is_instance_valid(a.node):
			continue
		if a.fallen.has("amount") and not a.fallen.has("sno") and not _data.is_empty():
			a.fallen["sno"] = Currency.heap(_data.currencies, int(a.fallen.currency), int(a.fallen.amount))
		var q := int(a.fallen.get("quality", 0))
		var says := of_quality(_data, q, 2 if int(a.fallen.get("quality_modifier", 0)) == 2 else 0)
		var sno := int(a.fallen.get("sno", 0))
		var known: bool = _models.has(sno)
		var its: Dictionary = _models.get(sno, {}).get("says", {})
		if known and its.get("place", 0) == Currency.GOLD:
			says = {"beam": -1, "land": -1, "take": -1, "hang": float(_data.hang[mini(Currency.GOLD, (_data.hang as Array).size() - 1)]) if not (_data.hang as Array).is_empty() else 0.5}
		if a.fallen.has("amount") and not says.is_empty():
			says.beam = -1      # (tCurrencyConfiguration.tLootBeams: none of them)
		if not a.worn and known:
			a.worn = true
			if not a.down:
				_sound(int(its.get("flies", -1)), a.to)      # (ptItemData.snoFlippySoundOverride: 51 kinds of things)
			_wear(a, _models[sno].flying if not a.down and not (_models[sno].get("flying", {}) as Dictionary).is_empty() else _models[sno])
			if not a.down:
				var trails: Array = _data.get("trails", [])
				var trail := int(its.get("trail", -1))
				if trail <= 0 and not trails.is_empty():
					trail = int(trails[clampi(int(its.get("place", 0)) if a.fallen.has("amount") else q, 0, trails.size() - 1)])
				if trail > 0:
					a.on["shows"] = {"fx%d" % trail: {"left": INF, "clip": false}}
		a.t += dt
		if a.down:
			a["lay"] = float(a.get("lay", 0.0)) + dt
			if known and not a.has("still") and int(its.get("still", 0)) != 0 and float(a.lay) >= float(its.still_after):
				a["still"] = true
				_wear(a, _models[sno].get("still", {}))
			continue
		var hang := maxf(0.05, float(says.get("hang", 0.5)))
		var part := clampf(float(a.t) / hang, 0.0, 1.0)
		(a.node as Node3D).position = (a.from as Vector3).lerp(a.to, part) + Vector3(0, 0, sin(part * PI) * Rules.num("loot.arc", 1.2))
		if part >= 1.0 and not says.is_empty():
			a.down = true
			a.on.erase("shows")
			if known and _models[sno].has("flying"):
				_wear(a, _models[sno])
			if int(says.beam) > 0:
				a.on["shows"] = {"fx%d" % int(says.beam): {"left": INF, "clip": false}}
			elif a.fallen.has("amount") and int(its.get("actor", -1)) > 0:      # its own record's glow and what it does to the grass
				a.on["shows"] = {"fx%d" % int(its.actor): {"left": INF, "clip": false}}
			_sound(int(says.land), a.to)
			_sound(greater_sound(_data, a.fallen), a.to)
			if item_sound != null and is_instance_valid(item_sound):
				item_sound.act(a.fallen, "land")
			_name(a)
	for g in _gone:
		g.left -= dt
		if float(g.left) <= 0.0 and is_instance_valid(g.node):
			(g.node as Node).queue_free()
	_gone = _gone.filter(func(g): return float(g.left) > 0.0 and is_instance_valid(g.node))
	for a in _lie:      # (its world was left with it: OURS, it is in the bag then)
		if not is_instance_valid(a.node):
			_keep(a)
	_lie = _lie.filter(func(a): return is_instance_valid(a.node))
	if hero is Node3D and is_instance_valid(hero):
		var near: float = Rules.num("loot.bot_takes", 30.0) if alone else Rules.num("loot.walk_over", 0.0)
		if near > 0.0:
			for a in things():
				if float(a.t) > 5.0 and (a.node as Node3D).position.distance_to((hero as Node3D).position) <= near:
					take(a)
		_under_cursor()
		var reach := near if alone else currency_reach(hero)
		for a in _lie.duplicate():
			if a.down and _by_itself(a) and (a.node as Node3D).position.distance_to((hero as Node3D).position) <= reach:
				take(a)


# The thing under the cursor is heard as it comes to be so (ptItemData.snoFlippyMouseoverSound, "Play_UI_INV_Sword_Hover": 6,637 kinds).
# OURS: it is the one nearest the cursor within loot.hover_within pixels of it.
var _over = null
func _under_cursor() -> void:
	var view := (ambient as Node).get_viewport() if ambient is Node and (ambient as Node).is_inside_tree() else null
	var cam := view.get_camera_3d() if view != null else null
	if cam == null:
		return
	var least := Rules.num("loot.hover_within", 40.0)
	var now = null
	for a in _lie:
		if not a.down or not is_instance_valid(a.node) or cam.is_position_behind((a.node as Node3D).global_position):
			continue
		var d := cam.unproject_position((a.node as Node3D).global_position).distance_to(view.get_mouse_position())
		if d < least:
			least = d
			now = a
	if now != null and not is_same(now, _over):
		_sound(int((_models.get(int(now.fallen.get("sno", 0)), {}).get("says", {}) as Dictionary).get("hover", -1)), (now.node as Node3D).position)
	_over = now


## From how far the hero takes a currency up by walking near it, m; -1: he does not (the attribute No_AutoPickup).
func currency_reach(hero) -> float:
	var out: float = Rules.num("loot.currency_reach", 2.5)
	var stats = combat.get("stats") if combat != null else null
	if stats != null:
		var level := int(hero.get("level")) if hero.get("level") != null else 1
		if float(stats._number("No_AutoPickup", level)) > 0.0:
			return -1.0
		out += float(stats._number("Gold_PickUp_Radius", level))
	return out


# Into the bag, or a currency to the purse. Whether there was room.
func _keep(a: Dictionary) -> bool:
	if inventory == null:
		return true
	if a.fallen.has("amount"):
		inventory.add_currency(int(a.fallen.currency), int(a.fallen.amount))
		return true
	return int(inventory.add(a.fallen)) == 0


func _wear(a: Dictionary, m: Dictionary) -> void:
	if not (m.get("made") is PackedScene):
		return
	var old := (a.node as Node3D).get_node_or_null("Model")
	if old != null:
		old.name = "Gone"
		old.queue_free()
	var model := (m.made as PackedScene).instantiate() as Node3D
	for c in model.get_children():      # (the GLB's Y-up turn undone, as thrown.gd _put)
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	model.name = "Model"
	model.scale = Vector3.ONE * (m.get("size", Vector2(1, 0)) as Vector2).x      # (actor_size.gd: a ring is 1.5 times its model, a book half)
	model.position.z += float((m.get("says", {}) as Dictionary).get("rises", 0.0))      # (flLootFlippyLandingHeight)
	(a.node as Node3D).add_child(model)
	if m.has("anim"):      # (the coins' own motion, from their material)
		var player := AnimationPlayer.new()
		model.add_child(player)
		var lib := AnimationLibrary.new()
		lib.add_animation("fall", m.anim)
		player.add_animation_library("", lib)
		player.play("fall")


func _name(a: Dictionary) -> void:
	if not Rules.flag("loot.names", true) or a.fallen.has("amount"):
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
	if not _keep(a):
		if not a.has("no_room"):
			a["no_room"] = true
			print("loot: no room in the bag for %s" % String(a.fallen.get("name", "?")))
		return false
	_lie = _lie.filter(func(o): return not is_same(o, a))
	var says := of_quality(_data, int(a.fallen.get("quality", 0)), 0)
	a.on.erase("shows")
	for c in (a.node as Node).get_children():
		c.queue_free()
	var takes := [int(says.get("take", -1))]
	if a.fallen.has("amount"):
		var its: Dictionary = _models.get(int(a.fallen.get("sno", 0)), {}).get("says", {})
		var all: Array = _data.get("currency_takes", [])
		takes = [int(all[int(its.get("place", 0))]) if int(its.get("place", 0)) < all.size() else -1] + (its.get("taken", []) as Array)
		if item_sound != null and is_instance_valid(item_sound) and a.fallen.has("sno"):
			item_sound.act(a.fallen, "pickup")
	a.on["shows"] = {}
	for id in takes:
		if int(id) > 0:
			a.on.shows["fx%d" % int(id)] = {"left": INF, "clip": false}
	a["left"] = 2.0
	_gone.append(a)
	if a.fallen.has("amount"):
		taken.emit({"item": {}, "gold": int(a.fallen.amount) if int(a.fallen.currency) == 0 else 0, "actor": int(a.by), "currency": int(a.fallen.currency), "amount": int(a.fallen.amount)})
		return true
	print("loot: takes %s" % String(a.fallen.get("name", "?")))
	taken.emit({"item": a.fallen, "gold": 0, "actor": int(a.by)})
	return true


## Before a save that ends the play, or as the world is left: what still lies goes to the bag (OURS: the game leaves it).
func take_all() -> void:
	for a in _lie.duplicate():
		if is_instance_valid(a.node):
			take(a)
		else:
			_keep(a)
	_lie.clear()
