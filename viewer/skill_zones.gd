# What a skill does to all in a place, at once or for some time: curses, a blizzard, a defiled area, a roar (docs/11_powers.md "Places").
# From the game:
#   the description (Power_<name>, "desc"): "Curse the target area. Enemies afflicted by ... take {payload} damage every {SF_17} seconds
#       ... for {buffduration:X} seconds", "leaves behind a defiled area, dealing {dot:X} ... over {buffduration:X} seconds",
#       "surrounding enemies", "Nearby enemies"; the numbers are the record's formulas, payloads and buffs, as in power_lines.gd;
#   how far: the formula of the record that is a number times the hero's bonus to areas (AoE_Size_Bonus_Per_Power#<its name>):
#       "4 * SF_16" of Iron Maiden, 4.5 m of Blizzard, 2 m of Blight (stats.gd _area_of);
#   what is seen: the effect groups the game's list of dependencies has under the skill (depends.gd effects_of).
# HYPOTHESIS:
#   the first such formula is the place's radius (a wall of fire: its length); the group named "..._aoe", "..._area" or as the skill
#   itself is the one that lies there, "..._persistent", "..._application" of a curse the one on each foe; a total "over n seconds" falls
#   evenly; damage over time in a place takes who is in it, as long as he is; "each time they deal direct damage": each blow of theirs that lands.
# OURS: fight.zone_radius for those with no such formula, fight.zone_every for a "continuously" without a number, fight.zone_trap_waits.
# NOT COUNTED: channelled ones, what a kill or a corpse sets off, pulling foes in, the walls themselves.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const HeroStates = preload("res://viewer/hero_states.gd")
const Reach = preload("res://viewer/reach.gd")
const States = preload("res://viewer/states.gd")
const SkillCalls = preload("res://viewer/skill_calls.gd")
const GameText = preload("res://viewer/game_text.gd")
const Depends = preload("res://viewer/depends.gd")
const HERO := "\\bsurround(?:ing|s)?\\b|\\baround you\\b|\\bnearby\\b|\\baround enemies\\b|\\bbathe\\b"
const PLACE := "\\btarget area\\b|\\bin the area\\b|\\bdefiled area\\b|\\bon the ground\\b|\\ban area\\b|\\bwall of\\b"
const LASTS := "\\bcontinu\\w+|\\bper second\\b|\\bevery second\\b|\\bevery <\\d+> seconds"


## `raw`, `shown`: as skill_calls.gd read. [{where ("hero", "aim"), goes (it moves with him), seconds, every ("": evenly or OURS), whole
## (its number is that of all the time), blows [payload dwIDs], acts [payload dwIDs, for each blow of the cursed], dots [buff dwIDs],
## laid (true: the dots and the skill's states are laid once on all there), weaken ("": the game's own share), weak_for, arms, wall, burst, alone}]
static func read(raw: String, shown: Callable) -> Array:
	var got := SkillCalls.plain_of(raw)
	var numbers: Array = got[1]
	var rx := func(p: String) -> RegEx: return SkillCalls._rx(p)
	var said := func(m: RegExMatch) -> String: return String(shown.call(numbers[int(m.get_string(1))])) if m != null else ""
	var ids := func(text: String, kind: String) -> Array:
		var out := []
		for m in rx.call("<(\\d+)>").search_all(text):
			var n: RegExMatch = SkillCalls._rx("(?i)\\{%s:([^}]+)\\}" % kind).search(numbers[int(m.get_string(1))])
			if n != null:
				out.append(GameText.token_hash(n.get_string(1)))
		return out
	var parts := []
	for p in String(got[0]).split("\n"):
		var line := p.strip_edges()
		if line == "" or rx.call("^(?:passive|next|casting|killing)\\b").search(line) != null or rx.call("^[a-z ]+:\\s*<\\d+>").search(line) != null:
			continue
		parts.append(line)
	var all := "\n".join(parts)
	if rx.call("\\bchannel").search(all) != null:
		return []
	var bare := {"where": "aim", "goes": false, "seconds": "", "every": "", "whole": false, "blows": [], "acts": [], "dots": [], "laid": false, "weaken": "", "weak_for": "", "arms": "", "wall": false, "burst": false, "alone": false, "holds": false}
	var out := []
	var at_curse: RegExMatch = rx.call("\\bcurse the target area\\b").search(all)
	if at_curse != null:
		var one := bare.duplicate(true)
		one["curse"] = true
		one.laid = true
		one.seconds = said.call(rx.call("\\bfor <(\\d+)> seconds").search(all))
		var beat: RegExMatch = rx.call("take (<\\d+>) damage every <(\\d+)> seconds").search(all)
		if beat != null:
			one.blows = ids.call(beat.get_string(1), "payload")
			one.every = String(shown.call(numbers[int(beat.get_string(2))]))
		var act: RegExMatch = rx.call("(<\\d+>) damage each time they deal").search(all)
		if act != null:
			one.acts = ids.call(act.get_string(1), "payload")
		if rx.call("\\bweakened\\b").search(all) != null:
			one.weak_for = one.seconds
		one.alone = true
		return [one]
	var elsewhere := false      # damage the text tells of outside the places
	var before := ""
	for s in rx.call("(?<=[.!])\\s+|\\n").sub(all, "\u0001", true).split("\u0001"):
		if rx.call("\\b\\d(?:st|nd|rd|th) attack\\b").search(s) != null:      # one attack in so many: not each use
			continue
		var one := bare.duplicate(true)
		one.blows = ids.call(s, "payload")
		one.dots = ids.call(s, "dot")
		var ring: RegExMatch = rx.call("\\bprison\\b.*?\\bsurrounds the target area for <(\\d+)>").search(s)
		if ring != null:
			one.holds = true
			one.alone = true
			one.seconds = said.call(ring)
			out.append(one)
			before += s + " "
			continue
		var hurts: bool = not one.blows.is_empty() or not one.dots.is_empty()
		var by_him: bool = rx.call(HERO).search(s) != null
		if by_him and not hurts:
			var less: RegExMatch = rx.call("reducing nearby enemies' damage dealt by <(\\d+)> for <(\\d+)>").search(s)
			var weak: RegExMatch = rx.call("\\bweaken all nearby enemies\\b[^.]*?\\bfor <(\\d+)>").search(s)
			if less != null or weak != null:
				one.where = "hero"
				one.alone = true
				one.weaken = said.call(less)
				one.weak_for = said.call(weak) if less == null else String(shown.call(numbers[int(less.get_string(2))]))
				one.laid = true
				out.append(one)
			elif rx.call("\\b(?:all nearby|around you|surrounding) enemies|\\benemies around you|\\benemies surrounding you").search(s) != null:
				one.where = "hero"
				one["states"] = true      # the states the skill lays, on all of them
				one.laid = true
				out.append(one)
			before += s + " "
			continue
		if not hurts:
			before += s + " "
			continue
		var gain: RegExMatch = rx.call("<\\d+>[^.]*?(\\b(?:and |also )*(?:gain|grant)\\w*\\b)").search(s)      # what he gets for it has times of its own
		if gain != null:
			before += s.substr(gain.get_start(1)) + " "
			s = s.left(gain.get_start(1))
		var lasting: bool = rx.call(LASTS).search(s) != null
		var there: bool = rx.call(PLACE).search(s) != null
		var cut: int = rx.call("<\\d+>").search(s).get_start()
		var time: RegExMatch = rx.call("\\b(?:over|over the next) <(\\d+)>\\s*(?:\\|4second:)?seconds?").search(s)
		if time == null and lasting:
			time = rx.call("\\bfor <(\\d+)>\\s*seconds?").search(s)
		if time == null and (lasting or s.contains("over the duration")):
			time = rx.call("\\blasts <(\\d+)>\\s*seconds?").search(all)
			if time == null:
				time = rx.call("\\bfor <(\\d+)>\\s*seconds?").search(before)
		before += s + " "
		var arms: RegExMatch = rx.call("\\barms after <(\\d+)>").search(all)
		if not (lasting or there or by_him or s.contains("over the duration")) or time == null and arms == null:
			elsewhere = true
			continue
		if not one.dots.is_empty() and by_him and rx.call("\\b(?:apply|inflict)\\w* (?:an additional )?<\\d+>").search(s) != null:
			one.where = "hero"
			one.laid = true
			one["states"] = true
			out.append(one)
			continue
		one.where = "hero" if (by_him or s.contains("over the duration")) and not there else "aim"
		if rx.call("\\bprotects an area\\b|\\bbathe\\b").search(all) != null:
			one.where = "hero"
		one.goes = one.where == "hero" and rx.call("\\bprotects an area\\b|\\bbathe\\b").search(all) == null
		one.seconds = said.call(time)
		var beat: RegExMatch = rx.call("\\bevery <(\\d+)> seconds?").search(s)
		one.every = said.call(beat) if beat != null else "1" if rx.call("\\b(?:per|every) second\\b").search(s) != null else ""
		one.whole = one.every == "" and rx.call("\\bcontinu\\w+").search(s) == null
		# (a blow beside "continually" is one of many: Inferno's SF_13 is a part of SF_0 / SF_3)
		one.arms = said.call(arms)
		one.wall = s.contains("wall of")
		one.burst = s.contains("around enemies")
		if one.burst:
			one.whole = false
		# (a blow told before the place in the same sentence is the skill's own: "deals <payload> damage and leaves behind a defiled area")
		if not one.dots.is_empty() and not one.blows.is_empty() and s.contains("leaves behind"):
			one.blows = []
			elsewhere = true
		out.append(one)
	for one in out:
		one.alone = one.alone or not elsewhere
	return out


## The effect groups of a skill's places: {ground, sign}, 0 where none is named so.
static func looks(storage, sno: int) -> Dictionary:
	var own := String(storage.sno_info(sno).get("name", "")).to_lower()
	var ground := [0, 0]
	var sign := [0, 0]
	for g in Depends.effects_of(storage, sno):
		var n := String(storage.sno_info(int(g)).get("name", "")).to_lower()
		if SkillCalls._rx("upgrade|legendary|orb_|unique|var[a-c]|enchant|fxkit|^g_|^actor_|^global|minion|seeking|^s\\d+_").search(n) != null:
			continue
		var fits := 3 if SkillCalls._rx("_(?:aoe|area)$").search(n) != null else 2 if n == own or n.replace("sorc_", "sorcerer_") == own else 1 if SkillCalls._rx("_(?:aoe|area)_|_persistent$|_buff$").search(n) != null else 0
		if fits > int(ground[1]):
			ground = [int(g), fits]
		var on_foe := 3 if n.ends_with("_persistent") else 2 if n.ends_with("_application") else 1 if n.ends_with("_debuff") else 0
		if on_foe > int(sign[1]):
			sign = [int(g), on_foe]
	return {"ground": ground[0], "sign": sign[0] if sign[0] != ground[0] else 0}


## The wall a skill puts up: {actor, width, thick (m)}: the first actor under it that can be struck (ptMonsterData) and has a box in the way
## (ptCollData.aabbCollision). HYPOTHESIS: the first is the plain one, those of its upgrades and of its bursting follow.
static func fence(storage, sno: int) -> Dictionary:
	for a in Depends.actors_of(storage, sno):
		var r = JSON.parse_string(storage.record_json(int(a)))
		if not (r is Dictionary) or not (r.get("ptMonsterData") is Array) or (r.ptMonsterData as Array).is_empty() or not (r.get("ptCollData") is Array) or (r.ptCollData as Array).is_empty():
			continue
		var half: Array = (r.ptCollData[0].get("aabbCollision", {}) as Dictionary).get("wvExt", [])
		if half.size() == 3 and float(half[0]) > 0.0:
			return {"actor": int(a), "width": 2.0 * float(half[0]), "thick": 2.0 * float(half[1])}
	return {}


# ---- in the fight ----------------------------------------------------------------------------------------------------
var out := []        # the places now: {use, z, node, on, at, left, next, wait, armed, began}


var _ambient = null
func clear() -> void:
	for w in out.duplicate():
		_gone(w)


## For state_looks.gd tick(): the places as bodies.
func bodies() -> Array:
	return out.filter(func(w): return w.on.has("shows") and is_instance_valid(w.node)).map(func(w): return [w.on, w.node, w.use.actor, false, w.z.radius])


## What the bar's skills will show.
static func names(use: Dictionary) -> Array:
	var got := []
	for z in use.get("zones", []):
		for k in ["ground", "sign"]:
			if int(z.get(k, 0)) > 0:
				got.append("fx%d@0" % int(z[k]))
	return got


## The hero uses a skill: the places that are all of its damage begin as its blow would land.
func used(c, use: Dictionary) -> void:
	for z in use.get("zones", []):
		if z.alone:
			_begin(c, use, z, maxf(0.0, float(use.get("hit_at", 0.0))), {})


## His blow has struck: those it leaves behind begin there.
func struck(c, a: Dictionary, use: Dictionary) -> void:
	for z in use.get("zones", []):
		if not z.alone and not out.any(func(w): return is_same(w.of, z) and w.began > Time.get_ticks_msec() - 300):      # (one a use)
			_begin(c, use, z, 0.0, a)


func _begin(_c, use: Dictionary, z: Dictionary, after: float, a: Dictionary) -> void:
	if Rules.flag("fight.zones", true):
		var of := z
		var longer := float(use.get("longer", 1.0))
		if longer != 1.0:      # (stats.gd lasts_longer; HYPOTHESIS: what it deals "over n seconds" goes on at the same rate)
			z = z.merged({"seconds": float(z.seconds) * longer, "over": float(z.seconds)}, true)
		out.append({"use": use, "of": of, "z": z, "wait": after, "foe": a, "node": null, "on": {}, "at": Vector3.INF, "left": float(z.seconds), "next": 0.0, "armed": INF, "began": Time.get_ticks_msec()})


func _place(c, w: Dictionary) -> void:
	var hero := c.hero as Node3D
	w.at = hero.position
	if w.z.where == "aim":
		var foe: Dictionary = w.foe
		if foe.is_empty():
			foe = c.hero._hit_on if "_hit_on" in c.hero else {}
			if foe.is_empty() or foe.get("dead", false) or not is_instance_valid(foe.get("node")):
				foe = c.ambient.target_near(hero.position, float(w.use.reach) + 0.5, c.barred)
		var there: bool = not foe.is_empty() and is_instance_valid(foe.get("node"))
		w.at = (foe.node as Node3D).position if there else hero.position + hero.basis.x.normalized() * minf(float(w.use.reach), Rules.num("fight.summon_far", 10.0))
	w.foe = {}
	var node := Node3D.new()
	hero.get_parent().add_child(node)
	node.position = w.at
	node.rotation = hero.rotation
	w.node = node
	if int(w.z.get("ground", 0)) > 0:
		w.on["shows"] = {"fx%d@0" % int(w.z.ground): {"left": INF, "clip": false}}
	if w.z.holds:
		w["sides"] = {}
		_wall_up(c, w)
	if float(w.z.arms) > 0.0:
		w.armed = maxf(0.0, float(w.z.arms) - (c.stats._gives("Trap_Arm_Time_Reduction_Seconds") if HeroStates.has_tag(w.use, HeroStates.TRAP) else 0.0))
	print("combat: %s has a place of %.1f m at %s for %.1f s" % [String(w.use.get("name", "")), w.z.radius, (w.at as Vector3).snapped(Vector3.ONE * 0.1), float(w.z.seconds)])


# ---- in the fight, a wall round a place ----

# Its pieces side by side on the ring, as many as close it.
func _wall_up(c, w: Dictionary) -> void:
	var f: Dictionary = w.z.get("fence", {})
	w["pieces"] = []
	if f.is_empty() or not c.casts.place.is_valid():
		return
	var n := maxi(3, roundi(TAU * float(w.z.radius) / float(f.width)))
	var items := []
	for i in n:
		var out_ := Vector3(1, 0, 0).rotated(Vector3(0, 0, 1), TAU * i / n)
		items.append({"actor": int(f.actor), "position": c.summons._floor(c, w.at + out_ * float(w.z.radius), w.at), "rotation": Quaternion(Vector3(0, 0, 1), TAU * i / n + PI * 0.5), "groups": [], "spawner": 0, "team": c.stats.TEAM_ALLIES, "enter": "called", "summon_no": i})
	c.casts.place.call(items, func(placed):
		for e in placed if is_instance_valid(c.ambient) else []:
			for a in c.ambient.actors.filter(func(x): return is_same(x.get("node"), e.node)):
				a["peace"] = true
				a["called_by_hero"] = true
				a.walk = false
				if out.has(w):
					w.pieces.append(a)
				else:
					c.ambient.take_out(a))


# OURS: who was within the ring when it rose stays within, who was not stays out; the hero passes. Its pieces are not broken.
func _keeps(c, w: Dictionary) -> void:
	var r := float(w.z.radius)
	var half := float((w.z.get("fence", {}) as Dictionary).get("thick", 1.0)) * 0.5
	for a in c.ambient.actors:      # (all of them: a leap or a push may carry one far in a turn)
		if not is_instance_valid(a.get("node")) or not w.sides.has((a.node as Node3D).get_instance_id()) and Reach.apart((a.node as Node3D).position, w.at) > r + 4.0:
			continue
		if not c.ambient.harmable(a) or w.pieces.has(a):
			continue
		var node := a.node as Node3D
		var from: Vector3 = node.position - w.at
		from.z = 0.0
		if not w.sides.has(node.get_instance_id()):
			w.sides[node.get_instance_id()] = from.length() < r
		var body := float(a.get("radius", 0.0))
		var want := minf(from.length(), maxf(0.0, r - half - body)) if w.sides[node.get_instance_id()] else maxf(from.length(), r + half + body)
		if not is_equal_approx(want, from.length()):
			var to: Vector3 = w.at + (from.normalized() if from.length() > 0.01 else Vector3(1, 0, 0)) * want
			node.position = c.summons._floor(c, Vector3(to.x, to.y, node.position.z), node.position)


func _in(c, at: Vector3, radius: float) -> Array:
	return c.ambient.near(at, radius + 2.0).filter(func(a): return c.ambient.harmable(a) and is_instance_valid(a.get("node")) and c.ambient.life_of(a) > 0.0 \
		and Reach.apart((a.node as Node3D).position, at) - float(a.get("radius", 0.0)) <= radius)


func tick(c, dt: float) -> void:
	_ambient = c.ambient
	if c.hero == null or not (c.hero is Node3D):
		return
	for w in out.duplicate():
		if float(w.wait) > 0.0:
			w.wait -= dt
			if float(w.wait) > 0.0:
				continue
		var z: Dictionary = w.z
		if w.at == Vector3.INF:
			_place(c, w)
			if z.laid:
				_lay(c, w)
		if z.goes:
			w.at = (c.hero as Node3D).position
			w.node.position = w.at
		if z.laid:      # it is over once laid; its picture stays its own time
			w["seen"] = float(w.get("seen", Rules.num("fight.zone_seen", 1.5))) - dt
			if float(w.seen) <= 0.0:
				_gone(w)
			continue
		if float(w.armed) < INF:
			w.armed -= dt
			if float(w.armed) > 0.0:
				continue
			if _in(c, w.at, z.radius).is_empty():
				if float(w.armed) < -Rules.num("fight.zone_trap_waits", 30.0):
					_gone(w)
				continue
			w.armed = INF
		w.left -= dt
		w.next -= dt
		if z.holds:
			_keeps(c, w)
		elif float(w.next) <= 0.0:
			var every: float = _every(z)
			w.next += every
			_beat(c, w, every)
		if float(w.left) <= 0.0:
			_gone(w)
	# the cursed
	for a in c.ambient.actors:
		if a.has("cursed"):
			_curse_tick(c, a, dt)


func _gone(w: Dictionary) -> void:
	for a in w.get("pieces", []):
		if is_instance_valid(a.get("node")) and is_instance_valid(_ambient):
			_ambient.take_out(a)
	if is_instance_valid(w.node):
		(w.node as Node).queue_free()
	out.erase(w)


static func _every(z: Dictionary) -> float:
	if float(z.every) > 0.0:
		return float(z.every)
	return maxf(0.1, Rules.num("fight.dot_tick", 0.5) if z.whole or (z.blows as Array).is_empty() else Rules.num("fight.zone_every", 1.0))


func _beat(c, w: Dictionary, every: float) -> void:
	var z: Dictionary = w.z
	var at: Vector3 = w.at
	if z.burst:      # one place of it each time, at a foe
		var them := _in(c, at, Rules.num("followers.fight_reach", 14.0))
		if them.is_empty():
			return
		at = (them[c.rng.randi() % them.size()].node as Node3D).position
	for a in _in(c, at, z.radius):
		HeroStates.holds(c, a, w.use, maxf(every, _longest(z)) + 0.1)
		for b in z.blows:
			c.lands(a, w.use, b, w.at, (every / maxf(every, float(z.get("over", z.seconds)))) if z.whole else 1.0)
		for l in z.dots:
			if not a.get("dead", false):
				c.lands(a, w.use, {"scalar": l.scalar, "class_scalar": l.class_scalar, "damage_type": l.damage_type, "dot": true, "points_times": float(w.use.get("stack_times", 1.0))}, w.at, every)
		if not a.get("dead", false) and not (z.lays as Array).is_empty():
			c._lay_on(a, (w.use as Dictionary).merged({"lays": (z.lays as Array).map(func(l): return l.merged({"v": float(l.get("v", 0.0)) * every / maxf(every, float(z.get("over", z.seconds)))}, true) if l.get("cc", -1) == States.CHILL else l)}, true), int(c.hero.level), c.state_with(a))


# How long what it lays on one lasts.
static func _longest(z: Dictionary) -> float:
	var s := 0.0
	for l in z.lays:
		s = maxf(s, float(l.get("seconds", 0.0)))
	return s


func _lay(c, w: Dictionary) -> void:
	var z: Dictionary = w.z
	var there := _in(c, w.at, z.radius)
	print("combat: %s takes hold of %d foes" % [String(w.use.get("name", "")), there.size()])
	for a in there:
		c.struck(a)
		c.react(a)
		HeroStates.holds(c, a, w.use, maxf(float(z.seconds), _longest(z)))
		c._lay_on(a, (w.use as Dictionary).merged({"lays": z.lays}, true), int(c.hero.level), c.state_with(a))
		if float(z.weak_for) > 0.0:
			var numbers: Dictionary = c.stats.numbers_of_states()
			States.lay(a, States.WEAKENED, float(z.weak_for), float(z.weaken) if float(z.weaken) > 0.0 else float(numbers.weakened), int(c.monster(int(a.get("actor", -1))).get("immune", 0)), numbers)
			c._fighters_of = null
		if z.get("curse", false):
			(a.get_or_add("cursed", {}) as Dictionary)[int(w.use.power)] = {"use": w.use, "z": z, "left": float(z.seconds), "next": float(z.every)}
			if int(z.get("sign", 0)) > 0:
				(a.get_or_add("shows", {}) as Dictionary)["fx%d@0" % int(z.sign)] = {"left": INF, "clip": false}      # (_curse_tick takes it off: monster_casts.gd tells the time of fighting ones alone)


func _curse_tick(c, a: Dictionary, dt: float) -> void:
	for power in a.cursed.keys():
		var k: Dictionary = a.cursed[power]
		k.left -= dt
		if a.get("dead", false) or not is_instance_valid(a.get("node")) or float(k.left) <= 0.0:
			a.cursed.erase(power)
			if a.has("shows"):
				(a.shows as Dictionary).erase("fx%d@0" % int(k.z.get("sign", 0)))
				if (a.shows as Dictionary).is_empty():
					a.erase("shows")
			continue
		if float(k.z.every) <= 0.0:
			continue
		k.next -= dt
		if float(k.next) <= 0.0:
			k.next += float(k.z.every)
			for b in k.z.blows:
				c.lands(a, k.use, b, (a.node as Node3D).position, 1.0)
	if (a.cursed as Dictionary).is_empty():
		a.erase("cursed")


## A foe's blow has landed on the hero.
func acts(c, a: Dictionary) -> void:
	for power in a.get("cursed", {}).keys():
		var k: Dictionary = a.get("cursed", {}).get(power, {})
		for b in k.get("z", {}).get("acts", []):
			c.lands(a, k.use, b, (a.node as Node3D).position, 1.0)
