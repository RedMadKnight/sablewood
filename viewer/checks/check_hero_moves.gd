# The skills that carry the hero (hero_moves.gd) and the clips of his skills by their phases, with the real hero.gd, combat.gd and
# the game's records, on a made-up walk grid: no window, no world.
#   timeout 400 Godot --headless --path <repo> res://viewer/checks/check_hero_moves.tscn -- <game dir> <definitions.json> [ground]
# `ground`: also on the walk grid of a piece of the open world, from the places its foes are given.
# NOT CHECKED here: how it looks, the cursor and the stick, the game's own ground.
extends Node

const Combat = preload("res://viewer/combat.gd")
const Rules = preload("res://viewer/rules.gd")
const Hero = preload("res://viewer/hero.gd")
const Moves = preload("res://viewer/hero_moves.gd")
const BodyStates = preload("res://viewer/states.gd")
const Fight = preload("res://viewer/checks/check_fight.gd")
const CLASSES := ["BarbarianM", "SorcererM", "RogueM", "DruidM", "NecromancerM", "SpiritbornM", "PaladinM", "WarlockM"]
const DT := 1.0 / 60.0


# Flat ground 200 m wide, in places of half a metre; `gap`: [x from, x to] without a floor; `wall`: the same, solid;
# `cut`: past this x no way leads.
class Ground extends RefCounted:
	var gap := [INF, INF]
	var wall := [INF, INF]
	var cut := INF
	func nav_floor(p: Vector3, _reach := 0):
		if absf(p.x) > 100.0 or absf(p.y) > 100.0 or _in(gap, p.x) or _in(wall, p.x):
			return null
		return Vector3((floorf(p.x * 2.0) + 0.5) * 0.5, (floorf(p.y * 2.0) + 0.5) * 0.5, 0.0)
	func _in(of: Array, x: float) -> bool:
		return x >= of[0] and x <= of[1]
	func nav_column(p: Vector3, _below: int, _above: int) -> String:
		return "###" if _in(wall, p.x) else "..."
	func nav_search(from: Vector3, to: Vector3, _near := 0.0, _over := false, _most := 0) -> Dictionary:
		var there: bool = to.x < cut
		return {"path": PackedVector3Array([from, to]) if there else PackedVector3Array(), "expanded": 10, "reached": there, "error": ""}
	func nav_version() -> int:
		return 1


class Field extends Fight.Arena:
	func harmable(a: Dictionary) -> bool:
		return not a.get("dead", false)
	func near(p: Vector3, r: float) -> Array:
		return actors.filter(func(a): return (a.node as Node3D).position.distance_to(p) <= r + float(a.radius))
	func target_near(from: Vector3, reach: float, _shut := Callable()) -> Dictionary:
		for a in actors:
			if harmable(a) and (a.node as Node3D).position.distance_to(from) - float(a.radius) <= reach:
				return a
		return {}


var failed := 0
var hero
var arena
var ground := Ground.new()


func _say(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
	print("check: %s %s" % ["ok  " if ok else "FAIL", text])


func _put(use: Dictionary, at := Vector3(0.25, 0.25, 0)) -> void:
	hero.position = at
	hero.rotation = Vector3.ZERO
	hero.attacking = 0.0
	hero._plan = {}
	hero._go_ends()
	hero.set_skills([use], {})
	hero.controlled = true
	hero.level = 100
	hero.can_act = true
	hero.can_move = true


# One use to its end: {"clips" played, "far", "high", "t", "steps" the longest step of a frame}.
func _use(use: Dictionary, to: Vector3, at := Vector3(0.25, 0.25, 0)) -> Dictionary:
	_put(use, at)
	hero.move_to = to
	var out := {"clips": [], "far": 0.0, "high": 0.0, "t": 0.0, "step": 0.0, "used": hero.skill(0), "plan": hero._plan.duplicate()}
	while hero.attacking > 0.0 and out.t < 30.0:
		var was: Vector3 = hero.position
		var now := String(hero.player.assigned_animation) if hero.player != null else ""
		if (out.clips as Array).is_empty() or out.clips[-1] != now:
			out.clips.append(now)
		hero._work(DT)
		out.step = maxf(out.step, was.distance_to(hero.position))
		out.high = maxf(out.high, hero.aloft)
		out.t += DT
	out.far = Vector2(hero.position.x - at.x, hero.position.y - at.y).length()
	return out


# Every end place on the game's own grid: a place to stand, with a way from where he set out; and what the search costs a frame.
func _on_ground(s, uses: Array) -> void:
	var scenes := {}
	for e in s.toc_entries(33):
		scenes[String(e.name)] = true
	var sets := PackedInt32Array()
	for e in s.toc_entries(24):
		if not scenes.has(String(e.name).get_slice(" (", 0)) and String(e.name).begins_with("Frac_") and String(e.name).contains(" (Population"):
			sets.append(int(e.id))
	var there: PackedFloat32Array = (s.marker_sets_layout(sets) as Dictionary).get("spawn_at", PackedFloat32Array())
	var by := {}
	for i in there.size() / 4:
		var p := Vector3(there[i * 4], there[i * 4 + 1], there[i * 4 + 2])
		(by.get_or_add(Vector2i(floori(p.x / 96.0), floori(p.y / 96.0)), []) as Array).append(p)
	var most := Vector2i.ZERO
	for k in by:
		if not by.has(most) or by[k].size() > by[most].size():
			most = k
	var at := Vector2(most.x * 96.0 + 48.0, most.y * 96.0 + 48.0)
	var chunks := (s.world_layout(69068).chunks as Array).filter(func(c): return Vector2(c.position.x + 48.0, c.position.y + 48.0).distance_to(at) < 100.0)
	print("check: %d chunks round %s, %d columns" % [chunks.size(), at, s.nav_build(chunks)])
	hero.storage = s
	for use in uses:
		var n := 0
		var bad := 0
		var none := 0
		var short := 0
		var slow := 0.0
		var sum := 0.0
		for p in (by.get(most, []) as Array).slice(0, 40):
			var from = s.nav_stand(p, 4)
			if from == null:
				continue
			for k in 8:
				hero.position = from
				var move: Dictionary = use.move
				var over: bool = bool(move.over) or bool(move.through) and String(use.name) == "Sorcerer_Teleport"
				var t := Time.get_ticks_usec()
				var to: Vector3 = Moves.end_of(hero, from + Vector3(float(move.range), 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 8.0), move, over)
				var ms := (Time.get_ticks_usec() - t) / 1000.0
				slow = maxf(slow, ms)
				sum += ms
				n += 1
				var far: float = Vector2(to.x - from.x, to.y - from.y).length()
				none += int(far < 0.3)
				short += int(far > float(move.range) + 0.01)
				var stand = s.nav_floor(to + Vector3(0, 0, 0.25), 0)
				if stand == null or absf(stand.z - to.z) > 0.6 or (far >= 0.3 and not s.nav_search(from, to, 0.6, false, 200000).get("reached", false)):
					bad += 1
		_say(n > 0 and bad == 0 and short == 0, "%s on the world's ground: %d tries, %d end where nobody stands or no way leads, %d too far, %d go nowhere; %.1f ms on the average, %.1f at the most" % [use.name, n, bad, short, none, sum / maxi(1, n), slow])
	hero.storage = ground


func _ready() -> void:
	for r in [["fight.godmode", 0], ["fight.skills_move", true], ["fight.skill_phases", true], ["fight.move_blow_radius", 3.0]]:
		Rules.for_now(r[0], r[1])
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open")
		get_tree().quit(2)
		return
	var ids := {}
	for e in s.toc_entries(1):
		ids[String(e.name).to_lower()] = int(e.id)
	var c := Combat.new(s)
	arena = Field.new()
	arena.stats = c.stats
	add_child(arena)
	var kept := {}        # power's name -> use, of those that carry him
	var phased := 0
	var heard := 0
	for cl in CLASSES:
		var actor := int(ids.get(String(cl).to_lower(), ids.get(String(cl).trim_suffix("M").to_lower() + "_male", -1)))
		var app := int(s.actor_animations(actor).get("appearance", -1))
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var glb: PackedByteArray = s.model_glb(app, 0, 0, false)
		var body: Node = doc.generate_scene(state) if not glb.is_empty() and doc.append_from_buffer(glb, "", state) == OK else Node3D.new()
		if hero != null:
			hero.free()
		hero = Hero.new()
		add_child(hero)
		hero.set_process(false)
		var idle := int((s.actor_animations(actor).get("animations", {}) as Dictionary).get("AnimKey_Neutral", -1))
		hero.setup(ground, body, {"idle": s.animation_clip(idle, app)}, Vector3.ZERO, null, Transform3D.IDENTITY)
		hero.ambient = arena
		hero.combat = c
		await get_tree().process_frame
		var names := []
		var whole := true
		for sk in c.stats.skills(actor).skills:
			var use: Dictionary = c.hero_skill(actor, int(sk.power))
			if use.is_empty() or int(use.anim) <= 0 or (use.get("phased", {}) as Dictionary).is_empty():
				continue
			use["level"] = 0
			use["costs"] = []
			if use.get("needs_foe", false):      # (bRequiresActorTarget)
				hero.skills = [use]
				_say(hero.skill_block(0) == "target", "%s is refused with nobody in reach (%.1f m, its way %s m)" % [use.name, float(use.reach), (use.move as Dictionary).get("range", 0.0)])
				use["needs_foe"] = false
			phased += 1
			for i in use.phased.clips:
				heard += (use.phased.clips[i].sounds as Array).size()
			var chain: Array = Moves.steps(use.phased, c.stats.mods)
			var goes: bool = Moves.carries(use.phased, chain, use.move)
			var got := _use(use, Vector3(90, 0.25, 0))
			var right: bool = got.used and got.clips.size() == (got.plan.steps as Array).size()
			if goes:
				kept[String(use.name)] = [cl, use]
				right = right and absf(got.far - float(use.move.range)) < 0.3 and got.plan.steps.size() == chain.size()
				_say(right, "%s: %.1f m of its record's %.1f, %d of %d phases %s, there after %.2f s, blow at %.2f, %.1f m high, over %.2f s" % [use.name, got.far, float(use.move.range),
					got.clips.size(), chain.size(), chain.map(func(x): return int(x.permutation)), float(got.plan.there), float(got.plan.hit), got.high, got.t])
			else:
				whole = whole and right and got.far < 0.01
				names.append("%s %d" % [use.name, got.clips.size()])
				if not right or got.far >= 0.01:
					_say(false, "%s: %s, %.2f m" % [use.name, got.clips, got.far])
		_say(whole, "%s: the others play their phases on the spot: %s" % [cl, names])
	_say(kept.size() >= 10, "%d skills have phases or carry him, %d carry him" % [phased, kept.size()])
	_say(heard > 100, "%d sounds in their phases" % heard)
	for n in ["Barbarian_Leap", "Barbarian_Charge", "Sorcerer_Teleport", "Rogue_Dash", "Rogue_ShadowStep"]:
		_say(kept.has(n), "%s is among them" % n)

	# (the last class's body: its clips do not matter below)
	var leap: Dictionary = kept["Barbarian_Leap"][1]
	var charge: Dictionary = kept["Barbarian_Charge"][1]
	var teleport: Dictionary = kept["Sorcerer_Teleport"][1]
	var dash: Dictionary = kept["Rogue_Dash"][1]
	var got := _use(leap, Vector3(6.25, 0.25, 0))
	_say(absf(got.far - 6.0) < 0.3 and got.high > 1.0 and got.step < 1.0, "a leap to a place 6 m off comes down there: %.1f m" % got.far)
	got = _use(dash, Vector3(2.25, 0.25, 0))
	_say(absf(got.far - float(dash.move.range)) < 0.3, "a dash goes all of its way, however near it was aimed: %.1f m" % got.far)
	_put(leap)
	hero.can_move = false
	_say(hero.skill_block(0) == "held", "held to the spot he does not leap")
	# what the records say of the controls (arCCInfo): the wrath breaks a stun, a leap withstands one and is not begun while he is held to the spot
	var man := int(ids.get("barbarianm", ids.get("barbarian_male", -1)))
	var wrath: Dictionary = c.hero_skill(man, 211871)
	var bash: Dictionary = c.hero_skill(man, 200765)
	for u in [wrath, bash]:
		u["costs"] = []
		u["level"] = 0
	c.hero = hero
	var numbers: Dictionary = c.stats.numbers_of_states()
	var lets := []
	for one in [[bash, 1], [bash, 2], [bash, 7], [leap, 1], [leap, 2], [wrath, 1], [wrath, 2], [wrath, 7], [wrath, 10]]:
		_put(one[0])
		BodyStates.clear(c.on_hero)
		BodyStates.lay(c.on_hero, one[1], 3.0, 0.0, 0, numbers)
		c._bind_hero()
		lets.append(hero.skill_block(0) == "")
	_say(lets == [true, false, false, false, false, true, true, true, true], "who may be used under which control: %s" % [lets])
	_say(hero.skill(0) and not c.on_hero.states.kinds.has(10) and hero.can_act and hero.can_move, "the wrath breaks the ice he is in")
	var stun := {"power": 5, "name": "ours", "lays": [{"cc": 2, "seconds": 1.0, "v": 0.0}]}
	c.guard.clear()      # the wrath makes him Unstoppable for its time
	_put(leap)
	BodyStates.clear(c.on_hero)
	hero.move_to = Vector3(12, 0.25, 0)
	hero.skill(0)
	c._lay_on_hero({}, stun, 1, {})
	_say(hero.can_act, "a stun does not take hold of him in a leap")
	_put(bash)
	c._lay_on_hero({}, stun, 1, {})
	_say(not hero.can_act, "standing it does")
	BodyStates.clear(c.on_hero)
	c._bind_hero()
	c.hero = null

	# a chasm, a wall, ground no way leads to
	ground.gap = [4.0, 7.0]
	got = _use(leap, Vector3(10.25, 0.25, 0))
	_say(absf(got.far - 10.0) < 0.3, "a leap goes over a chasm: %.1f m" % got.far)
	got = _use(leap, Vector3(5.75, 0.25, 0))
	_say(got.far > 3.0 and got.far < 4.0, "and never into it: %.1f m" % got.far)
	for one in [charge, dash]:
		got = _use(one, Vector3(90, 0.25, 0))
		_say(got.far > 3.0 and got.far < 4.0, "%s ends before it: %.1f m" % [one.name, got.far])
	ground.gap = [INF, INF]
	ground.wall = [4.0, 5.0]
	for one in [leap, charge, teleport, dash]:
		got = _use(one, Vector3(90, 0.25, 0))
		_say(got.far > 2.5 and got.far < 4.0, "a wall ends %s: %.1f m" % [one.name, got.far])
	ground.wall = [INF, INF]
	ground.cut = 6.0
	for one in [leap, teleport]:
		got = _use(one, Vector3(90, 0.25, 0))
		_say(got.far > 5.0 and got.far < 6.0, "%s comes down only where a way leads: %.1f m" % [one.name, got.far])
	ground.cut = INF

	# a closed door, a wall of light, both by their boxes
	for what in ["door", "barrier"]:
		var d: Dictionary = arena.add(-1, Vector3(5, 0, 0), ["idle"])
		d.merge({what: true, "radius": 6.0, "box": {"at": Vector2(5, 0), "x": Vector2(1, 0), "y": Vector2(0, 1), "half": Vector2(0.3, 6.0)}}, true)
		for one in [leap, charge, teleport, dash]:
			got = _use(one, Vector3(90, 0.25, 0))
			_say(got.far > 2.5 and got.far < 4.6, "a %s ends %s: %.1f m" % [what, one.name, got.far])
		if what == "door":
			d["opened"] = true
			d["radius"] = 0.0
			got = _use(charge, Vector3(90, 0.25, 0))
			_say(absf(got.far - float(charge.move.range)) < 0.3, "an open one does not: %.1f m" % got.far)
		arena.actors.erase(d)

	# its blow
	var foe := int(ids["fallen_shaman"])
	c.attach(arena, hero)
	c.know(foe)
	for one in [[leap, 10.0, true], [charge, 6.0, true], [teleport, 10.0, true], [dash, 4.0, true], [leap, 25.0, false]]:
		var f: Dictionary = arena.add(foe, Vector3(float(one[1]), 1.0, 0), ["idle", "hit", "death", "run", "attack"])
		arena.life_of(f)
		f.life_max = 1e9
		f.life = 1e9
		got = _use(one[0], Vector3(float(one[1]) + (0.25 if not one[0].move.along else 90.0), 0.25, 0))
		_say((float(f.life) < 1e9) == one[2], "%s, a foe %.0f m off: %s" % [one[0].name, one[1], "struck" if float(f.life) < 1e9 else "not struck"])
		arena.actors.erase(f)

	# broken off
	_put(leap)
	hero.move_to = Vector3(12, 0.25, 0)
	hero.skill(0)
	for i in 15:
		hero._work(DT)
	_say(hero.aloft > 0.3 and not hero.evade(Vector3(0, 1, 0)), "%.1f m up he does not evade" % hero.aloft)
	hero.can_act = false
	for i in 60:
		hero._work(DT)
	_say(hero.attacking <= 0.0 and hero.aloft == 0.0 and absf(hero.position.x - 12.0) < 0.3, "stunned in a leap he comes down first, at %.1f m" % hero.position.x)
	_put(leap)
	hero.move_to = Vector3(12, 0.25, 0)
	hero.skill(0)
	var t := 0.0
	while hero.attacking > 0.0 and t < 5.0:
		hero.held = Vector2(0, 1) if t > 0.3 and hero._going.is_empty() else Vector2.ZERO
		if hero._going.is_empty() and hero._hit_in < 0.0:
			hero.path = PackedVector3Array([hero.position, hero.position + Vector3(1, 0, 0)])
			hero.path_i = 1
		hero.held = Vector2.ZERO
		hero._work(DT)
		t += DT
	_say(t < 1.0, "asked to walk on, he does so %.2f s after he set out" % t)
	if args.has("ground"):
		_on_ground(s, [leap, charge, teleport, dash])
	Rules.for_now("fight.skills_move", false)
	got = _use(leap, Vector3(12, 0.25, 0))
	_say(got.far < 0.01, "with the rule off he stands where he is")
	print("check: %s" % ("all passed" if failed == 0 else "%d FAILED" % failed))
	get_tree().quit(1 if failed > 0 else 0)
