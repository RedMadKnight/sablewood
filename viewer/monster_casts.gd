# What a monster does in a fight beside its blows: it shields itself, heals, strengthens itself and its allies, lays a
# curse on the hero, calls others and raises the fallen. combat.gd monster() reads the powers with read(), its loop asks
# pick() and hands the moment of the clip to cast(). docs/10_actors.md "What monsters cast" has the counts.
#
# From the records:
#   ActorDefinition.ptMonsterData[0]:
#       arSummonActors[] {snoSummonActor, dwMaxConcurrentCount, dwWeight, tSummonRange [least, spread]}   whom it calls
#       nSummonMaxConcurrent, nSummonMaxTotal, flSummonLifetime (0: no end), bKillSummonsOnDeath
#   PowerDefinition.arBuffs[] {bHasDamageShield, tDamageShield.tHitpointScalar, tDuration, bInfinite, bHarmful}
#   PowerDefinition.arPayloads[].arBuffsToApply (a harmful one with no damage: the butcher's shout), tHeal
#   PowerDefinition.bAllowsDeadTargets, bCastTargetAllies, tAttackRadius, tCooldownTime
# HYPOTHESIS: no field says that a power calls, heals or strengthens (its script does, which is not read). The words of
#   its name say it (WORDS); a call counts only for one that has arSummonActors, a raising only with bAllowsDeadTargets.
# HYPOTHESIS (fight.casts_by_ai): it casts of its own will only what its AI names (ptMonsterData[0].arAIBehaviors, depends.gd). Its
#   anim sets hold clips for more: spider_adult (159858) has one for Spider_SpiderHost_Summon, which no AI names; the powers that bring
#   an adult out of a dying host do (spider_host_explode, 198625). See left_out for when nothing is taken away.
# HYPOTHESIS: a shield's tHitpointScalar is a share of its bearer's whole life, whatever its eType; one without an end
#   stands until it is broken.
# HYPOTHESIS: a heal's share of life is tHeal's, else that of its payload without a kind of damage (knight_caster_heal 0.17),
#   of the healer's own whole life, as a shield's is of its bearer's: of a boss's it undid 25 blows (1614677, 70,000 of 414,000).
# What is seen of it (shows_of, state_looks.gd): the effect group of its clip (AnimationDefinition.ptPermutations[].snoEffectGroup),
#   each phase's in its time, and PowerDefinition.snoCastingEffectGroup at tCastingEffectGroupHardpointOverride for
#   flCastingEffectGroupDuration s (HYPOTHESIS: 0 is as long as the cast). No payload of these powers names an impact, no arBuffs
#   entry an effect: what stands on the body while a shield or a buff lasts is not in the records, but for a
#   dwShaderMapOverride on a few (a shader, not read). A curse is seen on the hero by the controls it lays.
# OURS (rules.gd, fight.cast_*): how often and when they are used (tCooldownTime is 0 on nearly all), and how much stronger a
#   buff makes: the records hold its time, not what it gives.
extends RefCounted

const BossPhases = preload("res://viewer/boss_phases.gd")
const DungeonAffixes = preload("res://viewer/dungeon_affixes.gd")
const Depends = preload("res://viewer/depends.gd")
const HeroWay = preload("res://viewer/hero_way.gd")
const MonsterWays = preload("res://viewer/monster_ways.gd")
const Rules = preload("res://viewer/rules.gd")
const States = preload("res://viewer/states.gd")

const WORDS := {
	"heal": ["heal", "healing", "cure"],
	"raise": ["resurrect", "rez"],
	"summon": ["summon", "summons", "adds"],
	"buff": ["buff", "enrage", "frenzy", "shout", "howl", "roar", "empower"]}
const FOR_ALL := ["ally", "allies", "minions", "shout", "howl", "roar"]      # a buff with such a word is for those round it too
# parts of a story, a death or a stagger, and the anim keys: not cast in a fight
const NOT_CAST := ["anim", "animating", "death", "kill", "despawn", "stagger", "setup", "stun", "intro", "opening", "cutscene", "taunt", "debuff"]
# words that say whose story a power is of, not what it does: such a one counts only when its AI names it (HYPOTHESIS). Of the 13 foes with
# one 7 have it so: QST_Hawe_Verge_npcF_Valtha_Boss_summon; the others only share an anim set with who does.
const STORY := ["npc", "qst"]
const SLOT := "attack_cast"      # its clips' names on the actor (ambient.gd takes those that begin with "attack")

var place := Callable()          # scenes.gd place_actors(items, done) -> false while the worker is busy; none: nobody is called
var ground := Callable()         # quest_runner.gd called_places(actor) -> [Vector3]: the spawners its marker is linked to; none: round it
var _calls := []                 # those called and not put down yet


## The words of a power's name, small: "Skeleton_Caster_SummonSkeletons" -> skeleton, caster, summon, skeletons.
static var _word: RegEx = null
static var _word_lock := Mutex.new()
static func words(name: String) -> Array:
	_word_lock.lock()
	if _word == null:
		_word = RegEx.create_from_string("[A-Z]+(?![a-z])|[A-Z]?[a-z]+")
	var out := _word.search_all(name).map(func(m): return m.get_string().to_lower())
	_word_lock.unlock()
	return out


## A power of one badly hurt (HYPOTHESIS, fight.enraged_below): "zombie_melee_attack_enraged", or one that ends in "enrage" ("dreg_brute_enrage"; not
## "wildlife_RatCaller_enrageRats", which enrages others every 30 to 60 s by its own formulas).
static func enrages(name: String) -> bool:
	var w := words(name)
	return "enraged" in w or not w.is_empty() and w[-1] == "enrage"


static func _any(words_of: Array, of: Array) -> bool:
	return words_of.any(func(w): return w in of)


static func of_story(name: String) -> bool:
	return _any(words(name), STORY)


static func named_by_ai(storage, behaviours: Array) -> Dictionary:
	return Depends.ai_powers(storage, behaviours.filter(func(b): return b != null).map(func(b): return int(b.get("sno", -1)) if b is Dictionary else int(b)))


## The spawners a marker of `set_record` is linked to: {its nID: [their nIDs]} (ptMarkerLinks, eGizmoType 28).
static func spawner_links(set_record: Dictionary) -> Dictionary:
	var gizmo := {}
	for mk in set_record.get("tMarkerSet", []):
		var base = mk.get("ptBase") if mk is Dictionary else null
		if base is Array and not base.is_empty() and base[0] is Dictionary and int(base[0].get("eGizmoType", -1)) == 28:
			gizmo[int(mk.get("nID", -1))] = true
	var out := {}
	for mk in set_record.get("tMarkerSet", []) if not gizmo.is_empty() else []:
		var to: Array = (mk.get("ptMarkerLinks", []) if mk.get("ptMarkerLinks") is Array else []).map(func(l): return int(l.get("nMarkerID", -1))).filter(func(n): return gizmo.has(n))
		if not to.is_empty():
			out[int(mk.get("nID", -1))] = to
	return out


## Whom a monster calls (ptMonsterData[0]): {"who": [{actor, most, weight, least, spread}], "alive", "total", "seconds", "die_with"}.
static func summons_of(md: Dictionary) -> Dictionary:
	var who := []
	for s in md.get("arSummonActors", []):
		if not (s is Dictionary) or not (s.get("snoSummonActor") is Dictionary) or int(s.snoSummonActor.get("sno", -1)) <= 0:
			continue
		var n: Array = s.get("tSummonRange", [])
		who.append({"actor": int(s.snoSummonActor.sno), "most": int(s.get("dwMaxConcurrentCount", 0)), "weight": float(s.get("dwWeight", 0)),
			"least": int(n[0]) if n.size() > 0 else 1, "spread": int(n[1]) if n.size() > 1 else 0})
	return {"who": who, "alive": int(md.get("nSummonMaxConcurrent", 0)), "total": int(md.get("nSummonMaxTotal", 0)),
		"seconds": float(md.get("flSummonLifetime", 0.0)), "die_with": int(md.get("bKillSummonsOnDeath", 0)) != 0}


## A power that is no blow as a cast, {} when it is none known here: {"cast": heal, shield, curse, raise, summon or buff,
## "share" (of life), "seconds" (INF: no end), "all" (its allies too), "lays" (a curse's), "radius", "cooldown"}.
## `value`: Callable(text) -> a number or null; `lays`: what its payloads leave on the hero (combat.gd _attack_lays).
static func read(name: String, p: Dictionary, value: Callable, summons: Dictionary, lays: Array) -> Dictionary:
	var w := words(name)
	if _any(w, NOT_CAST):
		return {}
	var number := func(d, key: String) -> float:
		var v = value.call(String((d.get(key, {}) as Dictionary).get("formula", ""))) if d is Dictionary and d.get(key) is Dictionary else null
		return float(v) if v != null else 0.0
	var out := {"cast": "", "share": 0.0, "seconds": 0.0, "all": int(p.get("bCastTargetAllies", 0)) != 0 or _any(w, FOR_ALL), "lays": [],
		"radius": number.call(p, "tAttackRadius"), "cooldown": number.call(p, "tCooldownTime")}
	var shield := {}
	var lasts := 0.0
	for b in p.get("arBuffs", []):
		if not (b is Dictionary) or int(b.get("bHarmful", 0)) != 0:
			continue
		var endless := int(b.get("bInfinite", 0)) != 0
		var seconds: float = number.call(b, "tDuration")
		if not endless:
			lasts = maxf(lasts, seconds)
		var share: float = number.call(b.get("tDamageShield", {}), "tHitpointScalar")
		if int(b.get("bHasDamageShield", 0)) != 0 and share > float(shield.get("share", 0.0)):
			shield = {"share": share, "seconds": INF if endless else seconds}
	if _any(w, WORDS.heal):
		out.cast = "heal"
		for pl in p.get("arPayloads", []):
			if pl is Dictionary:
				out.share = maxf(float(out.share), number.call(pl.get("tHeal", {}), "tHitpointScalar"))
		if float(out.share) <= 0.0:
			for pl in p.get("arPayloads", []):
				if pl is Dictionary and int(p.get("eDamageType", 0)) < 0 and int(pl.get("eForcedDamageType", -1)) < 0:
					out.share = maxf(float(out.share), number.call(pl.get("tDamage", {}), "tHitpointScalar"))
	elif not shield.is_empty():
		out.cast = "shield"
		out.merge(shield, true)
	elif not lays.is_empty():
		out.cast = "curse"
		out.lays = lays
	elif _any(w, WORDS.raise) and int(p.get("bAllowsDeadTargets", 0)) != 0:
		out.cast = "raise"
	elif _any(w, WORDS.summon) and not (summons.who as Array).is_empty():
		out.cast = "summon"
	elif _any(w, WORDS.buff) and not (p.get("arBuffs", []) as Array).is_empty():
		out.cast = "buff"
		out.seconds = lasts
	return out if out.cast != "" else {}


## Which of a foe's casts are not its own: power -> true. Only where its AI names others of its blows or casts, so that the table does
## tell of it; and none that its record, a spawner's or what these lead to names (depends.gd). OURS (fight.casts_by_name): nor one
## called after the foe itself (skeleton_boss: skeleton_boss_summon_skeletons, which nothing in the table names) or after the anim set its
## clip is in, which is named for the kind (cultist_summoner_boss_camp_churchofkaramat, set and power cultist_summoner...).
static func left_out(storage, actor: int, behaviours: Array, attacks: Array, casts: Array) -> Dictionary:
	if casts.is_empty() or not Rules.flag("fight.casts_by_ai", true):
		return {}
	var named := named_by_ai(storage, behaviours)
	if not (attacks + casts).any(func(k): return named.has(int(k.power))):
		return {}
	var beside: Dictionary = Depends.beside(storage, actor)
	var own := String(storage.sno_info(actor).get("name", ""))
	var out := {}
	for k in casts:
		if not named.has(int(k.power)) and not beside.has(int(k.power)) and not (Rules.flag("fight.casts_by_name", true) and [own, String(k.get("set", ""))].any(func(n): return n != "" and String(k.name).to_lower().begins_with(n.to_lower()))):
			out[int(k.power)] = true
	return out


## What is seen of a power as it is cast: [{"name" (state_looks.gd: "clip<group>", "fx<group>@<hardpoint>"), "at", "seconds"}].
static func shows_of(p: Dictionary, steps: Array, length: float, cast := -1) -> Array:
	var out := []
	var group := func(v) -> int: return int(v.get("sno", -1)) if v is Dictionary else -1
	var g: int = cast if cast > 0 else group.call(p.get("snoCastingEffectGroup"))      # (`cast`: another in its place)
	if g > 0:
		var over = p.get("tCastingEffectGroupHardpointOverride")
		var info = over.get("tInfo") if over is Dictionary else null
		var seconds := float(p.get("flCastingEffectGroupDuration", 0.0))
		out.append({"name": "fx%d@%d" % [g, int(info.get("dwHash", 0)) if info is Dictionary else 0], "at": 0.0, "seconds": seconds if seconds > 0.0 else length})
	for s in steps:
		if int(s.effect) > 0:
			out.append({"name": "clip%d" % int(s.effect), "at": float(s.at), "seconds": float(s.seconds)})
	return out


# ---- in the fight ----

## A cast's clip begins: its effects are shown in their time (tick), those of the clip only while it is played.
func begin(a: Dictionary, k: Dictionary) -> void:
	show(a, k.get("shows", []))


func show(a: Dictionary, shows: Array, in_clip := true) -> void:
	if shows.is_empty() or not Rules.flag("fight.cast_looks", true):
		return
	a["to_show"] = (a.get("to_show", []) as Array).filter(func(s): return s.get("hit", false)) \
		+ shows.map(func(s): return {"name": s.name, "at": float(s.at), "seconds": float(s.seconds), "clip": in_clip and String(s.name).begins_with("clip")})


## What a blow shows on the one it has hit (arPayloads[].snoTargetImpactEffectGroup, else snoNormalHitEffectGroup). OURS: for how long.
static func impact(a: Dictionary, group: int, seconds := 0.0) -> void:      # (`seconds`: as the record tells it)
	if group > 0 and Rules.flag("fight.cast_looks", true):
		(a.get_or_add("to_show", []) as Array).append({"name": "fx%d@0" % group, "at": 0.0, "seconds": seconds if seconds > 0.0 else Rules.num("fight.impact_seen", 1.0), "clip": false, "hit": true})


static func impact_of(payload: Dictionary) -> int:
	for k in ["snoTargetImpactEffectGroup", "snoNormalHitEffectGroup"]:
		if payload.get(k) is Dictionary and int(payload[k].get("sno", -1)) > 0:
			return int(payload[k].sno)
	return -1


# `shows` holds what is seen now: name -> {left, clip}. What is to be seen again while it still is goes for one frame, so that it begins anew.
static func _show_tick(a: Dictionary, dt: float, breaks: bool) -> void:
	var gone := {}
	if a.has("shows"):
		for name in a.shows.keys():
			a.shows[name].left -= dt
			if float(a.shows[name].left) <= 0.0 or (breaks and a.shows[name].clip):
				a.shows.erase(name)
				gone[name] = true
		if a.shows.is_empty():
			a.erase("shows")
	if a.has("to_show"):
		for s in a.to_show:
			s.at -= dt
			if float(s.at) <= 0.0 and not (breaks and s.clip) and (gone.has(s.name) or a.get("shows", {}).has(s.name)):
				if a.has("shows"):
					a.shows.erase(s.name)
				gone[s.name] = true
				s.at = 1e-6
			elif float(s.at) <= 0.0 and not (breaks and s.clip):
				var seen := {"left": float(s.seconds), "clip": s.clip}
				if s.has("flash"):      # (a blow's, hit_looks.gd: the way it went and how long its flash is)
					seen.merge({"flash": s.flash, "along": s.get("along", 0.0)})
				(a.get_or_add("shows", {}) as Dictionary)[s.name] = seen
		a.to_show = (a.to_show as Array).filter(func(s): return float(s.at) > 0.0 and not (breaks and s.clip))
		if a.to_show.is_empty():
			a.erase("to_show")

func clear() -> void:
	_calls.clear()


static func _boons(a: Dictionary) -> Dictionary:
	return a.get("boons", {})


## Which cast it begins now, {} for none: one ready, with its clip on the actor and a use for it. `f`: its fight.
func pick(c, a: Dictionary, f: Dictionary, m: Dictionary, gap: float, dt: float) -> Dictionary:
	# (its rest ends in this very frame, in which the loop lets it strike)
	if (m.get("casts", []) as Array).is_empty() or float(f.get("rest", 0.0)) > dt or not Rules.flag("fight.casts", true):
		return {}
	if not f.has("cool"):
		f.cool = {}
	var can := []
	for k in m.casts:
		if not States.may_use(a, k.get("controls", {})) or k.get("turn", false) and not BossPhases.may(a, k):
			continue
		if enrages(String(k.name)) and float(a.get("life", 1.0)) >= BossPhases.enraged_below(m) * float(a.get("life_max", 1.0)):
			continue
		if not f.cool.has(int(k.power)):      # OURS: the first within so many seconds of the fight's start
			f.cool[int(k.power)] = c.rng.randf() * Rules.num("fight.cast_first", 3.0)
		# OURS, where the record gives no time: the wait for another shield begins when this one is gone (broken or over). From its
		# making, 15 s, a knight whose shield was broken late had the next at once and was hardly ever without
		if k.cast == "shield" and k.get("wait_after", false) and _boons(a).has("shield"):
			f.cool[int(k.power)] = maxf(float(f.cool[int(k.power)]), float(k.cooldown))
			continue
		if float(f.cool[int(k.power)]) > 0.0 or a.get("player") == null or not (a.player as AnimationPlayer).has_animation(c.step_slot(String(k.slot), k.get("steps", []), 0)):
			continue
		if gap > (float(k.radius) if k.cast == "curse" and float(k.radius) > 0.0 else Rules.num("fight.cast_range", 12.0)):
			continue
		if _wanted(c, a, k, m):
			can.append(k)
		else:
			f.cool[int(k.power)] = Rules.num("fight.cast_look", 0.5)      # OURS: asked again a little later
	return can[c.rng.randi() % can.size()] if not can.is_empty() else {}


func _wanted(c, a: Dictionary, k: Dictionary, m: Dictionary) -> bool:
	match String(k.cast):
		"shield":
			return not _boons(a).has("shield")
		"heal":
			return not _hurt_most(c, a, k).is_empty()
		"buff":
			return not _boons(a).has(int(k.power))
		"summon":
			if ground.is_valid():
				ground.call(a)      # (its marker set is read by the worker meanwhile)
			return place.is_valid() and not _call(c, a, m).is_empty()
		"raise":
			return place.is_valid() and _room(c, a, m) > 0 and not _fallen(c, a, k, m).is_empty()
	return true


static func _near(k: Dictionary) -> float:
	return maxf(float(k.radius), Rules.num("fight.cast_ally_reach", 8.0))


# The foes of the hero round `a`, itself among them, that stand and can fight.
func _allies(c, a: Dictionary, reach: float) -> Array:
	var out := []
	for o in c.ambient.actors:
		if o.get("dead", false) or o.get("held", false) or o.get("peace", false) or o.get("player") == null or not is_instance_valid(o.get("node")) or not (o.node as Node3D).visible:
			continue
		if (o.node as Node3D).position.distance_to((a.node as Node3D).position) > reach:
			continue
		if is_same(o, a) or (c.met(int(o.get("actor", -1))) and not c.monster(int(o.actor)).is_empty() and c.ambient.life_of(o) > 0.0):
			out.append(o)
	return out


# The one worst hurt, below fight.cast_heal_below of its life.
func _hurt_most(c, a: Dictionary, k: Dictionary) -> Dictionary:
	var best := {}
	var least := Rules.num("fight.cast_heal_below", 0.7)
	for o in _allies(c, a, _near(k)):
		var part := float(o.get("life", 0.0)) / maxf(0.001, c.ambient.life_of(o))
		if part < least:
			least = part
			best = o
	return best


## The clip has come to the moment of the cast.
func cast(c, a: Dictionary, k: Dictionary) -> void:
	var m: Dictionary = c.monster(int(a.get("actor", -1)))
	var who := int(a.get("actor", -1))
	for other in m.casts:      # OURS: two of a kind (the knight's two shields) wait together
		if other.cast == k.cast and a.has("fight") and a.fight.has("cool"):
			a.fight.cool[int(other.power)] = maxf(float(a.fight.cool.get(int(other.power), 0.0)), float(k.cooldown))
	match String(k.cast):
		"shield":
			var share: float = float(k.share) * Rules.num("fight.cast_shield_scale", 1.0)
			_give(a, "shield", {"left": float(k.seconds) if float(k.seconds) > 0.0 else Rules.num("fight.cast_seconds", 8.0), "life": share * c.ambient.life_of(a)})
			print("combat: %d shields itself with %s, %.1f" % [who, k.name, float(a.boons.shield.life)])
		"heal":
			var o := _hurt_most(c, a, k)
			if not o.is_empty():
				var share := float(k.share) if float(k.share) > 0.0 else Rules.num("fight.cast_heal", 0.2)
				o.life = minf(float(o.life_max), float(o.life) + share * c.ambient.life_of(a))
				print("combat: %d heals %d with %s, life %.0f of %.0f" % [who, int(o.actor), k.name, float(o.life), float(o.life_max)])
		"buff":
			var on: Array = _allies(c, a, _near(k)) if k.all else [a]
			for o in on:
				_give(o, int(k.power), {"left": float(k.seconds) if float(k.seconds) >= 1.0 else Rules.num("fight.cast_seconds", 8.0),
					"blow": Rules.num("fight.cast_buff_blow", 1.25), "pace": Rules.num("fight.cast_buff_pace", 1.2)})
			print("combat: %d strengthens %d with %s" % [who, on.size(), k.name])
		"summon":
			var s := _call(c, a, m)
			if not s.is_empty():
				var items := []
				var places := _places(c, a)
				for i in int(s.count):
					items.append({"actor": int(s.actor), "position": places.pop_back() if not places.is_empty() else _spot(c, a), "rotation": (a.node as Node3D).quaternion, "enter": "called"})
				print("combat: %d calls %d of %d with %s" % [who, items.size(), int(s.actor), k.name])
				_put(a, m, items, {})
		"raise":
			var body := _fallen(c, a, k, m)
			if not body.is_empty() and _room(c, a, m) > 0:
				body["raised"] = true
				print("combat: %d raises %d with %s" % [who, int(body.actor), k.name])
				_put(a, m, [{"actor": int(body.actor), "position": (body.node as Node3D).position, "rotation": (body.node as Node3D).quaternion, "enter": "raised"}], body)


static func _give(a: Dictionary, key, boon: Dictionary) -> void:
	if not a.has("boons"):
		a["boons"] = {}
	a.boons[key] = boon


## What is left of a blow on `a` once its shield has taken its part.
func through(a: Dictionary, damage: float) -> float:
	damage = MonsterWays.let_in(a, damage)
	var s: Dictionary = _boons(a).get("shield", {})
	if s.is_empty() or damage <= 0.0:
		return damage
	var took := minf(damage, float(s.life))
	s.life -= took
	if float(s.life) <= 0.0:
		a.boons.erase("shield")
		print("combat: the shield of %d breaks" % int(a.get("actor", -1)))
	return damage - took


## How many times harder it strikes ("blow") or faster it goes ("pace"). Of several buffs the greatest counts (OURS).
static func times(a: Dictionary, what: String) -> float:
	var out := 1.0
	for key in _boons(a):
		out = maxf(out, float(a.boons[key].get(what, 1.0)))
	return out * DungeonAffixes.times_of(a, what)


## The time of one: its boons run out, and one that was called for a while goes. True when it is gone.
func tick(c, a: Dictionary, dt: float) -> bool:
	_show_tick(a, dt, not (a.get("fight") is Dictionary) or String(a.fight.state) != "swing")
	if a.has("boons"):
		for key in a.boons.keys():
			a.boons[key].left -= dt
			if float(a.boons[key].left) <= 0.0:
				a.boons.erase(key)
	if float(a.get("summon_left", 0.0)) > 0.0:
		a.summon_left -= dt
		if float(a.summon_left) <= 0.0:
			_fell(c, a)
			return true
	return false


# ---- those it calls ----

## Whether it may bring others into this fight: it calls or raises, was not called itself (_room), and has not brought all it may.
static func brings(a: Dictionary, m: Dictionary) -> bool:
	if a.get("dead", false) or (int(a.get("summoned_by", 0)) != 0 and not Rules.flag("fight.cast_summoned_call", false)):
		return false
	if not (m.get("casts", []) as Array).any(func(k): return k.cast in ["summon", "raise"]):
		return false
	return int(m.summons.total) <= 0 or int(a.get("summons_made", 0)) < int(m.summons.total)


static func _of(a: Dictionary) -> int:
	return (a.node as Node3D).get_instance_id()


# Those it has called that still stand, with the ones on their way: actor -> how many.
func _called(c, a: Dictionary) -> Dictionary:
	var out := {}
	var id := _of(a)
	for o in c.ambient.actors:
		if int(o.get("summoned_by", 0)) == id and not o.get("dead", false):
			out[int(o.actor)] = int(out.get(int(o.actor), 0)) + 1
	for w in _calls:
		if int(w.by) == id:
			for it in w.items:
				out[int(it.actor)] = int(out.get(int(it.actor), 0)) + 1
	return out


# How many more it may have. HYPOTHESIS: a limit of 0 in the record is none told; fight.cast_summons_most (OURS) holds then.
# OURS (fight.cast_summoned_call): one that was called or raised calls nobody. The maggots (351937) name themselves among those
# they call: two and all their young went on without end.
func _room(c, a: Dictionary, m: Dictionary, have := {}) -> int:
	if int(a.get("summoned_by", 0)) != 0 and not Rules.flag("fight.cast_summoned_call", false):
		return 0
	var n := 0
	for k in (have if not have.is_empty() else _called(c, a)).values():
		n += int(k)
	var most: int = int(m.summons.alive) if int(m.summons.alive) > 0 else Rules.whole("fight.cast_summons_most", 6)
	most -= n
	if int(m.summons.total) > 0:
		most = mini(most, int(m.summons.total) - int(a.get("summons_made", 0)))
	return maxi(0, most)


# Whom it calls next: a draw by the records' weights among those it may still have, {"actor", "count"}; {} when none.
func _call(c, a: Dictionary, m: Dictionary) -> Dictionary:
	var have := _called(c, a)
	var room := _room(c, a, m, have)
	if room <= 0:
		return {}
	var can := []
	var total := 0.0
	for s in m.summons.who:
		var left := room if int(s.most) <= 0 else mini(room, int(s.most) - int(have.get(int(s.actor), 0)))
		if left > 0 and float(s.weight) > 0.0:
			can.append([s, left])
			total += float(s.weight)
	var at: float = c.rng.randf() * total
	for e in can:
		at -= float(e[0].weight)
		if at < 0.0 or is_same(e, can[-1]):
			return {"actor": int(e[0].actor), "count": clampi(maxi(1, int(e[0].least)) + c.rng.randi() % (maxi(0, int(e[0].spread)) + 1), 1, int(e[1]))}
	return {}


# A body near it that it may raise: of a kind it calls, or of its own family when it calls none; not a raised one's old body.
func _fallen(c, a: Dictionary, k: Dictionary, m: Dictionary) -> Dictionary:
	var kinds: Array = m.summons.who.map(func(s): return int(s.actor))
	for o in c.ambient.actors:
		if not o.get("dead", false) or o.has("raised") or o.has("breaks") or not is_instance_valid(o.get("node")) or not (o.node as Node3D).visible:
			continue
		if (o.node as Node3D).position.distance_to((a.node as Node3D).position) > _near(k) or not c.met(int(o.get("actor", -1))):
			continue
		var of: Dictionary = c.monster(int(o.actor))
		if not of.is_empty() and (int(o.actor) in kinds if not kinds.is_empty() else int(of.family) == int(m.family)):
			return o
	return {}


# Where they stand when its marker is linked to spawners (Valtha's to seven), in a chance order. HYPOTHESIS: that is what the
# links are for; whether these also put out their own monster by her script is not known, and they do not.
# OURS: only those on the floor, within fight.cast_ground m of it and with a way to it, as _spot has it.
func _places(c, a: Dictionary) -> Array:
	var out := []
	var at: Vector3 = (a.node as Node3D).position
	var store = c.ambient.get("storage")
	for p in ground.call(a) if ground.is_valid() else []:
		var to: Vector3 = p
		if to.distance_to(at) > Rules.num("fight.cast_ground", 30.0):
			continue
		if store != null and store.has_method("nav_straight"):
			var f = store.nav_floor(to + Vector3(0, 0, 0.5), 1)
			if not (f is Vector3) or (store.get_class() == "SwStorage" and not HeroWay.search(store, f, at, 1.0, false, 2000).reached):
				continue
			to = f
		out.append(to)
	for i in range(out.size() - 1, 0, -1):
		var j: int = c.rng.randi() % (i + 1)
		var x = out[i]
		out[i] = out[j]
		out[j] = x
	return out


# A place for one of them, OURS: within fight.cast_summon_ring m of it on the floor it stands on, else its own.
func _spot(c, a: Dictionary) -> Vector3:
	var at: Vector3 = (a.node as Node3D).position
	var store = c.ambient.get("storage")
	for i in 8:
		var to := at + Vector3(float(a.get("radius", 0.5)) + 0.5 + c.rng.randf() * Rules.num("fight.cast_summon_ring", 3.0), 0, 0).rotated(Vector3(0, 0, 1), c.rng.randf() * TAU)
		if store == null or not store.has_method("nav_straight"):
			return to
		if store.nav_straight(at, to):
			var f = store.nav_floor(to + Vector3(0, 0, 0.5), 1)
			# (one can walk back from it: a spider host stood on a lone place in a wall, 3 m over the fight)
			if f is Vector3 and (f as Vector3).distance_to(at) < 0.5 + to.distance_to(at) * 1.5 and (store.get_class() != "SwStorage" or HeroWay.search(store, f, at, 1.0, false, 600).reached):
				return f
	return at


func _put(a: Dictionary, m: Dictionary, items: Array, body: Dictionary) -> void:
	a["summons_made"] = int(a.get("summons_made", 0)) + items.size()
	_calls.append({"by": _of(a), "seconds": float(m.summons.seconds), "items": items, "body": body, "asked": false})


## Each frame: those called are put down once the worker is free, one lot at a time.
func bring(c) -> void:
	if _calls.is_empty() or _calls[0].asked or not place.is_valid():
		return
	var w: Dictionary = _calls[0]
	var by := instance_from_id(int(w.by))
	if by == null or not c.ambient.actors.any(func(o): return not o.get("dead", false) and is_instance_valid(o.get("node")) and _of(o) == int(w.by)):
		_calls.pop_front()      # who called them has fallen meanwhile
		return
	w.asked = true
	if not place.call(w.items, _stand.bind(weakref(c), w)):
		w.asked = false


func _stand(placed: Array, whose: WeakRef, w: Dictionary) -> void:
	var c = whose.get_ref()
	_calls.erase(w)
	if c == null or c.ambient == null or not is_instance_valid(c.ambient):
		return
	var nodes := placed.map(func(e): return e.node)
	for o in c.ambient.actors:
		if o.get("node") in nodes:
			o["summoned_by"] = int(w.by)
			if float(w.seconds) > 0.0:
				o["summon_left"] = float(w.seconds)
			_enter(c, o, placed[nodes.find(o.node)].get("enter_shows", []))
	if not placed.is_empty() and not (w.body as Dictionary).is_empty() and is_instance_valid(w.body.get("node")):
		(w.body.node as Node3D).visible = false


# One just put down plays the clip it comes in by, when it has one (combat.gd entrance, scenes.gd place_actors), and fights
# once that has ended.
func _enter(c, o: Dictionary, shows: Array) -> void:
	var player = o.get("player")
	if not (player is AnimationPlayer) or not (player as AnimationPlayer).has_animation("enter"):
		return
	var f: Dictionary = c._fight(o)
	if f.is_empty():
		return
	(player as AnimationPlayer).play("enter")
	(player as AnimationPlayer).seek(0.0, true)
	f.state = "hit"      # the state of one that is not free yet
	f.t = (player as AnimationPlayer).get_animation("enter").length
	o["walk"] = false      # (ambient's wandering leaves it alone meanwhile)
	show(o, shows, false)


# It falls without a blow of the hero's.
func _fell(c, a: Dictionary) -> void:
	_boons(a).clear()
	c.ambient.hurt(a, maxf(1.0, float(a.get("life", 0.0))) * 2.0)
	if a.get("dead", false):
		c._died(a)


## One has died: its boons end, and those it called go with it where its record says so (bKillSummonsOnDeath).
func died(c, a: Dictionary) -> void:
	for key in ["boons", "shows", "to_show"]:
		a.erase(key)
	var m: Dictionary = c.monster(int(a.get("actor", -1)))
	if m.is_empty() or not m.summons.die_with or not is_instance_valid(a.get("node")):
		return
	for o in c.ambient.actors.filter(func(o): return int(o.get("summoned_by", 0)) == _of(a) and not o.get("dead", false)):
		_fell(c, o)
