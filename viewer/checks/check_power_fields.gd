# What the powers' records say besides the damage (power_fields.gd, clip_phases.gd choices, prop_uses.gd, class_ways.gd):
#   Godot --headless --path . res://viewer/checks/check_power_fields.tscn -- <Diablo IV folder> <definitions.json>
extends Node

const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const Fields = preload("res://viewer/power_fields.gd")
const Phases = preload("res://viewer/clip_phases.gd")
const PropUses = preload("res://viewer/prop_uses.gd")
const ClassWays = preload("res://viewer/class_ways.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const DT := 1.0 / 30.0

class Field extends Fight.Arena:
	func near(p: Vector3, r: float) -> Array:
		return actors.filter(func(a): return (a.node as Node3D).position.distance_to(p) <= r)

var s
var c
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		bad += 1


func _ready() -> void:
	Rules.for_now("fight.godmode", 0)
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	c = Combat.new(s)
	c._rng.seed = 3
	c.props._rng.seed = 3
	var arena := Field.new()
	arena.stats = c.stats
	add_child(arena)
	var hero := Fight.Hero.new()
	add_child(hero)
	hero.combat = c
	c.attach(arena, hero)

	# all the powers' records
	var n := {"own noise": 0, "other row": 0, "silent weapon": 0, "opens": 0, "no spread": 0, "rate": 0, "own row": 0, "missing row": 0, "sided": 0, "near": 0, "inactive": 0, "upgrade picture": 0}
	var value := func(text): return float(text) if String(text).is_valid_float() else null
	for e in s.toc_entries(29):
		var p = JSON.parse_string(s.record_json(int(e.id)))
		if not (p is Dictionary):
			continue
		var pl: Array = p.arPayloads.filter(func(x): return x is Dictionary) if p.get("arPayloads") is Array else []
		var said := Fields.sounds(p, pl[0] if not pl.is_empty() else {})
		n["own noise"] += 1 if Fields.own_sound(said, true, false) > 0 or Fields.own_sound(said, false, true) > 0 else 0
		n["other row"] += 1 if int(said.row) > 0 else 0
		n["silent weapon"] += 0 if said.normal else 1
		n["opens"] += 1 if pl.any(func(x): return not Fields.vulnerable(x, value).is_empty()) else 0
		n["no spread"] += 1 if pl.any(func(x): return Fields.spread(x, value) == 0.0) else 0
		var way := Fields.approach(p)
		n["rate"] += 1 if int(way.rate) >= 0 else 0
		if way.row != "":
			n["own row"] += 1
			n["missing row"] += 1 if c.ways._row(s, way.row).is_empty() else 0
		for d in Phases.choices(p, value):
			n["sided"] += 1 if d[1].any(func(w): return w[0] == "side") else 0
			n["near"] += 1 if d[1].any(func(w): return w[0] == "near") else 0
		n["inactive"] += 1 if Fields.icons(p, {})[1] != 0 else 0
		for m in p.get("arMods", []):
			if m is Dictionary and int(m.get("hIconNormalOverride", 0)) != 0 and int(m.hIconNormalOverride) != int(p.get("hIconNormal", 0)):
				n["upgrade picture"] += 1 if Fields.icons(p, {int(m.szName): true})[0] == int(m.hIconNormalOverride) else 0
	print("check: of the powers %s" % [n])
	for k in n:
		_say((int(n[k]) > 0) == (k != "missing row"), "%s: %d" % [k, n[k]])

	# a condition is judged as it is written: to the left is above 0
	var half := func(): return 0.5
	_say(Phases.holds_now([["side", 0.79, 0.8, false]], 1.0, 1.0, half) and not Phases.holds_now([["side", 0.79, 0.8, false]], 1.0, -1.0, half), "left is not right")
	_say(Phases.holds_now([["near", 3.0, false], ["chance", 0.6]], 2.0, 0.0, half) and not Phases.holds_now([["near", 3.0, true]], 2.0, 0.0, half) and not Phases.holds_now([["chance", 0.4]], 2.0, 0.0, half), "near, far and by chance")

	# foes: the first of each kind that has it, out of some families known to have them (all 2400 take an hour to read)
	var has := {"side": null, "near": null, "sprints": null, "walks": null, "gathers": null, "noise": null, "opens": null, "eats": null}
	var seen := 0
	for e in s.toc_entries(1):
		var name := String(e.name).to_lower()
		if not ["harbinger", "realmwalker", "sanddweller", "azmodan", "ballista_phys", "werewolf_melee", "warg_frac", "abom_boss", "abysslord", "cannibal_boss"].any(func(w): return name.contains(w)) or name.begins_with("itm") or name.begins_with("prop"):
			continue
		if has.values().all(func(v): return v != null) or seen >= 260:
			break
		var m: Dictionary = c.monster(int(e.id))
		if m.is_empty() or (m.attack as Dictionary).is_empty():
			continue
		seen += 1
		for at in m.attacks:
			for o in at.get("others", []):
				for w in o[0]:
					if has.has(w[0]) and has[w[0]] == null:
						has[w[0]] = [int(e.id), at]
			var rate := int((at.get("comes", {}) as Dictionary).get("rate", -1))
			var is_of := {"sprints": rate == Fields.SPRINT and float(m.sprint) > float(m.run), "walks": rate == Fields.WALK and float(m.walk) > 0.0, "noise": Fields.own_sound(at.get("sounds", {}), false, true) > 0, "opens": at.get("lays", []).any(func(l): return l.has("vulnerable"))}
			for k in is_of:
				var yes: bool = is_of[k]
				if yes and has[k] == null:
					has[k] = [int(e.id), at]
		var row: Dictionary = (m.get("ways", {}) as Dictionary).get("move", {})
		if has.gathers == null and float(row.get("gathers", 0.0)) > 0.0 and (row.run as Vector2).x < (row.run as Vector2).y:
			has.gathers = [int(e.id), m.attacks[0]]
		if has.eats == null and not (m.get("props", {}) as Dictionary).is_empty():
			has.eats = [int(e.id), m.attacks[0]]
	for k in has:
		print("check: %s: %s" % [k, [s.sno_info(has[k][0]).name, has[k][1].name] if has[k] != null else "none of %d" % seen])
		_say(has[k] != null, "a foe of this kind: %s" % k)

	# which clip, by the side
	if has.side != null:
		var at: Dictionary = has.side[1]
		var picked := {}
		for off in [-2.5, -1.5, -0.8, 0.0, 0.8, 1.5, 2.5]:
			picked[c._one_of(at, 1.0, off).slot] = true
		print("check: %s by the side: %s" % [at.name, picked.keys()])
		_say(picked.size() > 1, "the side chooses the clip")

	# one frame of its way
	for k in ["walks", "sprints", "gathers"]:
		if has[k] == null:
			continue
		var m: Dictionary = c.monster(has[k][0])
		var a := arena.add(has[k][0], Vector3(0, 0, 0), ["idle", "walk", "run", "way_sprint"])
		a.path = PackedVector3Array([Vector3(200, 0, 0)])
		a["fight"] = {"state": "chase"}
		var paces := []
		for i in 40:
			c.ways.run(c, a, a.fight, m, 6.0, 1.0, DT, has[k][1])
			paces.append(snappedf(float(a.speed), 0.01))
		print("check: %s goes at %s .. %s m/s (walk %.1f, run %.1f, sprint %.1f)" % [k, paces[0], paces[-1], m.walk, m.run, m.sprint])
		if k == "walks" and float((m.ways.move as Dictionary).get("gathers", 0.0)) == 0.0:
			_say(absf(paces[-1] - float(m.walk) * float(has[k][1].comes.times)) < 0.02, "it walks up")
		elif k == "sprints":
			_say(paces[-1] >= float(m.run) - 0.01, "it comes no slower than it runs")
		elif k == "gathers":
			_say(paces[0] < paces[-1], "it gathers speed")
		arena.actors.erase(a)

	# a blow that opens the hero to more
	if has.opens != null:
		var a := arena.add(has.opens[0], Vector3(1, 0, 0), ["idle"])
		c._fight(a)
		var lays: Array = has.opens[1].lays.filter(func(l): return l.has("vulnerable"))
		c._lay_on_hero(a, {"name": has.opens[1].name, "lays": lays}, 1, {})
		_say(Combat.States.of(c.on_hero).has("vulnerable"), "the hero is vulnerable by %s" % has.opens[1].name)
		c.on_hero.clear()
		arena.actors.erase(a)

	# a corpse is eaten of
	if has.eats != null:
		var m: Dictionary = c.monster(has.eats[0])
		var prop := -1
		for e in s.toc_entries(1):
			if String(e.name).to_lower().contains("corpse") and PropUses.pairs_of(c, int(e.id)).any(func(p): return m.props.has(int(p[0]))):
				prop = int(e.id)
				break
		_say(prop > 0, "a corpse for it: %s" % s.sno_info(prop).get("name", ""))
		hero.position = Vector3(500, 0, 0)
		var body := arena.add(prop, Vector3(4, 0, 0), [])
		body["held"] = true
		var a := arena.add(has.eats[0], Vector3.ZERO, ["idle", "walk", "run"] + m.props.values())
		arena.plays.clear()
		var near := INF
		for i in int(90.0 / DT):
			c.tick(DT)
			near = minf(near, (a.node as Node3D).position.distance_to(Vector3(4, 0, 0)))
		print("check: %s by %s: as near as %.2f m, now %.2f m from home; %s" % [s.sno_info(has.eats[0]).name, s.sno_info(prop).name, near, (a.node as Node3D).position.length(), arena.plays.slice(0, 8)])
		_say(arena.plays.any(func(x): return String(x[1]).begins_with(PropUses.SLOT)) and near < 2.0, "it goes to the corpse and eats")
		hero.position = (a.node as Node3D).position + Vector3(3, 0, 0)
		hero.life_max = 1e9
		hero.life = 1e9
		for i in 10:
			c.tick(DT)
		_say(String(a.fight.state) != "idle" and not a.fight.has("prop"), "the hero comes: it lets it be (%s)" % a.fight.state)

	# the classes
	var boons := []
	var given := {}
	for e in s.toc_entries(74):
		var r = JSON.parse_string(s.record_json(int(e.id)))
		if not (r is Dictionary):
			continue
		var held := 0
		var barb = r.get("tBarbData")
		if barb is Dictionary and not (barb.get("arWeaponExpertiseData", []) as Array).is_empty():
			held = int(barb.arWeaponExpertiseData[0].snoItemType.sno)
		ClassWays.picked = ClassWays.boons(r).get("powers", []).filter(func(b): return int(b.step) == 1).map(func(b): return int(b.power)) if r.get("tDruidData") is Dictionary else []
		if not ClassWays.picked.is_empty():
			boons = ClassWays.picked
		var low := ClassWays.powers(r, 1, held)
		var high := ClassWays.powers(r, 60, held)
		if not high.is_empty():
			given[e.name] = high.map(func(p): return s.sno_info(int(p)).name)
			c.stats.wear([], {}, int(e.id), 60, held)
			print("check: %s at 60: %s; told %s" % [e.name, given[e.name], c.stats.get("worn_powers") if "worn_powers" in c.stats else ""])
		_say(low.is_empty(), "%s has none of them at level 1" % e.name)
		if r.get("snoActorMale") is Dictionary:
			_say(float(c.stats.basic_attack(int(r.snoActorMale.sno)).get("runs", 0.0)) > 1.0, "%s runs at %.1f m/s" % [e.name, float(r.flAttributesRunSpeed)])
	# and it counts: the worn hero's told lines with and without
	var druid := -1
	for e in s.toc_entries(74):
		if String(e.name) == "Druid":
			druid = int(e.id)
	ClassWays.picked = boons
	c.stats.wear([], {}, druid, 1, 0)
	var before: int = (c.stats.told as Array).size()
	c.stats.wear([], {}, druid, 15, 0)
	print("check: the druid is told %s" % [c.stats.told])
	_say((c.stats.told as Array).size() > before, "the druid's boons count from the record's level on")
	_say(given.size() == 2 and (given.get("Druid", []) as Array).size() == 4, "the druid has a boon of each of four spirits, the barbarian what his weapon gives: %s" % [given])
	print("check_power_fields: %s" % ("all well" if bad == 0 else "%d FAILED" % bad))
	get_tree().quit(0 if bad == 0 else 1)
