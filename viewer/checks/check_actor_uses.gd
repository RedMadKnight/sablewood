# A check of the fields of actors used since (docs/17_actor_marker_fields.md F6): who cannot be hurt, where the companions stand, what
# falls apart as somebody comes near, what is heard of a fall, the missile's way; the hero's own bars, the druid's boons, a foe's
# critical blow. A scene, for it needs the autoload. No window.
#
#   Godot --headless --path <repo> res://viewer/checks/check_actor_uses.tscn -- <game dir> <definitions.json>
extends Node

const ActorFields = preload("res://viewer/actor_fields.gd")
const Places = preload("res://viewer/places_around.gd")
const Missiles = preload("res://viewer/missiles.gd")
const Ground = preload("res://viewer/ground_sounds.gd")
const OwnBars = preload("res://viewer/own_bars.gd")
const ClassWays = preload("res://viewer/class_ways.gd")
const Skills = preload("res://viewer/skills.gd")
const Bodies = preload("res://viewer/bodies.gd")
const Combat = preload("res://viewer/combat.gd")
const Page = preload("res://viewer/ui_panel_page.gd")
const Currency = preload("res://viewer/ground_currency.gd")
const Rules = preload("res://viewer/rules.gd")
const CLASSES := 74
var s
var bad := 0


func _say(well: bool, what: String) -> void:
	bad += 0 if well else 1
	print(("  ok    " if well else "  FAIL  ") + what)


func _rec(id: int) -> Dictionary:
	var r = JSON.parse_string(s.record_json(id)) if id > 0 else null
	return r if r is Dictionary else {}


# Stands for ambient.gd.
class Around extends Node3D:
	var hero
	var struck := []
	var actors := []
	func hurt(a, _much, _kind, _from) -> void:
		struck.append(a)
		a["dead"] = true
	func add(items) -> Dictionary:
		actors.append({"node": items[0].node, "actor": items[0].actor})
		return {}
	func breaking(_a) -> void:
		pass


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_actor_uses: cannot open the game")
		get_tree().quit(2)
		return
	s.set_locale("plPL")
	_flags()
	_places()
	_near()
	_falls()
	_missiles()
	_bars()
	_boons()
	_page()
	_crit()
	print("check_actor_uses: %s" % ("all well" if bad == 0 else "%d FAILED" % bad))
	get_tree().quit(0 if bad == 0 else 1)


func _named(ends: String, most: int) -> Array:
	var out := []
	for e in s.toc_entries(1):
		if String(e.name).ends_with(ends):
			out.append(int(e.id))
			if out.size() >= most:
				break
	return out


func _flags() -> void:
	var said := ActorFields.of({"ptServerData": [{"fDisableDamage": 1, "fCannotDie": 1, "fCannotBeTargetedByAI": 1}]})
	_say(said.has("unhurt") and said.has("undying") and said.has("unseen"), "the server's flags are read: %s" % [said])
	_say(ActorFields.unhurt({}, said) and ActorFields.undying({}, said) and ActorFields.unseen(said), "one with them is not hurt, does not die, is not picked")
	var boss := said.merged({"foe": true, "rank": 4})
	_say(not ActorFields.unhurt({}, boss) and not ActorFields.undying({"fight": {}}, boss), "a boss who fights back can be struck and dies (ours)")
	ActorFields.waits = func(_a): return true
	_say(not ActorFields.unhurt({}, said), "one the quest waits for can be struck")
	ActorFields.waits = Callable()
	_say(ActorFields.of(_rec(1680337)).has("undying"), "a training dummy (1680337) cannot die")


func _places() -> void:
	var with := 0
	for e in s.toc_entries(CLASSES):
		var male = _rec(int(e.id)).get("snoActorMale")
		if not (male is Dictionary):
			continue
		var around: Dictionary = ActorFields.of(_rec(int(male.sno))).get("around", {})
		with += 1 if not around.is_empty() else 0
		if around.is_empty():
			print("        %s has no places" % e.name)
			continue
		var hero := Node3D.new()
		hero.position = Vector3(10, 5, 0)
		add_child(hero)
		Places.clear()
		var seen := []
		for i in 3:
			var n := Node3D.new()
			n.position = hero.position + Vector3(0.1 * i, 0, 0)
			add_child(n)
			var got := Places.of({"around": around}, {"node": n}, "some_companion", hero)
			if not seen.any(func(p): return (p as Vector3).distance_to(got.at) < 0.1):
				seen.append(got.at)
			_say(absf((got.at as Vector3).distance_to(hero.position) - float(got.far)) < 0.01, "%s: companion %d stands %.1f m off" % [e.name, i, float(got.far)])
		_say(seen.size() == 3, "%s: three of them have a place each" % e.name)
	_say(with >= 7, "%d classes tell where the companions stand" % with)


func _near() -> void:
	var of := _named("_Proximity", 12).map(func(id): return ActorFields.of(_rec(id)))
	_say(of.size() == 12 and of.filter(func(x): return float(x.get("breaks_near", 0.0)) > 0.0).size() >= 10, "what is named ..._Proximity falls apart near: %s" % [of.map(func(x): return x.get("breaks_near"))])
	_say(not ActorFields.of({"unk_d2b5e35": 1.0, "dwFlagsEx": 0}).has("breaks_near"), "a thing of the common number does not")
	var amb := Around.new()
	var bodies := Bodies.new()
	var holder := Node3D.new()
	var node := Node3D.new()
	add_child(amb)
	amb.add_child(holder)
	holder.add_child(node)
	node.position = Vector3(3, 0, 0)
	amb.hero = Node3D.new()
	amb.add_child(amb.hero)
	bodies.ambient = amb
	add_child(bodies)
	var b := {"node": node, "player": null, "at": Vector3(3, 0, 0), "radius": 0.0, "near": 1.5, "actor": 1, "holder": 0, "destroyable": true, "tall": 1.0}
	bodies.put(b)
	bodies._come_near()
	_say(amb.struck.is_empty(), "at 3 m it stands")
	_say(bodies.near(Vector3(3, 0, 0)).is_empty(), "it holds nobody up")
	amb.hero.position = Vector3(1.8, 0, 0)
	bodies._come_near()
	_say(amb.struck.size() == 1, "at 1.2 m it falls apart")
	bodies.queue_free()


func _falls() -> void:
	var with := 0
	var all: Array = s.toc_entries(1)
	for i in range(0, all.size(), all.size() / 200):
		var id := int(all[i].id)
		var strikes: Dictionary = ActorFields.of(_rec(id)).get("strikes_ground", {})
		if strikes.is_empty():
			continue
		with += 1
		if with == 1:
			var x: Dictionary = strikes.sounds[0]
			_say(ActorFields.ground_sound(strikes, float(x.least) + 0.01) > 0 and ActorFields.ground_sound(strikes, 0.0) <= 0 or float(x.least) <= 0.0, "%d: %d sounds by speed, %s from %.1f m/s" % [id, strikes.sounds.size(), s.sno_info(int(x.sound)).name, float(x.least)])
	_say(with > 0, "%d of 200 have sounds of their fall" % with)
	_say(Ground.struck([3.0, 5.0, 4.0], [2.9, 1.0, 0.5], 0.5) == 1 and Ground.struck([3.0], [2.9], 0.5) == -1, "of the pieces that stop the fastest is heard, one that flies on is not")
	var sword := -1
	for e in s.toc_entries(73):
		var it := Currency.of_item(s, int(e.id))
		if int(it.hover) > 0:
			sword = int(it.hover)
			break
	_say(sword > 0, "a thing on the ground sounds under the cursor: %s" % (s.sno_info(sword).name if sword > 0 else "none"))


func _missiles() -> void:
	var w := Missiles.way_of({"fHugsGround": 1, "flGravityMultiplier": 2.0, "fIgnoreSceneCollision": 1, "bDeleteOnOwnerDeath": 1})
	_say(w.low and w.falls == 2.0 and w.through and w.his, "the way of a missile: %s" % [w])
	_say(Combat._through({"missile": w}) and not Combat._through({"missile": Missiles.way_of({})}), "walls stop the one and not the other")


func _bars() -> void:
	var fills := {}
	for e in s.toc_entries(CLASSES):
		var r := _rec(int(e.id))
		if not (r.get("snoActorMale") is Dictionary):
			continue
		var got := OwnBars.read(s, int(e.id))
		var res: Array = got.filter(func(b): return b.of == "resource")
		var second := got.any(func(b): return b.of == "second")
		_say(res.size() == 1 and float(res[0].wide) > 0.0 and float(res[0].high) > 0.0 and int(res[0].fill) != 0 and int(res[0].frame) != 0 and int(res[0].back) != 0 and int(res[0].line) != 0,
			"%s: a bar %s" % [e.name, res])
		_say(second == (r.get("snoSecondaryResourceBarForegroundTiledStyle") is Dictionary), "%s: a second bar: %s" % [e.name, second])
		if not res.is_empty():
			fills[int(res[0].fill)] = true
	_say(fills.size() >= 8, "%d pictures for the classes" % fills.size())


var druid := -1
func _boons() -> void:
	for e in s.toc_entries(CLASSES):
		if String(e.name) == "Druid":
			druid = int(e.id)
	var r := _rec(druid)
	var of := ClassWays.boons(r)
	_say((of.powers as Array).size() == 16 and int(of.level) == 15, "the druid has %d boons from level %d on" % [(of.powers as Array).size(), int(of.level)])
	var k := Skills.new()
	var a: Dictionary = of.powers[0]
	var b: Dictionary = of.powers[1]
	var c: Dictionary = of.powers[4]
	k.pick_boon(a.spirit, a.power)
	k.pick_boon(c.spirit, c.power)
	_say(k.boon_powers() == [a.power, c.power], "one of each spirit")
	k.pick_boon(b.spirit, b.power)
	_say(k.boons_of(a.spirit) == [b.power], "the other of the same spirit takes its place")
	k.pick_bond(a.spirit)
	k.pick_boon(a.spirit, a.power)
	_say(k.boons_of(a.spirit).size() == 2, "two of the spirit he is bonded with")
	var kept = JSON.parse_string(JSON.stringify(k.to_save()))
	var l := Skills.new()
	l.from_save(kept)
	_say(l.boons == k.boons and l.bond == k.bond, "the save keeps them")
	ClassWays.picked = l.boon_powers()
	_say(ClassWays.powers(r, 14, 0).is_empty() and ClassWays.powers(r, 15, 0).size() == 3, "they count from the record's level on")
	k.pick_bond(a.spirit)
	_say(k.boons_of(a.spirit).size() == 1, "the bond given up, one is left")
	ClassWays.picked = []


func _page() -> void:
	var ui = ClassDB.instantiate("SwUi")
	if ui == null or ui.build_frames(s) == null:
		_say(false, "no pictures")
		return
	var root := Control.new()
	root.size = Vector2(1920, 1200)
	add_child(root)
	var page := Page.new()
	root.add_child(page)
	_say(page.setup(s, ui, "DruidSkills", {"class": druid, "level": 14}), "the game's own page of the boons")
	var k := Skills.new()
	page.set_skills(k)
	page.place(root.size)
	page.fill()
	var slots := page.panel.find_children("boon_picture", "TextureRect", true, false)
	_say(slots.size() == 16, "%d pictures of boons" % slots.size())
	var faces := page.panel.find_children("MinorSkill_Icon", "Control", true, false).filter(func(c): return c.has_meta("boon"))
	_say(faces.size() == 16, "%d answer" % faces.size())
	if faces.is_empty():
		return
	var lock := (faces[0] as Control).get_parent().find_child("MinorSkill_Locked", true, false) as Control
	_say(lock.visible, "shut before its level")
	page.set_hero({"class": druid, "level": 20})
	_say(not lock.visible, "open from it on")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	(faces[0] as Control).gui_input.emit(click)
	_say(k.boon_powers() == [int(faces[0].get_meta("boon"))] and ((faces[0] as Control).get_parent().find_child("MinorSkill_Equipped", true, false) as Control).visible, "a click chooses it")
	var start := page.panel.find_child("Spirit_Deer", true, false).find_child("Progress_Starting_Point_BG", true, false) as Control
	start.gui_input.emit(click)
	var told := (page.panel.find_child("CurrentBond", true, false) as Label).text
	_say(k.bond > 0 and not told.contains("{"), "the starting node makes the bond: %s" % told)


func _crit() -> void:
	var c := Combat.new(s)
	_say(is_equal_approx(float(c.stats.foe_crit), 0.5), "a foe's critical blow adds %.2f" % float(c.stats.foe_crit))
	_say(Rules.num("fight.foe_crit", -1.0) == 0.0, "its chance is ours, and none until set")
