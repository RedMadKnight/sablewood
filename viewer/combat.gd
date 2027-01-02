# Basic combat in play, from the game's records: the hero's basic attack (its clip, the moment
# of the hit, the effect on the one hit), a monster's reaction (hit, death, the body), a
# monster's own attack, and where a scene's marker sets put monsters and their spawners.
#
# The chain of records, each link checked on all eight player classes and on the warg and the
# skeleton of the prologue:
#   PlayerClassDefinition (group 74).snoDefaultBasicAttack      -> PowerDefinition   (stats.gd basic_attack)
#   ActorDefinition.arAnimSets[]                                -> AnimSetDefinition
#   AnimSetDefinition.ptPowerEntryList[] {snoPower, snoAnim, snoFemaleOverrideAnim}
#                                                               a power is the key of its clip;
#                                                               the "AnimKey_..." keys, "GetHit",
#                                                               "Death" are powers too
#   AnimSetDefinition.ptWeaponClasses[]                         the held weapon classes the set is for
#                                                               (ItemTypeDefinition.eWeaponClass; 9 two
#                                                               one-handed, the barbarian's only set
#                                                               with a basic attack)
#   AnimationDefinition.ptPermutations[] {flFrameRate, nKeyframeCount, arContactFrames[0].nFrameNumber,
#                                         arInterruptFrames, snoEffectGroup}
#                                                               the frame the blow lands on; the
#                                                               swing's own effect
#   PowerDefinition.arPayloads[0] {tDamage.tHitpointScalar, snoTargetImpactEffectGroup}
#   EffectGroupDefinition.ptEffects[].tMsgTriggeredEvents.ptTriggerEvent[] (TriggerEventSpawnObject.snoname)
#   ActorDefinition.ptMonsterData[0] {snoMonsterFamily, szArchetype, flDamageScalarOverride}
#   MonsterFamilyDefinition.arArchetypes[] {szArchetypeName, flSpeedWalking, flSpeedRunning, flSpeedSprinting}
#   ActorDefinition {flFadeCorpseTimeUntilFade, flFadeCorpseTime}, ptCombatData[0].arJitterJoints
#   MarkerSetDefinition.tMarkerSet[] MarkerActorData {eActorType 1, ptMonsterActorData}   a monster, placed
#                                    MarkerActorData {eGizmoType 28, ptSpawnerGizmoData}  a spawner
#   ActorDefinition.ptGizmoData[0] (SpawnerGizmoData) {snoSpawnActor, tInstanceData}
#
# The file has two halves: the records read into plain dictionaries (no scene needed, the
# headless check viewer/checks/check_combat.gd prints them), and the play itself (attach, tick,
# strike), which works on ambient.gd's actor entries and on the hero's life.
extends RefCounted

const ClipAnim = preload("res://viewer/clip_anim.gd")
const Stats = preload("res://viewer/stats.gd")
const Paragon = preload("res://viewer/paragon.gd")
const PowerEvents = preload("res://viewer/power_events.gd")
const RuneWords = preload("res://viewer/rune_words.gd")
const HeroResource = preload("res://viewer/hero_resource.gd")
const Depends = preload("res://viewer/depends.gd")
const States = preload("res://viewer/states.gd")
const StateLooks = preload("res://viewer/state_looks.gd")
const BossPhases = preload("res://viewer/boss_phases.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const MonsterWays = preload("res://viewer/monster_ways.gd")
const HitLooks = preload("res://viewer/hit_looks.gd")
const MonsterTraits = preload("res://viewer/monster_traits.gd")
const BoxWay = preload("res://viewer/box_way.gd")
const ClipPhases = preload("res://viewer/clip_phases.gd")
const PowerFields = preload("res://viewer/power_fields.gd")
const PropUses = preload("res://viewer/prop_uses.gd")
var props := PropUses.new()
const Missiles = preload("res://viewer/missiles.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const PlacesAround = preload("res://viewer/places_around.gd")
const Reach = preload("res://viewer/reach.gd")
const BossCamera = preload("res://viewer/boss_camera.gd")
const Stagger = preload("res://viewer/stagger.gd")
const HeroStates = preload("res://viewer/hero_states.gd")
const HeroEffects = preload("res://viewer/hero_effects.gd")      # lucky hits, thorns, healing, the speed of boots
const HeroMoves = preload("res://viewer/hero_moves.gd")
const SkillRemaps = preload("res://viewer/skill_remaps.gd")

var storage
var stats: Stats = null
var powers := PowerEvents.new()   # what the hero's powers give for some seconds after an event
var runes := RuneWords.new()      # the words his runes make: runes.wear(inventory.rune_words(), self)
var looks := StateLooks.new()        # how the states are seen
var casts := MonsterCasts.new()      # what monsters do beside their blows: shields, heals, buffs, calls
var ways := MonsterWays.new()      # how they move and what they do between their blows
var missiles := Missiles.new()       # what shooters send, seen on its way
var on_hero := {}                 # the states laid on the hero (states.gd)
var _withstands := 0              # the kinds of control that do not take hold of him during the skill he uses (its arCCInfo)
var _free := 0.0                  # s in which no control takes hold of him ("Unstoppable")
const HeroGuard = preload("res://viewer/hero_guard.gd")
var forms := HeroStates.new()     # the form he is in, and the speed after a skill or an evade
var guard := HeroGuard.new()      # what his skills give him while it lasts
const PowerLines = preload("res://viewer/power_lines.gd")
const Summons = preload("res://viewer/summons.gd")
var summons := Summons.new()      # those his skills call to his side
const SkillZones = preload("res://viewer/skill_zones.gd")
var zones := SkillZones.new()      # the places his skills take
var traits := MonsterTraits.new()      # what champions and elites have besides
const SkillStacks = preload("res://viewer/skill_stacks.gd")
const WayFight = preload("res://viewer/way_fight.gd")
var mercenaries = null            # the hired one and the reinforcement (mercenaries.gd), of the play; it puts itself here
var way := WayFight.new()          # what the class's own ways do
var stacks := SkillStacks.new()    # Resolve, Ferocity, Overpower, Fortify and the like
var _move := [0.0, 1.0]           # what lines make of his pace: [added, times]
var _boots := 0.0                 # what his things add to it
var _every := {}                  # "<power>:<nth state>" -> blows since it was laid ("Every 4th Bash")
var _on_hit_in := 0.0             # s until a blow gives resource by a line of its own again (flResourceOnHitCooldown)
var _recs := {}       # SNO -> parsed record (the small ones: powers, anim sets, animations)
var _sets := {}       # actor SNO -> [anim set SNO]
var _monsters := {}   # actor SNO -> monster()
var _timings := {}    # "anim:permutation" -> clip_timing()


func _init(p_storage, p_stats: Stats = null) -> void:
	storage = p_storage
	stats = p_stats if p_stats != null else Stats.new(p_storage)


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	return int(v) if (v is float or v is int) else -1


func _rec(id: int) -> Dictionary:
	if id <= 0:
		return {}
	if not _recs.has(id):
		var text: String = storage.record_json(id)   # "" for a SNO with no record (some keys are names only)
		var r = JSON.parse_string(text) if not text.is_empty() else null
		_recs[id] = r if r is Dictionary else {}
	return _recs[id]


# An actor's anim sets, in the record's order (ActorDefinition.arAnimSets).
func anim_sets(actor: int) -> Array:
	if not _sets.has(actor):
		var out := []
		var r = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
		if r is Dictionary:
			for s in r.get("arAnimSets", []):
				if _sno(s) > 0:
					out.append(_sno(s))
		_sets[actor] = out
	return _sets[actor]


# The clip an actor plays a power with: the entry of its anim sets whose snoPower is the power.
# Among several sets the one made for what is held (ptWeaponClasses holds one of
# `weapon_classes`); none held or none fitting: the first set that has the power (ours: the
# hero in play holds nothing yet). `female`: the entry's snoFemaleOverrideAnim when it has one.
# {} when no set names the power.
func power_clip(actor: int, power: int, weapon_classes := [], female := false) -> Dictionary:
	var first := {}
	var best := {}
	var best_at := weapon_classes.size()
	for set_id in anim_sets(actor):
		var s := _rec(set_id)
		for e in s.get("ptPowerEntryList", []):
			if not (e is Dictionary) or _sno(e.get("snoPower")) != power:
				continue
			var anim := _sno(e.get("snoAnim"))
			if female and _sno(e.get("snoFemaleOverrideAnim")) > 0:
				anim = _sno(e.get("snoFemaleOverrideAnim"))
			if anim <= 0:
				continue
			var found := {"anim": anim, "set": set_id, "weapon_classes": s.get("ptWeaponClasses", [])}
			for i in best_at:      # (the classes in the order asked)
				if (found.weapon_classes as Array).has(float(weapon_classes[i])) or (found.weapon_classes as Array).has(int(weapon_classes[i])):
					best = found
					best_at = i
					break
			if first.is_empty() or (_of_form(first) and not _of_form(found)):
				first = found
	return best if not best.is_empty() else first


# Whether a set is that of a druid's form (hero_form.gd CLASSES): a human has its clip only where no other has one.
static func _of_form(found: Dictionary) -> bool:
	return (found.weapon_classes as Array).any(func(x): return int(x) in [23, 24])


# The classes an anim set may name (ptWeaponClasses) for what is in the two hands, the best first: the reading of
# core/src/game/actor.cpp wardrobe_pose (docs/10 "The pair's class").
static func hand_classes(main: int, off: int) -> Array:
	if main == 0 and off == 0:
		return [0]
	var shield := off in [14, 15, 16]
	if main == 0:
		return [16, 14, 15] if shield else [25]
	if off == 0:
		return [main]
	if shield:
		return [14 if off == 16 else off, 28, 14, 15, main]
	if off in [31, 32]:
		return [30 if main == 2 else 27 if main == 8 else 26, 26, 30, 27, main]
	return [9, 29, main]


# The clips by key (AnimKey_Run ...) of the actor's sets made for these classes, the best class first; those with none are not in it.
func held_clips(actor: int, keys: Array, weapon_classes: Array, female: bool) -> Dictionary:
	var out := {}
	for wc in weapon_classes:
		for set_id in anim_sets(actor):
			var s := _rec(set_id)
			var classes: Array = s.get("ptWeaponClasses", [])
			if int(s.get("eActorMountType", -1)) != -1 or not (classes.has(float(wc)) or classes.has(int(wc))):
				continue
			for e in s.get("ptPowerEntryList", []):
				if not (e is Dictionary):
					continue
				var key := String(storage.sno_info(_sno(e.get("snoPower"))).get("name", ""))
				if not keys.has(key) or out.has(key):
					continue
				var anim := _sno(e.get("snoFemaleOverrideAnim")) if female else -1
				if anim <= 0:
					anim = _sno(e.get("snoAnim"))
				if anim > 0:
					out[key] = anim
	return out


# When a clip's blow lands and when its actor is free again, from the animation's own marks:
#   ptPermutations[p].arContactFrames[0].nFrameNumber / flFrameRate   the hit (frame 9 of the
#       barbarian's and the paladin's swing, 7 of every other class's, 10 of the warg's bite; -1
#       on clips with no blow, e.g. a hit reaction)
#   ptPermutations[p].arInterruptFrames[0] / flFrameRate              "recover": the first frame
#       another action may cut in (14 the barbarian's, 45 the warg's). HYPOTHESIS: its meaning is read from
#       the numbers alone, not confirmed; the last entry repeats the contact frame.
#   ptPermutations[p].arInterruptFrames[4] / flFrameRate              "cancel": the frame an evade may cut in. HYPOTHESIS:
#       of all powers read the evade alone has ePowerCancelCapability 5, and this fifth entry is the last contact frame
#       on most blows (44 of 60 read), so a blow is broken off once it has landed.
#   ptPermutations[p].arContactFrames[]    "hits": all of them, in order (four places, -1 the empty ones)
#   nKeyframeCount, snoEffectGroup (the swing's trail), bAlternatesAnims (the record has one
#       permutation per hand and takes them in turn).
# Times are in seconds of the clip at its own speed; -1.0 where the clip has no such mark.
func clip_timing(anim: int, permutation := 0) -> Dictionary:
	var key := "%d:%d" % [anim, permutation]
	if _timings.has(key):
		return _timings[key]
	var out := {"anim": anim, "hit_at": -1.0, "recover": -1.0, "cancel": -1.0, "hits": [], "length": 0.0, "fps": 0.0, "effect": -1, "permutations": 0, "alternates": false}
	var r := _rec(anim)
	var perms: Array = r.get("ptPermutations", [])
	out.permutations = perms.size()
	out.alternates = int(r.get("bAlternatesAnims", 0)) != 0
	if permutation >= 0 and permutation < perms.size() and perms[permutation] is Dictionary:
		var p: Dictionary = perms[permutation]
		var fps := float(p.get("flFrameRate", 0.0))
		out.fps = fps
		if fps > 0.0:
			out.length = maxf(0.0, float(p.get("nKeyframeCount", 1)) - 1.0) / fps
			var cf: Array = p.get("arContactFrames", [])
			if not cf.is_empty() and cf[0] is Dictionary and int(cf[0].get("nFrameNumber", -1)) >= 0:
				out.hit_at = float(cf[0].nFrameNumber) / fps
			for frame in cf:
				if frame is Dictionary and int(frame.get("nFrameNumber", -1)) >= 0:
					(out.hits as Array).append(float(frame.nFrameNumber) / fps)
			var inf: Array = p.get("arInterruptFrames", [])
			if not inf.is_empty() and int(inf[0]) >= 0:
				out.recover = float(inf[0]) / fps
			if inf.size() > 4 and int(inf[4]) >= 0:
				out.cancel = float(inf[4]) / fps
		out.effect = _sno(p.get("snoEffectGroup"))
	_timings[key] = out
	return out


# clip_timing of a power's clip over all its phases (clip_phases.gd): times count from the beginning of the first, a loop's
# contact frames from its first round. With "steps" [{"permutation", "loop", "at", "seconds", "effect"}], [] when the clip is one.
func phased_timing(p: Dictionary, anim: int, from := 0, holds := Callable()) -> Dictionary:
	var whole := clip_timing(anim)
	var perms: Array = _rec(anim).get("ptPermutations", [])
	var steps: Array = ClipPhases.chain(p, perms, range(perms.size()).map(func(i): return clip_timing(anim, i).length), Rules.num("fight.phase_loop", 2.0), holds, from) \
		if not (p.get("arPhases", []) as Array).is_empty() and Rules.flag("fight.clip_phases", true) else []
	if steps.is_empty() or (steps.size() == 1 and int(steps[0].permutation) == 0 and not steps[0].loop):
		return whole.merged({"steps": []})
	var out := whole.merged({"steps": steps, "hits": [], "hit_at": -1.0, "recover": -1.0, "length": 0.0}, true)
	for s in steps:
		var t := clip_timing(anim, int(s.permutation))
		s["at"] = out.length
		s["effect"] = t.effect
		for h in t.hits:
			if float(h) <= float(s.seconds):
				(out.hits as Array).append(float(out.length) + float(h))
		out.recover = float(out.length) + float(t.recover) if float(t.recover) > 0.0 and not s.loop and float(t.recover) <= float(s.seconds) else -1.0      # (the last one's)
		out.length += float(s.seconds)
	if not (out.hits as Array).is_empty():
		out.hit_at = out.hits[0]
	return out


# The clip's name on the actor in the n-th of its phases: "attack_cast0", "attack_cast0_1_loop", "attack_cast0_2".
static func step_slot(slot: String, steps: Array, n: int) -> String:
	return slot if steps.is_empty() else slot + ("_%d" % n if n > 0 else "") + ("_loop" if steps[n].loop else "")


# How one that is called or raised comes in: {"key", "anim", "shows"}; {} when his sets (`animations`: key -> clip) have no
# clip for it. HYPOTHESIS: "Resurrect" is a raised one's rising, "Summoned_..." a called one's coming (a spawner names its own in
# snoPowerSummoned; no record says which a monster's call uses). OURS: the order they are looked for in (fight.enter_keys).
const KEY_RAISED := "Resurrect"
func entrance(actor: int, animations: Dictionary, raised: bool) -> Dictionary:
	for k in [KEY_RAISED] if raised else Array(Rules.text("fight.enter_keys", "Summoned_Special, Summoned_Animating_Magical, Summoned_Animating_Ground, Summoned_Animating_FadeIdle").split(",")):
		var key := String(k).strip_edges()
		if int(animations.get(key, -1)) > 0:
			var t := clip_timing(int(animations[key]))
			var p := _rec(_key_power(actor, key))
			return {"key": key, "anim": int(animations[key]), "shows": MonsterCasts.shows_of(p, [{"at": 0.0, "seconds": t.length, "effect": t.effect}], float(t.length))}
	return {}


# What an effect group puts into the world: the objects of its TriggerEventSpawnObject events
# (ptEffects[].tMsgTriggeredEvents.ptTriggerEvent[].snoname, with flScale). Each as
# {sno, group, name, scale}; group 27 is a particle (scenes.gd spawn_particle plays it). The
# basic attacks' impacts name group-17 objects (barb_light_forward_melee): not played yet.
func effect_objects(effect_group: int) -> Array:
	var out := []
	for fx in _rec(effect_group).get("ptEffects", []):
		if not (fx is Dictionary):
			continue
		for ev in fx.get("tMsgTriggeredEvents", {}).get("ptTriggerEvent", []):
			if ev is Dictionary and String(ev.get("__type", "")) == "TriggerEventSpawnObject" and ev.get("snoname") is Dictionary:
				out.append({"sno": _sno(ev.snoname), "group": int(ev.snoname.get("group", -1)), "name": String(ev.snoname.get("name", "")), "scale": float(ev.get("flScale", 1.0))})
	return out


# The hero's basic attack, whole: stats.gd basic_attack (the class's power: share of the
# weapon's damage, reach, kind of damage, impact) with its clip (power_clip, for the weapon
# classes held and the actor's sex) and the clip's marks (clip_timing) under
#   "anim", "hit_at", "recover", "clip_length", "swing_effect", "alternates", "permutations",
#   "impact_objects" (effect_objects of the impact effect group), "phased" (hero_moves.gd clips: those of its phases).
# {} when the actor is no player class.
func hero_attack(actor: int, weapon_classes := []) -> Dictionary:
	return _with_clip(actor, stats.basic_attack(actor), weapon_classes)


# The same for any power of the class (a skill of its kit, stats.skills): stats.power_use at the
# skill's rank (0: the hero's own, stats.gd rank_of), with the clip its name keys in the actor's anim sets. "anim" is -1 for a power
# the sets held have no clip for (another weapon's).
func hero_skill(actor: int, power: int, rank := 0, weapon_classes := []) -> Dictionary:
	var use := _with_clip(actor, stats.power_use(actor, power, rank), weapon_classes)
	if use.is_empty():
		return use
	if not (use.get("recasts", []) as Array).is_empty():
		if int(use.anim) <= 0:
			_first_of(actor, use, weapon_classes)
		use["then"] = (use.recasts as Array).map(func(r):
			var one := _with_clip(actor, stats.power_use(actor, int(r.power), int(use.rank)), weapon_classes)
			if (one.get("lays", []) as Array).is_empty():
				one["lays"] = stats.laid_by_buffs(int(r.power), int(use.rank))
			one["reach"] = maxf(float(one.get("reach", 0.0)), float(use.reach))
			one["level"] = 0
			if int(one.get("anim", -1)) > 0 and (one.get("phased", {}) as Dictionary).is_empty() and storage.has_method("animation_clip"):
				one["clip"] = storage.animation_clip(int(one.anim), int(_looks[actor]))
			return one)
	for u in [use] + use.get("then", []):
		# OURS: a blow about him whose record gives no reach at all (tAttackRadius 0, no targeting) has that of his plain attack
		if float(u.get("reach", 0.0)) <= 0.0 and float(u.get("scalar", 0.0)) > 0.0:
			u.reach = float(stats.basic_attack(actor).get("reach", 1.0))
	for l in use.get("own", []):
		if l.what == "triggers":
			use["triggers"] = (l.powers as Array).map(func(pw): return _with_clip(actor, stats.power_use(actor, int(pw)), weapon_classes))
	return use


# The clip of a skill's first use where his sets have none under its own name but one under a power it depends on (Iron Maelstrom:
# ..._Attack_1). HYPOTHESIS: the one that is none of its further uses and has the same share of the weapon.
func _first_of(actor: int, use: Dictionary, weapon_classes: Array) -> void:
	for pw in Depends.powers_of(storage, int(use.power)):
		if (use.recasts as Array).any(func(r): return int(r.power) == int(pw)) or power_clip(actor, int(pw), weapon_classes).is_empty():
			continue
		var one := _with_clip(actor, stats.power_use(actor, int(pw), int(use.rank)), weapon_classes)
		if not one.is_empty() and is_equal_approx(float(one.scalar), float(use.scalar)):
			for k in ["anim", "anim_set", "weapon_classes", "hit_at", "recover", "cancel", "clip_length", "swing_effect", "cast_shows", "alternates", "permutations", "phased", "impact", "hit", "impact_objects"]:
				if one.has(k):
					use[k] = one[k]
			return


# Why the bar cannot use a skill (hero_skill), "" when it can. One that does no damage needs no share of the weapon's, and one
# that gives the hero something without having a clip is used without a swing (Rogue_Stealth).
static func unusable(use: Dictionary) -> String:
	if use.get("others_class", false):      # (snoClassRequirement)
		return "another class's"
	if use.is_empty():
		return "its record gives no use"
	var does: bool = use.get("harmless", false) and not ((use.get("own", []) as Array).is_empty() and (use.get("lays", []) as Array).is_empty() and (use.get("calls", []) as Array).is_empty() and (use.get("zones", []) as Array).is_empty())
	if int(use.get("anim", -1)) <= 0 and not does:
		return "no clip of it in the sets held"
	if float(use.get("scalar", 0.0)) <= 0.0 and not does and (use.get("move", {}) as Dictionary).is_empty() and (use.get("own", []) as Array).is_empty():
		return "no share of the weapon's damage"
	return ""


# The hero's evade as a clip for hero.gd: SwStorage.animation_clip of the class's own clip for it, with "use" (stats.gd
# evade, _with_clip). The clip has a permutation for each phase of the power: the plain 0 is the making ready alone,
# in which he stands; the one taken is of the phase the power begins with. {} when his sets have none.
func hero_evade(actor: int, appearance: int, weapon_classes := []) -> Dictionary:
	var use := _with_clip(actor, stats.evade(actor), weapon_classes)
	if use.is_empty() or int(use.anim) <= 0:
		return {}
	var at := 0
	var perms: Array = _rec(int(use.anim)).get("ptPermutations", [])
	for i in range(perms.size() - 1, -1, -1):
		if int(perms[i].get("tPhaseName", -1)) == int(use.phase):
			at = i
	var t := clip_timing(int(use.anim), at)
	use.merge({"recover": t.recover, "cancel": t.cancel, "clip_length": t.length, "permutation": at}, true)
	var clip: Dictionary = storage.animation_clip(int(use.anim), appearance, at)
	if clip.is_empty():
		return {}
	clip["use"] = use
	return clip


# The effects of a clip's permutation in a skill's other look.
func _remapped(anim: int, permutation: int, look: int, plain: int) -> int:
	var perms: Array = _rec(anim).get("ptPermutations", []) if look > 0 and anim > 0 else []
	return SkillRemaps.group((perms[permutation] as Dictionary).get("arEffectGroupOverridesByVisualRemap"), look, "snoEffectGroup", plain) if permutation < perms.size() else plain


var _looks := {}      # actor -> his appearance, for the clips of his skills' phases
func _with_clip(actor: int, b: Dictionary, weapon_classes: Array) -> Dictionary:
	if b.is_empty():
		return b
	var c := power_clip(actor, int(b.power), weapon_classes, bool(b.get("female", false)))
	b["anim"] = int(c.get("anim", -1))
	b["anim_set"] = int(c.get("set", -1))
	b["weapon_classes"] = c.get("weapon_classes", [])
	var t := clip_timing(int(b.anim))
	b["hit_at"] = t.hit_at
	b["recover"] = t.recover
	b["cancel"] = t.cancel
	b["clip_length"] = t.length
	b["swing_effect"] = t.effect
	var look := int(b.get("remap", -1))      # the skill made another element by its upgrades (skill_remaps.gd)
	b["swing_effect"] = _remapped(int(b.anim), 0, look, t.effect)
	b["cast_shows"] = MonsterCasts.shows_of(_rec(int(b.power)), [], float(t.length), int(b.get("cast", -1)) if look > 0 else -1)      # (arCastingEffectOverrides, of things worn, are not read)
	b["auto_effect"] = SkillRemaps.group(_rec(int(b.power)).get("arCastingEffectOverridesByVisualRemap"), look, "snoAutoCastingEffectGroup", _sno(_rec(int(b.power)).get("snoAutoCastingEffectGroup")))      # HYPOTHESIS: seen when it is cast by itself, in place of the clip (hero_guard.gd)
	b["auto_seconds"] = float(_rec(int(b.power)).get("flCastingEffectGroupDuration", 0.0))
	b["alternates"] = t.alternates
	b["permutations"] = t.permutations
	b["impact_objects"] = effect_objects(int(b.get("impact", -1)))
	if int(b.anim) > 0 and not b.has("evade") and storage.has_method("animation_clip"):
		if not _looks.has(actor):
			_looks[actor] = int((storage.actor_animations(actor) as Dictionary).get("appearance", -1))
		b["phased"] = HeroMoves.clips(self, _rec(int(b.power)), int(b.anim), actor, int(_looks[actor]), not (b.get("move", {}) as Dictionary).is_empty())
		for i in ((b.phased as Dictionary).get("clips", {}) if look > 0 else {}):
			b.phased.clips[i].effect = _remapped(int(b.anim), int(i), look, int(b.phased.clips[i].effect))
	return b


# A power's number given as text (stats.gd formula_value: a number, "SF_n", another power's formula).
func _value(p: Dictionary, text: String):
	return stats.formula_value(p, text)


# The keys every monster's anim sets use for what is done to it (powers of the game, the same
# SNOs in the warg's set and the skeleton's): the hit reaction from the front and, where the set
# has them, from the other sides; the death is stats.gd death_key.
const Rules = preload("res://viewer/rules.gd")
const Records = preload("res://viewer/records.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const Thrown = preload("res://viewer/thrown.gd")
const KEY_HIT := "GetHit"
const KEY_FLINCH := "AnimKey_Flinch_Forward"      # (its Back, Left and Right are not used yet)
const Flinch = preload("res://viewer/flinch_modifier.gd")
const Townsfolk = preload("res://viewer/townsfolk.gd")
const KEY_HIT_SIDES := {"back": "GetHit_Back", "left": "GetHit_Left", "right": "GetHit_Right"}
const KEY_RUN := "AnimKey_Run"
const KEY_READY := "AnimKey_Neutral_Combat"     # how a person stands in a fight, his weapon in his hands
const KEY_STUNNED := "AnimKey_Stunned"
const KEY_KNOCKDOWN := "CrowdControl_Knockdown"   # a body thrown down (a player's: 0.67 s)

# How long what is left of an actor lies and how long it fades: ActorDefinition
# flFadeCorpseTimeUntilFade and flFadeCorpseTime (10 s and 2 s on the barrel and the snow pile,
# as on the warg). {corpse_stay, corpse_fade}; reads the record: for the worker.
func corpse_times(actor: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	if not (r is Dictionary):
		return {}
	return {"corpse_stay": float(r.get("flFadeCorpseTimeUntilFade", 0.0)), "corpse_fade": float(r.get("flFadeCorpseTime", 0.0)), "gives": gives(r)}


# Whether an actor's record names a treasure class (group 52, held by the server alone): a monster's ptMonsterData[0], a
# container's ptGizmoData[0] (BreakableContainerGizmoData). HYPOTHESIS: one that names none leaves nothing (the weak wall
# 976098, the barricade 1005874, the growth 1185647; the skeleton names 73701 and 127184).
static func gives(record: Dictionary) -> bool:
	for part in ["ptMonsterData", "ptGizmoData"]:
		var list = record.get(part)
		var d = list[0] if list is Array and not (list as Array).is_empty() else null
		if d is Dictionary and (int(d.get("bForceLootDropOnDeath", 0)) != 0 or ["snoTreasureClass", "snoTreasureClassElite", "snoTreasureClassSuperElite"].any(func(k): return _sno(d.get(k)) > 0)):
			return true
	return false


# What an effect group does to the body of the one that dies, with the groups it adds
# (TriggerEventAddEffectGroup.snoEffectGroup, to any depth: the warg's death_physical_default
# clip names werewolf_warg_death_physical_default, which adds actor_death_physical_default,
# where the ragdoll event is). From EffectGroupDefinition.ptEffects[].tMsgTriggeredEvents
# .ptTriggerEvent[]:
#   TriggerEventEnableRagdoll   "ragdoll" true, "velocity" tRagdollParams.flRagdollVelocityFactor,
#                               "delay" its tConditions.tDelay (0 on all read)
#   TriggerEventChangeLook      "look": tLookLink.dwLookHash (the szLookName of a look)
#   TriggerEventDisableConstraint  "loose": the tConstraintLink.dwHash of each joint let go (a
#                               frozen or a torn body falls apart)
#   TriggerEventFade            "fade": tDuration, "fade_delay": its tConditions.tDelay (the
#                               barrel's group death_ragdoll_lookswitch_AtoB: after 5 s, over 2 s,
#                               fFadeOwner 1: what is left of the actor itself fades)
# An effect that lists topologies (ptEffects[].arTopology, not empty) counts only for an actor
# of one of them (ActorDefinition.eTopology: the warg's 11; the group
# global_death_physical_default_look_picker gives each topology its look this way); with
# `topology` below 0 every effect counts. HYPOTHESIS: that arTopology is matched against the
# actor's eTopology (the names and the values agree on the records read).
# Cached by group and topology. Reads records: for the worker.
var _fx := {}
func death_effects(group: int, depth := 0, topology := -1) -> Dictionary:
	if group <= 0:
		return {}
	var fx_key := "%d:%d" % [group, topology]
	if _fx.has(fx_key):
		return _fx[fx_key]
	var out := {"ragdoll": false, "velocity": 1.0, "delay": 0.0, "look": -1, "loose": {}, "fade": 0.0, "fade_delay": 0.0}
	_fx[fx_key] = out
	var fx := _rec(group)
	for ef in (fx.get("ptEffects", []) if fx.get("ptEffects") is Array else []):
		if topology >= 0 and ef is Dictionary and ef.get("arTopology") is Array and not (ef.arTopology as Array).is_empty():
			var mine := false
			for tp in ef.arTopology:
				mine = mine or int(tp) == topology
			if not mine:
				continue
		var events = ef.get("tMsgTriggeredEvents", {}).get("ptTriggerEvent", []) if ef is Dictionary and ef.get("tMsgTriggeredEvents") is Dictionary else []
		_body_events(out, events, depth, topology)
	return out


# What an actor's own record does to its body as it is made (ptMsgTriggeredEvents of message 1000), as death_effects gives it:
# the vines thrown off a wall fade, the pieces of a rack fall by physics.
func made_effects(actor: int) -> Dictionary:
	var out := {"ragdoll": false, "velocity": 1.0, "delay": 0.0, "look": -1, "loose": {}, "fade": 0.0, "fade_delay": 0.0}
	for m in _rec(actor).get("ptMsgTriggeredEvents", []):
		if m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_MADE:
			_body_events(out, m.get("ptTriggerEvent", []), 0, topology_of(actor))
	return out


func _body_events(out: Dictionary, events, depth: int, topology: int) -> void:
	for t in (events if events is Array else []):
		if not (t is Dictionary):
			continue
		var cond: Dictionary = t.tConditions if t.get("tConditions") is Dictionary else {}
		if int(cond.get("bMute", 0)) != 0:
			continue
		match String(t.get("__type", "")):
			"TriggerEventEnableRagdoll":
				out.ragdoll = true
				if t.get("tConditions") is Dictionary and not (t.tConditions.get("tDelay") is Dictionary):
					out.delay = float(t.tConditions.get("tDelay", 0.0))
				if t.get("tRagdollParams") is Dictionary:
					out.velocity = float(t.tRagdollParams.get("flRagdollVelocityFactor", 1.0))
					out["momentum"] = float(t.tRagdollParams.get("flRagdollMomentumFactor", 1.0))
					out["actor_momentum"] = float(t.tRagdollParams.get("flRagdollActorMomentumFactor", 1.0))
			"TriggerEventChangeLook":
				if int(out.look) < 0 and t.get("tLookLink") is Dictionary:
					out.look = int(t.tLookLink.get("dwLookHash", -1))
			"TriggerEventDisableConstraint":
				if t.get("tConstraintLink") is Dictionary:
					_joint_goes(out.loose, int(t.tConstraintLink.get("dwHash", 0)), float(cond.get("flChance", 1.0)))
			"TriggerEventFade":
				out.fade = float(t.get("tDuration", 0.0)) if not (t.get("tDuration") is Dictionary) else 0.0
				if t.get("tConditions") is Dictionary and not (t.tConditions.get("tDelay") is Dictionary):
					out.fade_delay = float(t.tConditions.get("tDelay", 0.0))
			"TriggerEventAddEffectGroup":
				if depth < 6:
					var more := death_effects(_sno(t.get("snoEffectGroup")), depth + 1, topology)
					if more.get("ragdoll", false) and not out.ragdoll:
						out.ragdoll = true
						for k in ["velocity", "momentum", "actor_momentum"]:
							out[k] = more.get(k, 1.0)
						out.delay = more.delay
					if int(out.look) < 0:
						out.look = int(more.get("look", -1))
					for h in more.get("loose", {}):
						_joint_goes(out.loose, h, float(more.loose[h]) * float(cond.get("flChance", 1.0)))
					if float(out.fade) <= 0.0:
						out.fade = float(more.get("fade", 0.0))
						out.fade_delay = float(more.get("fade_delay", 0.0))


# One more event that lets the joint of that hash go, with its own chance beside those of the others.
static func _joint_goes(loose: Dictionary, joint: int, chance: float) -> void:
	loose[joint] = 1.0 - (1.0 - float(loose.get(joint, 0.0))) * (1.0 - clampf(chance, 0.0, 1.0))


# The actor's topology (ActorDefinition.eTopology); -1 when its record has none. Reads the
# record: for the worker.
func topology_of(actor: int) -> int:
	var r := _rec(actor)
	return int(r.get("eTopology", -1)) if r.has("eTopology") else -1


# The effects of a death clip: death_effects of the effect group of the clip's first
# permutation that names one (AnimationDefinition.ptPermutations[].snoEffectGroup).
func clip_death_effects(anim: int, topology := -1) -> Dictionary:
	var clip := _rec(anim)
	for perm in (clip.get("ptPermutations", []) if clip.get("ptPermutations") is Array else []):
		if perm is Dictionary and _sno(perm.get("snoEffectGroup")) > 0:
			return death_effects(_sno(perm.get("snoEffectGroup")), 0, topology)
	return {}


# The deaths an actor has clips for, by the kind of damage of the blow that kills it:
# eDamageType -> {"key", "anim", "fx" (clip_death_effects), "thrown" (thrown.gd of_clip)}, for each of stats.gd DEATH_KEYS its
# anim sets (`animations`: key -> clip SNO) have, and under -1 the plain one (stats.death_key
# of kind 0: the physical death, else "Death"). A kind with no clip of its own is not listed:
# the plain one stands for it. Reads records: for the worker.
# Not done: the overkill deaths (the "death_gib_...", "..._cutInHalf_...", "..._decapitate_..."
# keys: which blow asks for them is not in the records read) and the "_muscle" / "_skeleton" forms.
#
# A death may hold no ragdoll event and leave the body on its feet: the spider host's "Death" (202377) ends 2.3 m tall. Of
# 515 monsters 26 have such a clip with a contact frame (ptPermutations[].arContactFrames[0], 35 of the host's 45) and a body
# fall sound in their own record (message 25, by the speed of the blow on the ground); the clips called "_noRagdoll" have no such frame.
# HYPOTHESIS: physics takes the body at that frame. "falls": the seconds until then (ragdoll.gd stands_after: only one that stands).
func deaths(animations: Dictionary, topology := -1, actor := -1) -> Dictionary:
	var out := deaths_listed(animations, topology)
	if actor > 0 and _rec(actor).get("ptMsgTriggeredEvents") is Array \
			and (_rec(actor).ptMsgTriggeredEvents as Array).any(func(m): return m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_STRUCK_GROUND):
		for kind in out:
			var at := contact_at(int(out[kind].anim))
			if at >= 0.0 and not (out[kind].fx as Dictionary).get("ragdoll", false):
				out[kind].fx = (out[kind].fx as Dictionary).merged({"falls": at})
	return out


const MSG_STRUCK_GROUND := 25      # a body of the actor's physics meets something (its tImpactVelocityRange)

# The seconds to a clip's first contact frame, -1 when it has none. Reads the record: for the worker.
func contact_at(anim: int) -> float:
	for perm in (_rec(anim).get("ptPermutations", []) if _rec(anim).get("ptPermutations") is Array else []):
		var list = perm.get("arContactFrames") if perm is Dictionary else null
		if list is Array and not (list as Array).is_empty() and int(list[0].get("nFrameNumber", -1)) >= 0:
			return int(list[0].nFrameNumber) / maxf(float(perm.get("flFrameRate", 30.0)), 1.0)
		break
	return -1.0


func deaths_listed(animations: Dictionary, topology := -1) -> Dictionary:
	var out := {}
	var plain := Stats.death_key(animations, 0)
	if plain != "":
		out[-1] = {"key": plain, "anim": int(animations[plain]), "fx": clip_death_effects(int(animations[plain]), topology), "thrown": Thrown.of_clip(self, int(animations[plain]), topology)}
	for i in Stats.DEATH_KEYS.size():
		var k: String = Stats.DEATH_KEYS[i]
		if animations.has(k) and k != plain:
			out[i] = {"key": k, "anim": int(animations[k]), "fx": clip_death_effects(int(animations[k]), topology), "thrown": Thrown.of_clip(self, int(animations[k]), topology)}
	return out


# The look a thing changes to as it breaks (a barrel: whole in the look the scene places, its
# skinned pieces in another): the TriggerEventChangeLook of its death clip's effects
# (death_effects; the barrel's and the snow pile's death clips both name
# death_ragdoll_lookswitch_AtoB: a change to look 98, the second of their looks), whose
# dwLookHash is the szLookName of one of the appearance's ptAppearanceLooks. The look's index
# (SwStorage.model_glb's); -1 when the death changes no look or the look is not the
# appearance's. Reads records: for the worker.
func break_look(actor: int, appearance: int) -> int:
	var want := -1
	var keys: Array = Array(Stats.DEATH_KEYS) + ["Death"]
	for set_id in anim_sets(actor):
		for e in _rec(set_id).get("ptPowerEntryList", []):
			if want >= 0 or not (e is Dictionary) or not (e.get("snoPower") is Dictionary) or not keys.has(String(e.snoPower.get("name", ""))):
				continue
			want = int(clip_death_effects(_sno(e.get("snoAnim")), topology_of(actor)).get("look", -1))
	return look_index(appearance, want)


# How a thing goes to pieces by and by (ptMonsterData.fConvertsDamageToDamageStates with unk_6bce993, MonsterDamageStateThresholds):
# [{"share": the share of its life under which the stage comes (unk_e714dff), "group": the effect group it plays (snoEffect),
# "look": index of the look that group changes it to (-1: none), "thrown": what it puts out}], the first to come first.
# [] for one that has none. Those with a share of 0 (an egg) come with its death. Reads records: for the worker.
func stages(actor: int, appearance: int) -> Array:
	var out := []
	var md = _rec(actor).get("ptMonsterData")
	var d = md[0] if md is Array and not md.is_empty() else null
	if not (d is Dictionary) or int(d.get("fConvertsDamageToDamageStates", 0)) == 0 or not (d.get("unk_6bce993") is Array):
		return out
	for s in d.unk_6bce993:
		if not (s is Dictionary) or float(s.get("unk_e714dff", 0.0)) <= 0.0 or _sno(s.get("snoEffect")) <= 0:
			continue
		var group := _sno(s.snoEffect)
		out.append({"share": float(s.unk_e714dff), "group": group, "look": look_index(appearance, int(death_effects(group, 0, topology_of(actor)).get("look", -1))),
			"thrown": load("res://viewer/thrown.gd").of_group(self, group, topology_of(actor))})
	out.sort_custom(func(a, b): return a.share > b.share)
	return out


# The index of the appearance's look named `want` (AppearanceDefinition.ptAppearanceLooks[]
# .szLookName, the hash a TriggerEventChangeLook carries); -1 when it has none. Reads the
# record: for the worker.
func look_index(appearance: int, want: int) -> int:
	if want < 0:
		return -1
	var ap = JSON.parse_string(storage.record_json(appearance)) if appearance > 0 else null
	if not (ap is Dictionary) or not (ap.get("ptAppearanceLooks") is Array):
		return -1
	for i in (ap.ptAppearanceLooks as Array).size():
		var lk = ap.ptAppearanceLooks[i]
		if lk is Dictionary and int(lk.get("szLookName", -1)) == want:
			return i
	return -1


# A monster's fighting data, by actor (cached). {} for an actor with no ptMonsterData or a person
# (fIsNPC). Fields:
#   "attacks"  its damaging powers, in the order of its anim sets: every ptPowerEntryList entry
#              whose power has a payload with a damage share (tDamage.tHitpointScalar not 0) and
#              bCastTargetEnemies. Each {power, name, scalar, reach (tAttackRadius), start
#              (tMovementPowerData.tPowerStartDistance: where it begins the move in), damage_type,
#              anim, hit_at, recover, clip_length, impact}.
#              Each also "cooldown" (the power's tCooldownTime, s; 0: none) and "slot" (the
#              name of its clip on the actor: "attack" the first, "attack1", "attack2"... the rest).
#              Each also "later": its power's further damaging payloads (_later_payloads).
#   "casts"    its powers that are no blows (monster_casts.gd read): each with the clip's marks as an attack, "cast" (what it
#              does) and "slot" ("attack_cast0"...); "summons": whom it calls (monster_casts.gd summons_of).
#   "ways"     how it turns, runs, backs off, goes round, taunts (monster_ways.gd read).
#   "stagger"  how it is staggered, {} for one who cannot be (stagger.gd read).
#   "attack"   the first of them: the plain bite or blow on the warg (Warg_Attack) and the
#              skeleton (skeleton_melee_attack). Which one a monster uses: _pick_attack.
#   "walk", "run", "sprint"  m/s, the archetype of its family (MonsterFamilyDefinition.arArchetypes
#              whose szArchetypeName is ptMonsterData.szArchetype): the warg's 2, 5, 7.
#   "corpse_stay", "corpse_fade"  ActorDefinition.flFadeCorpseTimeUntilFade / flFadeCorpseTime:
#              the body lies 10 s, then fades over 2 s (the warg's and the skeleton's).
#   "jitter"   ptCombatData[0].arJitterJoints[0]: the shake of a joint when hit {strength, speed,
#              duration, blend_out} (the warg's 0.1, 5, 0.4 s, 0.15 s); {} when it has none.
#   "damage_scalar"  ptMonsterData.flDamageScalarOverride, read and not applied (stats.gd).
#   "rarity"   ptMonsterData.eOverriddenMonsterRarity, the rank the record fixes (4 on the
#              prologue's miniboss; -1, "not fixed", on a warg, a skeleton: 0 here, a common
#              monster). A kill carries it (the scene actor's "rarity") for items.gd drop().
#              A spawner may give another (eSpawnMonsterRarity).
#   "traits"   the special traits its record fixes or forbids (monster_traits.gd of_record); "trait_clip" the clip of their casts.
#   "immune"   ptMonsterData.dwCCImmunityFlags: the bits of the controls that do not take hold of it (8175 on the
#              prologue's miniboss: all but taunt and fear; 0 on a warg)
#   "family"   snoMonsterFamily (a quest's kill callback may ask for the family).
#   "gives"    whether it names a treasure class (gives()): a kill carries it for loot.gd.
# `ally`: read the same of one who is no foe (a person who goes with the hero: followers.gd); kept apart, for whom
# monster() is empty is no foe to all who ask.
var _allies := {}
func monster(actor: int, ally := false) -> Dictionary:
	var kept: Dictionary = _allies if ally else _monsters
	if kept.has(actor):
		return kept[actor]
	var had = _known_of(actor) if not ally else null
	if had != null:
		_monsters[actor] = had.monster
		return had.monster
	var out := {}
	if not Stats.may_read():
		return out      # asked again once the worker has read it (meet_waiting)
	var r = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	if actor > 0 and not (r is Dictionary):
		return out   # not read this time: asked again, not kept as "no monster"
	var md = r.get("ptMonsterData") if r is Dictionary else null
	if md is Array and not md.is_empty() and (ally or Stats.is_foe(r) or Stats.turned.has(actor)):
		var m: Dictionary = md[0]
		out = {"actor": actor, "attacks": [], "attack": {}, "casts": [], "ways": {}, "stagger": {}, "summons": MonsterCasts.summons_of(m), "walk": 0.0, "run": 0.0, "sprint": 0.0,
			"corpse_stay": float(r.get("flFadeCorpseTimeUntilFade", 0.0)), "corpse_fade": float(r.get("flFadeCorpseTime", 0.0)),
			"rarity": maxi(0, int(m.get("eOverriddenMonsterRarity", -1))), "immune": int(m.get("dwCCImmunityFlags", 0)), "jitter": {}, "damage_scalar": float(m.get("flDamageScalarOverride", 0.0)), "family": _sno(m.get("snoMonsterFamily")), "archetype": int(m.get("szArchetype", 0)), "gives": gives(r)}
		out["retreats"] = int(m.get("bDoesRetreat", 1)) != 0
		out["world_boss"] = int(m.get("bIsWorldBoss", 0)) != 0
		out["loot_sure"] = int(m.get("bForceLootDropOnDeath", 0)) != 0      # (23 of them: the treasure goblins)
		out["camera"] = BossCamera.of(m, Stats.RANK_BOSS, _rec)
		out["traits"] = MonsterTraits.of_record(self, m) if not ally else {}
		var fam := _rec(int(out.family))
		var arch := {}
		for a in fam.get("arArchetypes", []):
			if a is Dictionary and int(a.get("szArchetypeName", -1)) == int(m.get("szArchetype", -2)):
				arch = a
				out.walk = float(a.get("flSpeedWalking", 0.0))
				out.run = float(a.get("flSpeedRunning", 0.0))
				out.sprint = float(a.get("flSpeedSprinting", 0.0))
				break
		var cd = r.get("ptCombatData")
		if cd is Array and not cd.is_empty() and cd[0] is Dictionary:
			var jj: Array = cd[0].get("arJitterJoints", [])
			if not jj.is_empty() and jj[0] is Dictionary:
				out.jitter = {"strength": float(jj[0].get("flJitterStrength", 0.0)), "speed": float(jj[0].get("flJitterSpeed", 0.0)),
					"duration": float(jj[0].get("flDuration", 0.0)), "blend_out": float(jj[0].get("flBlendOutTime", 0.0))}
		_sets[actor] = []
		for s in r.get("arAnimSets", []):
			if _sno(s) > 0:
				(_sets[actor] as Array).append(_sno(s))
		if not ally:
			out.stagger = Stagger.read(self, actor, m)
		var by_ai := {}      # what its AI names, asked for once a power's name is a story's (MonsterCasts.STORY)
		var seen := {}
		var clips_of := {}      # every power its sets have a clip for
		var called := _called_powers(actor, m)
		for set_id in _sets[actor]:
			for e in _rec(set_id).get("ptPowerEntryList", []):
				if not (e is Dictionary):
					continue
				var power := _sno(e.get("snoPower"))
				var anim := _sno(e.get("snoAnim"))
				if power <= 0 or anim <= 0 or seen.has(power):
					continue
				clips_of[power] = anim
				if not called.is_empty() and not called.has(power):
					continue
				seen[power] = true
				var p := _rec(power)
				var pl: Array = p.get("arPayloads", [])
				var name := String(e.snoPower.get("name", "")) if e.snoPower is Dictionary else ""
				if name == MonsterTraits.KEY:      # the clip its traits' casts have
					var tc := clip_timing(anim)
					out["trait_clip"] = {"anim": anim, "hit_at": tc.hit_at, "recover": tc.recover, "clip_length": tc.length}
					continue
				# the first payload that does damage: 42 powers' first one only marks the place (HarmonyBeast_Novas)
				var first := _first_blow(p)
				if not called.is_empty() and first < 0:      # its share is told by the skill that calls it
					var ct := clip_timing(anim)
					var far = _value(p, String(p.get("tAttackRadius", {}).get("formula", "")))
					(out.attacks as Array).append({"steps": [], "cooldown": 0.0, "slot": "attack" if (out.attacks as Array).is_empty() else "attack%d" % (out.attacks as Array).size(), "power": power, "name": name, "no_kind": false,
						"scalar": 0.0, "reach": float(far) if far != null else 0.0, "start": 0.0, "damage_type": int(p.get("eDamageType", 0)), "anim": anim, "hit_at": ct.hit_at, "recover": ct.recover,
						"lays": [], "later": [], "clip_length": ct.length, "impact": -1, "missile": Missiles.of_power(self, power, String(storage.sno_info(actor).get("name", "")), int(p.get("eDamageType", 0)))})
					continue
				if first < 0 or MonsterCasts.words(name).any(func(w): return w in MonsterCasts.WORDS.heal):
					if MonsterCasts.of_story(name) and by_ai.is_empty():
						by_ai = MonsterCasts.named_by_ai(storage, m.get("arAIBehaviors", []))
						by_ai[-1] = true
					var cast: Dictionary = {} if MonsterCasts.of_story(name) and not by_ai.has(power) else MonsterCasts.read(name, p, _cast_value.bind(p), out.summons, _payload_lays(p))
					if not cast.is_empty():
						var ct := phased_timing(p, anim) if not ally else clip_timing(anim)
						cast["controls"] = States.words_of(p, _cast_value.bind(p))
						cast.merge({"steps": ct.get("steps", []), "shows": MonsterCasts.shows_of(p, ct.get("steps", []) if not (ct.get("steps", []) as Array).is_empty() else [{"at": 0.0, "seconds": ct.length, "effect": ct.effect}], float(ct.length)),
							"power": power, "name": name, "set": String(storage.sno_info(int(set_id)).get("name", "")), "slot": MonsterCasts.SLOT + str((out.casts as Array).size()), "scalar": 0.0, "reach": INF, "anim": anim,
							"hit_at": ct.hit_at, "recover": ct.recover, "clip_length": ct.length, "damage_type": int(p.get("eDamageType", 0))})
						if float(cast.cooldown) <= 0.0:
							cast.cooldown = Rules.num("fight.cast_every", 15.0)
							cast["wait_after"] = true
						cast["keeps"] = MonsterWays.keeps_of(p)
						cast["firm"] = int(p.get("bCannotBeInterruptedDuring", 0)) != 0
						(out.casts as Array).append(cast)
						continue
				if first < 0 or int(p.get("bCastTargetEnemies", 0)) == 0:
					continue
				var share = _value(p, String(pl[first].get("tDamage", {}).get("tHitpointScalar", {}).get("formula", "")))
				# an execution of the story (LE_Ambush_Execute_NPC, 99 times a blow, in the ghosts' own set) is no blow of a
				# fight. OURS: from how many times on
				if share == null or float(share) <= 0.0 or float(share) >= Rules.num("fight.execution_from", 30.0):
					continue
				var reach = _value(p, String(p.get("tAttackRadius", {}).get("formula", "")))
				var start = _value(p, String(p.get("tMovementPowerData", {}).get("tPowerStartDistance", {}).get("formula", "")))
				var t := phased_timing(p, anim) if not ally else clip_timing(anim)      # (followers.gd plays one clip a blow)
				var cool = _value(p, String(p.get("tCooldownTime", {}).get("formula", "")))
				var nth := (out.attacks as Array).size()
				(out.attacks as Array).append({"steps": t.get("steps", []), "cooldown": float(cool) if cool != null else 0.0, "slot": "attack" if nth == 0 else "attack%d" % nth, "power": power, "name": name,
					"no_kind": int(p.get("eDamageType", 0)) < 0 and int(pl[first].get("eForcedDamageType", -1)) < 0,
					"scalar": float(share), "reach": float(reach) if reach != null else 0.0, "start": float(start) if start != null else 0.0,
					"damage_type": int(p.get("eDamageType", 0)), "anim": anim, "hit_at": t.hit_at, "recover": t.recover,
					"faces_within": MonsterWays.faces_within(p), "windows": MonsterWays.windows(p, float(t.get("fps", 0.0))), "firm": int(p.get("bCannotBeInterruptedDuring", 0)) != 0, "keeps": MonsterWays.keeps_of(p), "hero_only": int(p.get("bCastTargetPlayersOnly", 0)) != 0,
					"enraged": MonsterCasts.enrages(name), "lays": _attack_lays(p, first), "later": _later_payloads(p, first, t.hits), "clip_length": t.length, "impact": MonsterCasts.impact_of(pl[first]), "hit": HitLooks.of_payload(pl[first]), "controls": States.words_of(p, _cast_value.bind(p)),
					"sounds": PowerFields.sounds(p, pl[first]), "comes": MonsterWays.comes_of(self, p), "spread": PowerFields.spread(pl[first], func(text): return _value(p, text)),
					"shows": MonsterCasts.shows_of(p, t.steps if not (t.get("steps", []) as Array).is_empty() else [{"at": 0.0, "seconds": t.length, "effect": t.effect}], float(t.length)),
					"missile": Missiles.of_power(self, power, String(storage.sno_info(actor).get("name", "")), int(p.get("eDamageType", 0)))})
				if not ally and Rules.flag("fight.clip_chance", true):
					_other_clips(out.attacks[-1], p, anim)
		if not ally:
			out.ways = MonsterWays.read(self, m, arch, clips_of, MonsterCasts.words)
			out["props"] = PropUses.read(self, m, clips_of)
		var not_its_own := MonsterCasts.left_out(storage, actor, m.get("arAIBehaviors", []), out.attacks, out.casts)
		if not not_its_own.is_empty():
			out.casts = (out.casts as Array).filter(func(k): return not not_its_own.has(int(k.power)))
			for i in (out.casts as Array).size():
				out.casts[i].slot = MonsterCasts.SLOT + str(i)
		# a power without a kind of damage beside others that have one is a cure (knight_caster_heal), not a blow (HYPOTHESIS)
		var blows: Array = (out.attacks as Array).filter(func(at): return not at.no_kind)
		if not blows.is_empty():
			out.attacks = blows
		if not ally:
			out["phases"] = BossPhases.read(self, actor, m, clips_of, out)
		if not (out.attacks as Array).is_empty():
			out.attack = (out.attacks as Array).filter(func(at): return not at.get("turn", false))[0]      # (one is always left)
			if not ally:
				MonsterWays.find_rush(self, out, maxi(1, Rules.whole("fight.monster_attacks_most", 4)))
	kept[actor] = out
	return out


# The clips the record chooses between, by chance, by where the foe stands and how far (clip_phases.gd choices): "others" [[conditions, the
# same attack with the other clip]], in the order they are asked; an empty one: its plain clip.
func _other_clips(at: Dictionary, p: Dictionary, anim: int) -> void:
	var others := []
	var seen := {str(at.steps): {}}
	for d in ClipPhases.choices(p, func(text): return _value(p, text)):
		var t := phased_timing(p, anim, int(d[0]), ClipPhases.by_life(d[1]))
		if (t.steps as Array).is_empty():
			continue
		var key := str(t.steps)
		if not seen.has(key):
			seen[key] = at.merged({"slot": "%s_or%d" % [String(at.slot), seen.size()], "steps": t.steps, "hit_at": t.hit_at, "recover": t.recover, "clip_length": t.length,
				"shows": MonsterCasts.shows_of(p, t.steps, float(t.length))}, true)
		others.append([d[1], seen[key]])
	if seen.size() > 1:
		at["others"] = others


func _one_of(at: Dictionary, gap: float, off: float, life := 1.0) -> Dictionary:
	for o in at.get("others", []):
		if ClipPhases.holds_now(o[0], gap, off, _rng.randf, life):
			return o[1] if not (o[1] as Dictionary).is_empty() else at
	return at


# The powers one whom a skill calls strikes with (skill_calls.gd), {} for everyone else: of the skill's class (the first word of its name),
# at foes, those its AI names, else those its anim sets have. HYPOTHESIS: where some are named "attack", those alone; the wolf's dash and
# howl belong to the skill's use and its upgrades.
func _called_powers(actor: int, m: Dictionary) -> Dictionary:
	var skill := int(PowerLines.called(storage).get(actor, 0))
	if skill <= 0:
		return {}
	var word := String(storage.sno_info(skill).get("name", "")).get_slice("_", 0).to_lower() + "_"
	var has := {}
	for set_id in _sets[actor]:
		for e in _rec(set_id).get("ptPowerEntryList", []):
			if e is Dictionary and e.get("snoPower") is Dictionary and String(e.snoPower.get("name", "")).to_lower().begins_with(word) and int(_rec(_sno(e.snoPower)).get("bCastTargetEnemies", 0)) != 0:
				has[_sno(e.snoPower)] = String(e.snoPower.name).to_lower()
	var ai: Dictionary = MonsterCasts.named_by_ai(storage, m.get("arAIBehaviors", []))
	var out := {}
	for id in has:
		if ai.has(id):
			out[id] = has[id]
	if out.is_empty():
		out = has
	var named := {}
	for id in out:
		if String(out[id]).contains("attack"):
			named[id] = out[id]
	return named if not named.is_empty() else out


# A power's first payload with damage (tDamage.tHitpointScalar above 0); -1 when none has.
func _first_blow(p: Dictionary) -> int:
	var pl: Array = p.get("arPayloads", [])
	for i in pl.size():
		var v = _value(p, String(pl[i].get("tDamage", {}).get("tHitpointScalar", {}).get("formula", ""))) if pl[i] is Dictionary else null
		if v != null and float(v) > 0.0:
			return i
	return -1


# The damage of an attack after its first payload: [{after (s after the first), scalar, damage_type, lays}]. HYPOTHESIS: the
# damaging payloads land in the record's order on the clip's contact frames (Goatman_Brute_attk_1: two and two). One the
# clip has no frame left for is dropped: it belongs to the power's script (a pool, a burst, a choice), which is not read.
func _later_payloads(p: Dictionary, first: int, hits: Array) -> Array:
	var out := []
	var pl: Array = p.get("arPayloads", [])
	var nth := 0
	for i in range(first + 1, pl.size()):
		var v = _value(p, String(pl[i].get("tDamage", {}).get("tHitpointScalar", {}).get("formula", ""))) if pl[i] is Dictionary else null
		if v == null or float(v) <= 0.0 or float(v) >= Rules.num("fight.execution_from", 30.0):
			continue
		nth += 1
		if nth >= hits.size():
			break
		var type := int(pl[i].get("eForcedDamageType", -1))
		out.append({"after": float(hits[nth]) - float(hits[0]), "scalar": float(v), "damage_type": type if type >= 0 else int(p.get("eDamageType", 0)), "lays": _attack_lays(p, i), "impact": MonsterCasts.impact_of(pl[i]), "hit": HitLooks.of_payload(pl[i]),
			"sounds": PowerFields.sounds(p, pl[i]), "spread": PowerFields.spread(pl[i], func(text): return _value(p, text))})
	return out


# A cast's number; "RandomInt(24,29)" of a shield's time is the middle of the two (OURS).
func _cast_value(text: String, p: Dictionary):
	return stats.formula_value(p, text, 0, 1, {"random": 1.0})


# What a power without damage leaves on the hero: the first of its payloads that lays something.
func _payload_lays(p: Dictionary) -> Array:
	for i in (p.get("arPayloads", []) as Array).size():
		var lays := _attack_lays(p, i) if p.arPayloads[i] is Dictionary else []
		if not lays.is_empty():
			return lays
	return []


# What a monster's attack leaves on the hero: the harmful arBuffs its payload `nth` applies (arBuffsToApply), as
# stats.gd _lays_of writes them. HYPOTHESIS: they come with every blow that is not dodged; a buff with a chill lasts
# the globals' time, as a skill's does.
func _attack_lays(p: Dictionary, nth := 0) -> Array:
	var out := []
	var buffs := {}
	for b in p.get("arBuffs", []):
		if b is Dictionary:
			buffs[int(b.get("dwID", 0))] = b
	for link in p.arPayloads[nth].get("arBuffsToApply", []):
		var b: Dictionary = buffs.get(int((link.get("tBuffToApply", {}) as Dictionary).get("dwBuffToUseDataID", 0)), {}) if link is Dictionary else {}
		if b.is_empty() or int(b.get("bHarmful", 0)) == 0:
			continue
		var number := func(d: Dictionary, key: String) -> float:
			var v = _value(p, String((d.get(key, {}) as Dictionary).get("formula", "")))
			return float(v) if v != null else 0.0
		var seconds: float = number.call(b, "tDuration")
		var control: Dictionary = b.get("tCrowdControl", {})
		for kind in States.NAMES:
			if int(control.get("dwCCFlags", 0)) & (1 << int(kind)) and int(kind) != States.TAUNT:
				var v: float = stats.slow_of(control) if kind == States.SLOW else number.call(control, "tChillAmount") / 100.0 if kind == States.CHILL else 0.0
				if kind == States.SLOW and v < 0.0:      # (not one of the globals')
					v = number.call(control, "tSlowAmount")
				if v > 0.0 or not (kind in [States.SLOW, States.CHILL]):
					out.append({"cc": kind, "seconds": seconds, "v": v})
		var over: Dictionary = b.get("tDOT", {})
		var scalar: float = number.call(over.get("tDamage", {}), "tHitpointScalar")
		if scalar > 0.0:
			var type := int(over.get("eDamageType", 0))
			out.append({"dot": int(b.get("dwID", 0)), "seconds": seconds, "scalar": scalar, "damage_type": type if type > 0 else int(p.get("eDamageType", 0)), "stacks": maxi(1, int(number.call(b, "tMaxStackCount")))})
	var open := PowerFields.vulnerable(p.arPayloads[nth], func(text): return _value(p, text))
	if not open.is_empty():
		out.append(open)
	return out


# The clips a scene should load for an actor beside idle, walk and death, as [slot, key] pairs
# for the loader's own table (scenes.gd: `animations` is actor_animations(actor).animations, a
# key is the power's name): "hit" (KEY_HIT), "run" (KEY_RUN), "attack" (the name of
# monster(actor).attack) and "attack1"... for its further attacks, fight.monster_attacks_most
# in all (ours: a bound on what a scene loads). Only the keys the actor's sets have. A power's clip in phases is several:
# [slot, key, permutation] for each (step_slot); without the third it is permutation 0.
func clip_slots(actor: int, animations: Dictionary) -> Array:
	var out := []
	know(actor)      # the worker is at the actor's records: the fight will not have to ask
	var m := monster(actor)
	if m.is_empty():
		return out
	var slots := [["hit", KEY_HIT], ["flinch", KEY_FLINCH], ["run", KEY_RUN], ["stunned", KEY_STUNNED]]
	var most := Rules.whole("fight.monster_attacks_most", 4)
	var strikes := (m.attacks as Array).slice(0, maxi(1, most))
	for at in strikes.duplicate():
		for o in at.get("others", []):
			if not (o[1] as Dictionary).is_empty() and not strikes.has(o[1]):
				strikes.append(o[1])
	var cast: Array = (m.casts as Array).slice(0, Rules.whole("fight.casts_most", 3))
	for k in (m.attacks as Array) + (m.casts as Array):      # those of a phase are few, and nothing stands for them
		if k.get("turn", false) and not strikes.has(k) and not cast.has(k):
			cast.append(k)
	for at in strikes + cast:
		var steps: Array = at.get("steps", [])
		if steps.is_empty():
			slots.append([String(at.slot), String(at.name)])
		for i in steps.size():
			slots.append([step_slot(String(at.slot), steps, i), String(at.name), int(steps[i].permutation)])
	slots.append_array(Stagger.slots(m))
	slots.append_array(MonsterWays.slots(m))
	slots.append_array(PropUses.slots(self, m))
	if m.has("trait_clip") and Rules.flag("fight.traits", true):
		slots.append([MonsterTraits.SLOT, MonsterTraits.KEY])
	for k in slots:
		if k[1] != "" and animations.has(k[1]):
			out.append(k)
	return out


# How fast one goes, foe or not, m/s: the archetype of his family (as monster() reads it), {"walk", "run", "sprint"};
# Lorath's 1.2, 4.5 and 7. {} without one.
func gaits(actor: int) -> Dictionary:
	var md = _rec(actor).get("ptMonsterData")
	if not (md is Array) or md.is_empty() or not (md[0] is Dictionary):
		return {}
	for a in _rec(_sno(md[0].get("snoMonsterFamily"))).get("arArchetypes", []):
		if a is Dictionary and int(a.get("szArchetypeName", -1)) == int(md[0].get("szArchetype", -2)):
			return {"walk": float(a.get("flSpeedWalking", 0.0)), "run": float(a.get("flSpeedRunning", 0.0)), "sprint": float(a.get("flSpeedSprinting", 0.0))}
	return {}


# What one has in his hands or on him from the start (docs/10 "Things in their hands"): a body's model has no weapon; the actor's
# ptMsgTriggeredEvents of message 1000 put it out, a TriggerEventAddObject whose snoname is an actor (group 1) and whose
# first tHardpointLinks is the place on the body: 1567 of 4203 foes, 333 things (skeleton_ranged_crossbow_weapon at
# hp_rightweapon). tLookLink: the look it wears (the fire skeleton's sword). A person who fights has his in
# ptNPCData.ptLoadOuts: items, main hand and off hand (Lorath's polearm). [{app, look, hardpoint (hash), at}]
const MSG_MADE := 1000
const HP_RIGHT := 3636304447      # hp_rightweapon
const HP_LEFT := 4036545548       # hp_leftweapon
func carried(actor: int) -> Array:
	var out := []
	var r := _rec(actor)
	for m in r.get("ptMsgTriggeredEvents", []):
		if not (m is Dictionary) or int(m.get("dwMsgKey", -1)) != MSG_MADE:
			continue
		for ev in m.get("ptTriggerEvent", []):
			if not (ev is Dictionary) or String(ev.get("__type", "")) != "TriggerEventAddObject" or not (ev.get("snoname") is Dictionary) or int(ev.snoname.get("group", -1)) != 1:
				continue
			var links: Array = ev.get("tHardpointLinks", [])
			var hp := int(links[0].get("tInfo", {}).get("dwHash", 0)) if not links.is_empty() and links[0] is Dictionary else 0
			var t: Dictionary = ev.transform if ev.get("transform") is Dictionary else {}
			var q: Dictionary = t.get("q", {})
			var p: Array = t.get("wp", [0, 0, 0])
			var at := Transform3D(Basis(Quaternion(q.get("x", 0.0), q.get("y", 0.0), q.get("z", 0.0), q.get("w", 1.0)).normalized()).scaled(Vector3.ONE * maxf(0.01, float(ev.get("flScale", 1.0)))), Vector3(p[0], p[1], p[2]))
			_carries(out, _sno(ev.snoname), hp, int((ev.tLookLink as Dictionary).get("dwLookHash", 0)) if ev.get("tLookLink") is Dictionary else 0, at)
	var nd = r.get("ptNPCData")
	var sets = nd[0].get("ptLoadOuts") if nd is Array and not nd.is_empty() and nd[0] is Dictionary else null
	if sets is Array and not sets.is_empty() and sets[0] is Dictionary:
		out.append_array(carried_of([_sno(sets[0].get("snoMainHand")), _sno(sets[0].get("snoOffHand"))]))
	return out


## The same for the items in the right hand and in the left (a mercenary's: mercenary_records.gd).
func carried_of(items: Array) -> Array:
	var out := []
	for i in items.size():
		if int(items[i]) > 0:
			_carries(out, _sno(_rec(int(items[i])).get("snoActor")), [HP_RIGHT, HP_LEFT][i], 0, Transform3D.IDENTITY)
	return out


func _carries(out: Array, thing: int, hardpoint: int, look: int, at: Transform3D) -> void:
	var app := _sno(_rec(thing).get("snoAppearance"))
	if app > 0 and hardpoint != 0:
		out.append({"app": app, "look": maxi(0, look_index(app, look)) if look != 0 else 0, "hardpoint": hardpoint, "at": at})


# Which of its attacks a monster uses next. OURS. HYPOTHESIS: the game picks by the monster's AI behaviour
# (ptMonsterData.arAIBehaviors: ids of no record the client holds). Its powers' own
# tCooldownTime is 0 on every monster read, so nothing in the records orders them. Here: a
# draw among the attacks whose clip the scene loaded, whose reach (tAttackRadius) covers the
# gap to the hero and whose cooldown (when the record gives one) has run out; the first attack
# weighs fight.attack_weight_first, each other fight.attack_weight_other. The draw is kept
# (fight "next") until that blow is struck. With none in reach the monster comes on for its
# first attack.
var _rng := RandomNumberGenerator.new()
func _pick_attack(a: Dictionary, m: Dictionary, gap := 0.0) -> Dictionary:
	var f: Dictionary = a.fight
	if f.has("next"):
		return f.next
	if not Rules.flag("fight.monster_attack_variety", true):
		return m.attack
	# drawn only once the hero is within the plain attack's reach (fight.attack_draw_in_plain_reach):
	# else a longer attack (the warg's moving bite, 5 m) is the only one in reach as the monster
	# comes on and wins every time
	if Rules.flag("fight.attack_draw_in_plain_reach", true) and gap > float((m.attack as Dictionary).get("reach", 0.0)):
		return ways.rush(self, a, f, m, gap)
	var cool: Dictionary = f.get("cool", {})
	var player: AnimationPlayer = a.get("player")
	var can: Array = []
	var total := 0.0
	# OURS (fight.enraged_below), HYPOTHESIS: a blow called "enraged" (zombie_melee_attack_enraged) is one badly hurt's
	var calm := float(a.get("life", 1.0)) >= BossPhases.enraged_below(m) * float(a.get("life_max", 1.0))
	for at in m.attacks:
		if calm and at.get("enraged", false) or at.get("hero_only", false) and not (f.get("foe", {}) as Dictionary).is_empty():
			continue
		if not BossPhases.may(a, at):
			continue
		if float(cool.get(int(at.power), 0.0)) > 0.0 or float(at.reach) <= 0.0 or gap > float(at.reach) or not States.may_use(a, at.get("controls", {})):
			continue
		if player == null or not player.has_animation(step_slot(String(at.slot), at.get("steps", []), 0)):
			continue
		var w := Rules.num("fight.attack_weight_first", 3.0) if String(at.slot) == "attack" else Rules.num("fight.attack_weight_other", 1.0)
		if w > 0.0:
			can.append([at, w])
			total += w
	if can.is_empty():
		return m.attack
	var at_w := _rng.randf() * total
	for c in can:
		at_w -= float(c[1])
		if at_w < 0.0:
			f.next = c[0]
			return c[0]
	f.next = can[-1][0]
	return f.next


# Where a marker set puts monsters and spawners. `set_record`: the parsed MarkerSetDefinition.
#   "condition"  snoCampaignEnableCondition: the whole set stands only while it holds (the
#                prologue's base markers: until QST_Prologue_Kyovashad_01 is done).
#   "monsters"   markers with MarkerActorData.eActorType 1 and ptMonsterActorData whose actor is
#                a monster (monster(): not fIsNPC): there from the start. Each {id (nID), actor, position, rotation, team (eTeamIndex), condition
#                (ptServerData[0].snoPhasingVisibilityCondition), groups (arActorGroups),
#                links (ptMarkerLinks' nMarkerID)}.
#   "spawners"   markers whose actor is a spawner gizmo (eGizmoType 28). Each {id, position,
#                actor (the monster: the spawner actor's ptGizmoData[0].snoSpawnActor), radius
#                (ptProxData[0].flRadius: how near the player comes to set it off), trigger
#                (eSpawnTriggerType, not understood: 2 on the actor, 3 or absent on the markers),
#                summon_key (snoPowerSummoned: the anim key the monster appears with, e.g.
#                Summoned_Animating_DashIn), delay / every / quantity (tSpawnInitialDelayRange,
#                tSpawnTimeRange, tSpawnQuantityRange as [least, spread]: the second number is
#                smaller than the first on some, so it is no upper end), most_alive
#                (nSpawnMaxCount), most_total (nSpawnMaxGenerated), at_links
#                (fUseLinkedMarkersForLocation: the linked markers are where they appear), links}.
#                The marker's ptSpawnerGizmoData[0] stands in place of the actor's tInstanceData.
#                The groups it names for its own prefab alone (arPrefabScopedActorGroups, beside arActorGroups) stand in scoped_groups.
# Not read: MarkerSpawnLocData (gbidSpawnLocType; HYPOTHESIS: places for encounters made at run time) and
# prefab markers (group 24: "SMP_..._Ambush" sets, to be read as marker sets of their own).
func placements(set_record: Dictionary, spawners_only := false) -> Dictionary:
	var out := {"condition": _sno(set_record.get("snoCampaignEnableCondition")), "monsters": [], "spawners": []}
	for mk in set_record.get("tMarkerSet", []):
		if not (mk is Dictionary) or not (mk.get("snoname") is Dictionary) or int(mk.snoname.get("group", -1)) != 1:
			continue
		var base: Array = mk.get("ptBase", [])
		if base.is_empty() or not (base[0] is Dictionary) or String(base[0].get("__type", "")) != "MarkerActorData":
			continue
		var b: Dictionary = base[0]
		var mon: Array = b.get("ptMonsterActorData", [])
		var stands: bool = int(b.get("eActorType", -1)) == 1 and not mon.is_empty() and mon[0] is Dictionary      # a monster, or one of the people
		if not stands and int(b.get("eGizmoType", -1)) != 28 or stands and spawners_only:
			continue
		var wp: Array = mk.get("transform", {}).get("wp", [0, 0, 0])
		var q: Dictionary = mk.get("transform", {}).get("q", {})
		var entry := {"id": int(mk.get("nID", -1)), "position": Vector3(float(wp[0]), float(wp[1]), float(wp[2])),
			"rotation": Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1))), "links": []}
		for l in mk.get("ptMarkerLinks", []):
			if l is Dictionary:
				(entry.links as Array).append(int(l.get("nMarkerID", -1)))
		var server: Array = b.get("ptServerData", [])
		entry["condition"] = _sno(server[0].get("snoPhasingVisibilityCondition")) if not server.is_empty() and server[0] is Dictionary else -1
		entry["groups"] = server[0].get("arActorGroups", []) if not server.is_empty() and server[0] is Dictionary else []
		if stands:
			# people are placed the same way (the prologue's monk, Lorath): fIsNPC keeps them out
			if monster(_sno(mk.snoname)).is_empty():
				continue
			entry["actor"] = _sno(mk.snoname)
			entry["team"] = int(mon[0].get("eTeamIndex", -1))
			(out.monsters as Array).append(entry)
			continue
		var kind := _spawner_kind(_sno(mk.snoname))
		if kind.is_empty():
			continue
		var puts: int = kind.puts
		var inst: Dictionary = kind.inst
		# fGizmoStartsDisabled, its actor's or its own (991 markers, 883 of them set off by 2): it waits till it is called
		entry["disabled"] = bool(kind.get("disabled", false)) or not (b.get("ptActorGizmoData", []) as Array).is_empty() and b.ptActorGizmoData[0] is Dictionary \
			and (b.ptActorGizmoData[0].get("ptMarkerBaseGizmoData", []) as Array).any(func(x): return x is Dictionary and int(x.get("fGizmoStartsDisabled", 0)) != 0)
		var gz: Array = b.get("ptActorGizmoData", [])
		if not gz.is_empty() and gz[0] is Dictionary:
			var sp: Array = gz[0].get("ptSpawnerGizmoData", [])
			if not sp.is_empty() and sp[0] is Dictionary:
				inst = sp[0]
		var prox: Array = inst.get("ptProxData", [])
		entry["actor"] = puts
		entry["of"] = kind.get("of", [])      # a family's: each one that comes out is one of these
		entry["radius"] = float(prox[0].get("flRadius", 0.0)) if not prox.is_empty() and prox[0] is Dictionary else 0.0
		entry["trigger"] = int(inst.get("eSpawnTriggerType", 0))
		entry["summon_key"] = String(inst.snoPowerSummoned.get("name", "")) if inst.get("snoPowerSummoned") is Dictionary else ""
		entry["delay"] = inst.get("tSpawnInitialDelayRange", [0, 0])
		entry["every"] = inst.get("tSpawnTimeRange", [0, 0])
		entry["quantity"] = inst.get("tSpawnQuantityRange", [1, 0])
		entry["most_alive"] = int(inst.get("nSpawnMaxCount", 0))
		entry["most_total"] = int(inst.get("nSpawnMaxGenerated", 0))
		entry["spawn_groups"] = inst.get("arActorGroups", []) if inst.get("arActorGroups") is Array else []   # the actor groups those it puts out belong to
		entry["scoped_groups"] = inst.get("arPrefabScopedActorGroups", []) if inst.get("arPrefabScopedActorGroups") is Array else []
		entry["offset"] = inst.get("tOffsetRadius", [0, 0])
		entry["facing"] = int(inst.get("eFacingType", 0))
		entry["facing_at"] = float(inst.get("flSpecificFacing", 0.0))
		# what those it puts out are: their rank (0: as their record has it), and whether they leave things and give experience
		var said := {}
		if int(inst.get("eSpawnMonsterRarity", 0)) > 0:
			said["rank"] = int(inst.eSpawnMonsterRarity)
		for g in [["fSpawnedMonstersGiveLoot", "no_loot"], ["fSpawnedMonstersGiveXP", "no_xp"]]:
			if int(inst.get(g[0], 1)) == 0:
				said[g[1]] = true
		var of_traits := MonsterTraits.of_spawner(self, inst)
		if not of_traits.is_empty():
			said["said_traits"] = of_traits
		# HYPOTHESIS: arMonsterTagOverride stands in place of the tags its own record forces; snoEffectGroupSummoned and snoSpawnEffectGroup are seen on
		# each one as it comes out; a treasure class of the spawner's own (the class itself is the server's) means that they leave things
		var tags := MonsterTraits.tags_of((inst.get("arMonsterTagOverride", []) as Array).map(func(t): return t.get("gbidMonsterTag") if t is Dictionary else null)) if inst.get("arMonsterTagOverride") is Array else []
		if not tags.is_empty():
			said["said_tags"] = tags
		var shown: Array = ["snoEffectGroupSummoned", "snoSpawnEffectGroup"].map(func(k): return _sno(inst.get(k))).filter(func(x): return x > 0)
		if not shown.is_empty():
			said["out_fx"] = shown
		if _sno(inst.get("snoTreasureClassOverride")) > 0:
			said["gives_too"] = true
		entry["said"] = said
		entry["at_links"] = int(inst.get("fUseLinkedMarkersForLocation", 0)) != 0
		(out.spawners as Array).append(entry)
	return out


# The way one faces as he comes out of spawner `sp`, at `at`. eFacingType (0 in most; in a sample of 2,480 sets 1 in 75, 2 in 2, 3 in 131).
# HYPOTHESIS: 0 as the marker stands, 1 to the hero, 2 by flSpecificFacing in degrees (the two that have 2 name an angle; 21 of the 225 have 0, and it is
# not asked for), 3 any way.
static func faces(sp: Dictionary, marker: Quaternion, at: Vector3, hero_at = null) -> Quaternion:
	if Rules.flag("fight.spawner_facing", true):
		match int(sp.get("facing", 0)):
			1:
				if hero_at is Vector3 and Vector2(hero_at.x - at.x, hero_at.y - at.y).length() > 0.01:
					return Quaternion(Vector3(0, 0, 1), atan2(hero_at.y - at.y, hero_at.x - at.x))
			2:
				return Quaternion(Vector3(0, 0, 1), deg_to_rad(float(sp.get("facing_at", 0.0))))
			3:
				return Quaternion(Vector3(0, 0, 1), randf() * TAU)
	return marker


# A spawner of eSpawnType 3 names no actor but a population (snoPopulation; 312788 for "DRLG_Spawner_Lacuni_Family_Population"),
# and no group of the client's files has a record of that number: what it is made of the game's server knows. OURS: the family
# its own name tells, as population.json has it for the world's monsters. Nobody came out of these before.
const SPAWNS_FAMILY := 3
const KIN_TABLE := "res://viewer/population.json"
const HELL_KIN := ["demon", "fallen", "cultist"]      # the families the quest 1056337 counts (205810, 171764, 197215), by this table's names
static var _kin := {}      # family -> [actor, ...], one as often as it weighs

static func kin_of(st, spawner: String) -> Array:
	if _kin.is_empty():
		var t = JSON.parse_string(FileAccess.get_file_as_string(KIN_TABLE))
		var families: Dictionary = t.get("families", {}) if t is Dictionary else {}
		var ids := {}
		for f in families.values():
			for a in f:
				ids[String(a)] = -1
		for e in st.toc_entries(1):
			if ids.has(String(e.name)):
				ids[String(e.name)] = int(e.id)
		var all := {}
		for f in families:
			var bag := []
			for a in families[f]:
				for i in int(families[f][a]) if int(ids[String(a)]) > 0 else 0:
					bag.append(int(ids[String(a)]))
			if not bag.is_empty():
				all[String(f)] = bag
		_kin = all
	var its := spawner.to_lower()
	var best := ""
	for f: String in _kin:
		if f.length() > best.length() and its.contains(f):
			best = f
	if best == "" and its.contains("helltide"):      # ("Spawner_Family_Parent_Helltide_All": the families the Helltide's own quest counts)
		var all := []
		for f in HELL_KIN:
			all.append_array(_kin.get(f, []))
		return all
	return _kin.get(best, [])


# What a spawner's actor puts out: {"puts", "inst" (tInstanceData, for a marker without its own)}, {} for nothing. Read once for
# a kind: the same few stand hundreds of times in a world's layers.
var _spawner_kinds := {}
func _spawner_kind(actor: int) -> Dictionary:
	if _spawner_kinds.has(actor):
		return _spawner_kinds[actor]
	var out := {}
	var gd := Records.of(storage, actor)
	var g = gd.get("ptGizmoData")
	if g is Array and not g.is_empty() and g[0] is Dictionary:
		var puts := _sno(g[0].get("snoSpawnActor"))
		if puts <= 0:
			# an encounter (group 15, eSpawnType 2): its record names one actor, its symbol. HYPOTHESIS: that kind
			# of actor is what comes out; which others may, only the game's server knows
			puts = _sno(Records.of(storage, _sno(g[0].get("snoSpawnEncounter"))).get("snoSymbol"))
		if puts > 0:
			out = {"puts": puts, "inst": g[0].get("tInstanceData", {})}
		elif int(g[0].get("eSpawnType", 0)) == SPAWNS_FAMILY:
			var of := kin_of(storage, String(storage.sno_info(actor).get("name", "")))
			if not of.is_empty():
				out = {"puts": of[0], "of": of, "inst": g[0].get("tInstanceData", {})}
	if not out.is_empty() and int(g[0].get("fGizmoStartsDisabled", 0)) != 0:
		out["disabled"] = true
	if not gd.is_empty():      # (one not read this time is asked again)
		_spawner_kinds[actor] = out
	return out


# ------------------------------------------------------------------------------------------
# The play. `ambient` is ambient.gd (its actor entries: node, player, actor, radius, life,
# dead, held, walk, speed, path, path_i), `hero` is hero.gd (position, radius, life, life_max,
# level). Nothing here is tied to one monster or class: every number comes from monster() and
# hero_attack() above, and the constants marked "ours" stand where no record was found.

signal hero_hurt(damage: float, by: Dictionary)   # a monster's blow landed
signal hero_dodged(by: Dictionary)                 # one he dodged: it did nothing
# A healing charge (inventory.gd potions): what one gives back, as a part of the hero's whole
# life. From the globals record "health_potions" (GlobalHealthPotionData.arHealthPotions[0]):
# its one unnamed number between 0 and 1 (unk_fb41b90: 0.35). OURS: reading that number as the
# healed part (the field has no name; HYPOTHESIS: the game's potion heals a part of the life at once and
# 0.35 is the only part the entry holds), the heal given at once, and fight.potion_heal used
# when the record gives none. Read once (potion_part(), by the scene's worker).
const HEALTH_POTIONS := 1307046
static var _potion_part := -1.0
func potion_part() -> float:
	if _potion_part < 0.0:
		var part := 0.0
		var r = JSON.parse_string(storage.record_json(HEALTH_POTIONS))
		if r is Dictionary:
			for c in r.get("ptContent", []):
				for e in (c.get("arHealthPotions", []) if c is Dictionary else []):
					for k in e:
						if String(k).begins_with("unk_") and (e[k] is float) and float(e[k]) > 0.0 and float(e[k]) < 1.0:
							part = float(e[k])
					break
		_potion_part = part if part > 0.0 else Rules.num("fight.potion_heal", 0.35)
	return _potion_part


## The hero drinks: one charge of `inventory` gives potion_part() of his life back. False when
## he is down, whole, or has no charge.
func drink(inventory) -> bool:
	if hero == null or inventory == null or _hero_down >= 0.0 or not ("life_max" in hero):
		return false
	var way_has := WayFight.potion(self)
	if float(hero.life) <= 0.0 or (float(hero.life) >= float(hero.life_max) and not way_has.get("full", false)) or _potion_part < 0.0:
		return false
	if int(inventory.potions) <= 0 or not way_has.get("refund", false) and not inventory.use_potion():
		return false
	var before := float(hero.life)
	var whole := float(hero.life_max)
	# what the potion of the hero's tier gives (potion_uses, from the potion items' own
	# attributes): at once, and the rest over its seconds; without it the globals' part
	var use: Dictionary = potion_uses.get(potion_tier, potion_uses.get(0, {}))
	var now := whole * _potion_part
	_heal_left = 0.0
	if not use.is_empty():
		now = float(use.get("flat", 0.0)) + whole * float(use.get("share", 0.0))
		_heal_left = float(use.get("over_flat", 0.0)) + whole * float(use.get("over_share", 0.0))
		_heal_rate = _heal_left / maxf(0.1, float(use.get("seconds", 1.0)))
	var better: float = 1.0 + stats._gives("Potion_Bonus_Heal_Percent")
	_heal_left *= better
	_heal_rate *= better
	HeroEffects.heal(stats, hero, now * better)
	HeroEffects.potion(self)
	var free: float = stats._gives("Potion_Use_Granted_Unstoppable_Seconds")
	if free > 0.0:      # "Unstoppable characters have all Control Impairing Effects removed and prevented"
		_free = maxf(_free, free)
		if on_hero.has("states"):
			on_hero.states.kinds.clear()
			_bind_hero()
	_tell("potion", {}, {"own_low": before / whole < Rules.num("fight.low_health", 0.35)})
	print("combat: the hero drinks a tier %d potion (%.0f -> %.0f of %.0f, then %.0f more over %.1f s), %d charges left" % [potion_tier, before,
		float(hero.life), whole, _heal_left, _heal_left / maxf(0.001, _heal_rate) if _heal_left > 0.0 else 0.0, int(inventory.potions)])
	return true


# The potions' numbers by tier, set by the play scene (prologue.gd reads them on the worker):
# tier -> {share, flat (given at once: the item's attribute Flat_Hitpoints_Granted, a share of
# the life by szAttributeFormula and a flat amount by szFlatAttribLevelFormula), over_share,
# over_flat (the attribute ..._Over_Time_Granted) and seconds (..._Duration)}, as items.gd
# reads an item's ptAttributes (base.use). Tier 0 is GlobalHealthPotionData's snoPotionItem.
# The tier's item is items.gd potions()[tier] (nPotionTier). OURS: the over-time part given evenly.
var potion_uses := {}
var potion_tier := 0
var _heal_left := 0.0
var _heal_rate := 0.0
static func potion_use_of(item: Dictionary) -> Dictionary:
	var out := {"share": 0.0, "flat": 0.0, "over_share": 0.0, "over_flat": 0.0, "seconds": 0.0}
	var use: Dictionary = (item.get("base", {}) as Dictionary).get("use", {})
	for an in use:
		var u: Dictionary = use[an]
		var share := float(u.share) if u.get("share") != null else 0.0
		var flat := float(u.flat) if u.get("flat") != null else 0.0
		if String(an) == "Flat_Hitpoints_Granted":
			out.share = share if flat <= 0.0 else 0.0
			out.flat = flat
		elif String(an).contains("Over_Time_Granted") and not String(an).contains("Duration"):
			out.over_share = share
			out.over_flat = flat
		elif String(an).ends_with("Duration"):
			out.seconds = share
	return out if not use.is_empty() else {}


var busy := Callable()   # true while another thread reads the storage (scenes.gd: Game.busy)
var _met := {}           # actors whose records were read

# ---- what the fight asks of an actor's records ----
# Read whole at once, by the worker: with the actor's clips (clip_slots, scenes.gd), or for those that came another way by a
# job of its own (meet_waiting). One for every Combat. An actor is met, and can be fought, once it is known.
static var _known := {}      # actor SNO -> {"monster": monster(), "free": s till it is free again in its hit clip, -1 without}
static var _known_lock := Mutex.new()


static func _known_of(actor: int):
	_known_lock.lock()
	var e = _known.get(actor)
	_known_lock.unlock()
	return e


## A person by his record (fIsNPC, a side of his own) is a foe from now on, or a person again: he fights with what his record
## and his anim sets give him. OURS: the game's server changes the side (Iosef, 973772, of the group to be beaten in 973734 phase 14).
func turn_foe(actor: int, on := true) -> void:
	if Stats.turned.has(actor) == on:
		return
	if on:
		Stats.turned[actor] = true
	else:
		Stats.turned.erase(actor)
	Stats.forget(actor)
	_known_lock.lock()
	_known.erase(actor)
	_known_lock.unlock()
	_monsters.erase(actor)
	_tried.erase(actor)
	_met.erase(actor)
	_fighters_n = -1
	for a in (ambient.actors if ambient != null and is_instance_valid(ambient) else []):
		if int(a.get("actor", -1)) == actor and not a.get("dead", false):
			a.erase("life_max")
			a.erase("life")


func met(actor: int) -> bool:      # whether its records are read (monster() answers at once)
	return _known_of(actor) != null


## Reads all of it; false when the actor's record could not be read.
func know(actor: int) -> bool:
	if _known_of(actor) != null:
		return true
	var m := monster(actor)
	if not _monsters.has(actor) or not stats.knows(actor):
		return false
	var free := -1.0
	if not m.is_empty():
		var c := power_clip(actor, _key_power(actor, KEY_HIT))
		free = float(clip_timing(int(c.anim)).recover) if not c.is_empty() else -1.0
	_known_lock.lock()
	_known[actor] = {"monster": m, "free": free}
	_known_lock.unlock()
	return true


const MEET_MS := 60      # ours: how long one job reads before it lets the world's reading go on
const MEET_TRIES := 3    # ours: an actor without a record is asked for so many times
var _meets := false
var _tried := {}         # actor -> jobs that did not read it


func _may_meet(actor: int) -> bool:
	return _known_of(actor) != null or int(_tried.get(actor, 0)) >= MEET_TRIES or (not job.is_valid() and Stats.may_read() and (know(actor) or true))


## The actors not known yet are read, those with clips first. For the scene to call the moment the loading thread's job ends
## (Game.busy_changed false, before its next job starts), since while a world streams in that thread is hardly ever idle at a
## frame's time; and each frame that finds some (tick). How the states look comes after those with clips, before the rest.
func meet_waiting() -> void:
	if ambient == null or not is_instance_valid(ambient):
		return
	var first := []
	var rest := []
	for a in ambient.actors:
		var id := int(a.get("actor", -1))
		if _met.has(id) or first.has(id) or rest.has(id):
			continue
		if _may_meet(id):
			_met[id] = true
		elif a.get("player") != null:
			first.append(id)
		else:
			rest.append(id)
	if first.is_empty() and (looks.waits() or rest.is_empty()):
		looks.read_next(ambient)
		return
	if _meets or not job.is_valid() or not Stats.may_read():
		return
	var from = storage
	var made: Script = get_script()
	_meets = true
	var runs: bool = job.call(func():
			var own = made.new(from)
			var until := Time.get_ticks_msec() + MEET_MS
			var late := []
			if Rules.flag("fight.traits", true):
				MonsterTraits.all(own)
			for id in first + rest:
				if Time.get_ticks_msec() > until:
					break
				if not own.know(id):
					late.append(id)
			return late,
		func(late):
			_meets = false
			_expect_in = 0.0
			for id in late if late is Array else []:
				_tried[id] = int(_tried.get(id, 0)) + 1)
	if not runs:
		_meets = false


signal hero_died                                  # the hero's life ran out
signal hero_revived                               # he stands again (_hero_rises)
signal killed(a: Dictionary)                      # a monster died: for the quest's kill events
signal told(event: String, use: Dictionary, a: Dictionary)   # an event of the fight (_tell), for player_events.gd
signal dealt(a: Dictionary, amount: float, how: Dictionary)   # what a blow took from a foe: {crit, over, dot, hired}, for fight_numbers.gd
                                                  # (event type 0; filters snoActor,
                                                  # snoMonsterFamily, gbidActorGroup)

# Ours, kept in rules.gd (section "fight"), read once when the fights are set up:
var AGGRO := Rules.num("fight.aggro", 12.0)                # m at which a monster turns on the hero (its targeting style, eAITargetStyleNormal, is not read)
var LEASH := Rules.num("fight.leash", 0.0)                 # m from its place past which it gives up and goes home; 0: the record's (_leash)
var REPATH := Rules.num("fight.repath", 0.5)               # s between two searches of the way to the hero
var HIT_CLIP_MOST := Rules.num("fight.hit_clip_most", 0.6) # s of a hit reaction shown when the clip has no interrupt frame

var ambient = null
var hero = null
var rng := RandomNumberGenerator.new()


func attach(p_ambient, p_hero) -> void:
	ambient = p_ambient
	hero = p_hero
	_revive_at = hero.position if hero != null and "position" in hero else Vector3.ZERO
	_hero_down = -1.0
	powers.does = _does
	powers.rng = rng
	powers.clear(stats)   # another world: nothing that ran in the last one
	guard.clear()
	PlacesAround.clear()
	summons.clear()
	zones.clear()
	stacks.clear()
	way.clear()
	runes.clear()
	looks.clear()
	casts.clear()
	traits.clear()
	missiles.clear()
	_flying.clear()
	resource_changed()


# What the hero's blow takes from `a`, and what `a` then does. To be called at the clip's
# contact time (hero_attack().hit_at) in place of ambient.hurt's plain subtraction: the damage
# is stats.hit_damage (the power's share of the weapon's damage, the class scalar, the spread, what
# the hero wears), a critical blow by the chance and the size his things give;
# ambient.hurt keeps the life and plays the death; then the hit reaction or the body's fading
# is started here. Returns the damage dealt.
func strike(a: Dictionary, basic: Dictionary, level: int) -> float:
	if ambient == null or a.is_empty() or a.get("dead", false):
		return 0.0
	if summons.takes(self, a, basic):      # those he has deal it
		return 0.0
	var state := state_with(a)
	var damage: float = stats.hit_damage(basic, level, rng.randf(), state) if not basic.get("harmless", false) else 0.0
	if damage <= 0.0:
		# a power that deals no damage (a shout, a guard) does nothing to it, but for what it lays
		if not (basic.get("lays", []) as Array).is_empty() and ambient.life_of(a) > 0.0:
			react(a)
			_lay_on(a, basic, level, state)
		return 0.0
	var chance: float = stats.crit_chance(basic, state)
	var crit: bool = chance > 0.0 and rng.randf() < chance   # nothing is drawn without a chance
	if crit:
		damage *= stats.crit_factor(basic, state)
		print("combat: a critical blow, x%.2f: %.1f" % [stats.crit_factor(basic, state), damage])
		_tell("crit", basic, state, a)
	else:
		damage *= _deadly(basic, state)
	struck(a)
	# the blow's kind of damage picks the death (ambient.gd hurt), the hero's place its push
	var from: Vector3 = (hero as Node3D).position if hero is Node3D else Vector3.INF
	damage = MonsterTraits.takes(a, damage, int(basic.get("damage_type", 0)), from)
	a["blow_sounds"] = basic.get("sounds", {})
	_takes(a, damage, int(basic.get("damage_type", 0)), from, {"crit": crit, "over": basic.get("overpowers", false)})
	_tell("hit", basic, state, a)
	if a.has("fight"):      # (only one who fights has the time of it counted)
		MonsterCasts.impact(a, int(basic.get("impact", -1)))
		HitLooks.put(a, basic, from, (a.node as Node3D).position, held_type())
	guard.event(self, "hit", basic)
	summons.mimics(self, a, basic, damage)
	zones.struck(self, a, basic)
	if hero != null and hero.has_method("give_resource"):
		hero.give_resource(HeroResource.gain(stats, basic, int(hero.resource_type)).foe)   # "Generate Fury: n per enemy hit"
		_hits_give(basic)
	if a.get("dead", false):
		_tell("kill", basic, state, a)
		_died(a)
	else:
		react(a)
		_lay_on(a, basic, level, state)
	HeroEffects.hit(self, a, basic, crit)
	way.struck(self, a, basic, damage, crit)
	return damage


## A blow of the hero's that he does not strike himself (one he called, a curse, a place): `share` of the weapon ({scalar, class_scalar,
## damage_type}, "dot": no critical blow, no wince), `times` of it, from `from`; `by`: who struck, {} the hero. Gives him no resource.
func lands(a: Dictionary, use: Dictionary, share: Dictionary, from: Vector3, times := 1.0, by := {}) -> float:
	if ambient == null or a.is_empty() or a.get("dead", false) or not is_instance_valid(a.get("node")) or not ambient.harmable(a):
		return 0.0
	var how := use.merged(share, true)
	var state := state_with(a)
	var damage: float = stats.hit_damage(how, int(hero.level), 0.5 if share.has("dot") else rng.randf(), state) * times
	how["crit"] = not share.has("dot") and damage > 0.0 and rng.randf() < float(stats.crit_chance(how, state))
	if how.crit:
		damage *= stats.crit_factor(how, state)
	elif damage > 0.0 and not share.has("dot"):
		damage *= _deadly(how, state)
	damage = deals(a, how, damage, from, by, not share.has("dot"))
	if damage > 0.0 and not share.has("dot"):
		HeroEffects.hit(self, a, how, how.crit, times)
		way.struck(self, a, how, damage, how.crit)
	return damage


func _deadly(use: Dictionary, state: Dictionary) -> float:
	var k: float = stats.deadly_factor(use, state, rng.randf())
	if k != 1.0:
		print("combat: a deadly strike, x%.2f" % k)
	return k


## The item type of the weapon the hero strikes with (items.gd), 0 for none.
func held_type() -> int:
	return int((stats.held[0] as Dictionary).get("type", 0)) if not stats.held.is_empty() else 0


# The blow's damage taken from `a`, and told: nothing of what has no life (a crate).
func _takes(a: Dictionary, damage: float, type: int, from: Vector3, how: Dictionary) -> void:
	var alive: bool = ambient.life_of(a) > 0.0
	var taken: float = casts.through(a, damage)
	ambient.hurt(a, taken, type, from)
	if alive:
		dealt.emit(a, taken, how)
		if not how.get("hired", false):
			HeroEffects.dealt(self, taken)


func deals(a: Dictionary, how: Dictionary, damage: float, from: Vector3, by := {}, winces := true) -> float:
	if damage <= 0.0 or a.get("dead", false):
		return 0.0
	struck(a, by)
	damage = MonsterTraits.takes(a, damage, int(how.get("damage_type", 0)), from if winces else Vector3.INF)
	a["blow_sounds"] = how.get("sounds", {})
	_takes(a, damage, int(how.get("damage_type", 0)), from, {"crit": how.get("crit", false), "over": how.get("overpowers", false), "dot": not winces, "hired": how.get("by_mercenary", false)})
	if winces and a.has("fight"):
		MonsterCasts.impact(a, int(how.get("impact", -1)))
		HitLooks.put(a, how, from, (a.node as Node3D).position)
	if a.get("dead", false):
		_tell("kill", how, state_with(a), a)
		_died(a)
	elif winces or not a.has("fight") or a.fight.state == "idle":
		react(a)
	return damage


# What a hit gives besides: a line of each so many hits ("Every 15 times you hit enemies with ... you gain 1 Dominance"),
# and what goes to the class's second resource where it is no points.
func _hits_give(basic: Dictionary) -> void:
	for g in basic.get("gives", []):
		if String(g.per) != "foe":
			continue
		var type := int(g.type)
		var main := type == int(hero.resource_type)
		if g.has("every"):
			var key := "gives:%d:%d" % [int(basic.get("power", 0)), type]
			_every[key] = int(_every.get(key, 0)) + 1
			if int(_every[key]) < int(g.every):
				continue
			_every[key] = 0
		elif main:
			continue
		var one := {"type": type, "v": g.v, "per": "foe"}
		var v: float = HeroResource.gain(stats, basic.merged({"gives": [one]}, true), type).foe
		if main:
			hero.give_resource(v)
		elif "second_kind" in hero and float(hero.second_max) > 0.0 and int(hero.second_kind.type) == type and not hero.second_kind.points:
			hero.second = minf(float(hero.second_max), float(hero.second) + v)
			print("combat: %s gives %.1f of %s" % [String(basic.get("name", "")), v, String(hero.second_kind.name)])


# What a skill's blow leaves on the one it hits (basic.lays, stats.gd _lays_of). HYPOTHESIS: on that one alone, as the
# blow itself; the blow's own damage comes first.
func _lay_on(a: Dictionary, basic: Dictionary, level: int, state: Dictionary) -> void:
	if not Rules.flag("fight.states", true):
		return
	var numbers: Dictionary = stats.numbers_of_states()
	var of: Dictionary = monster(int(a.get("actor", -1)))
	var immune := int(of.get("immune", 0)) | int(a.get("firm", 0))      # (firm: monster_traits.gd)
	if a.has("fight") and a.fight.state == "swing":      # what its power keeps off while it does it (arCCInfo[].tImmuneToCCDuring)
		immune |= int(a.fight.get("atk", {}).get("controls", {}).get("immune", 0))
	var nth := 0
	for l in basic.get("lays", []):
		nth += 1
		if l.has("every"):
			var key := "%d:%d" % [int(basic.get("power", 0)), nth]
			_every[key] = int(_every.get(key, 0)) + 1
			if int(_every[key]) < int(l.every):
				continue
			_every[key] = 0
		if l.has("chance") and rng.randf() >= float(l.chance):
			continue
		if l.has("impair"):
			HeroStates.weaken(self, a, "impair:%d" % int(basic.get("power", 0)), float(l.impair), float(l.seconds))
		elif l.has("dot"):
			var each: float = stats.dot_damage(l, basic, level, state)
			States.burn(a, "%d:%d" % [int(basic.get("power", 0)), int(l.dot)], each, float(l.seconds), int(l.damage_type), int(l.stacks), basic.merged({"damage_type": int(l.damage_type)}, true))
			print("combat: %s lays %.1f a second for %.1f s on %d (damage type %d)" % [String(basic.get("name", "")), each, float(l.seconds), int(a.get("actor", -1)), int(l.damage_type)])
			_tell("dotted", basic, state, a)
		elif l.has("vulnerable"):
			var lasts := float(l.get("seconds", 0.0))
			if not States.lay(a, States.VULNERABLE, lasts if lasts > 0.0 else float(numbers.vulnerable_seconds), 0.0, 0, numbers).is_empty():
				print("combat: %d is vulnerable" % int(a.get("actor", -1)))
				_tell("vulnerable", basic, state, a)
		else:
			var kind := int(l.cc)
			var seconds := (float(l.get("seconds", 0.0)) if kind != States.CHILL else float(numbers.chill_seconds)) * HeroStates.longer(state)
			var v := float(l.get("v", 0.0)) * (1.0 + stats._gives("Chill_Bonus_Percent") if kind == States.CHILL else 1.0)
			if Stagger.can(of):      # a boss: it fills the bar of his stagger and does not take hold
				var on := Stagger.is_on(a)
				Stagger.control(self, a, of, kind, stats.state_seconds(kind, basic, seconds), v, float(l.get("stagger", 1.0)))
				if not on:
					_tell("control", basic.merged({"cc": kind}, true), state, a)
				continue
			var mine: Dictionary = numbers.merged({"freeze_seconds": stats.state_seconds(States.FREEZE, basic, float(numbers.freeze_seconds)) * HeroStates.longer(state)}, true)
			for got in States.lay(a, kind, stats.state_seconds(kind, basic, seconds), v, immune, mine):
				print("combat: %d is %s for %.1f s" % [int(a.get("actor", -1)), States.NAMES[got], float(a.states.kinds[got].left) if a.states.kinds.has(got) else 0.0])
				_tell("control", basic.merged({"cc": got}, true), state, a)
	if a.has("states") and not a.has("fight"):
		_fighters_of = null      # one who does not fight has a state now


# The time of what is laid on a monster: its damage falls, its clip stands still while it is frozen and goes slower
# with its steps. True when it dies of it.
func _states_tick(a: Dictionary, dt: float) -> bool:
	for d in States.tick(a, dt):
		var state := state_with(a)
		_takes(a, MonsterTraits.takes(a, float(d.damage), int(d.type)), int(d.type), (hero as Node3D).position if hero is Node3D else Vector3.INF, {"dot": true, "hired": (d.source as Dictionary).get("by_mercenary", false)})
		looks.fell(a.node, int(d.type))
		_tell("dot", d.source, state, a)
		way.fell(self, int(d.type), d.source)
		if a.get("dead", false):
			_tell("kill", d.source, state, a)
			_died(a)
			return true
	if (a.player as AnimationPlayer).current_animation == "stunned" and not States.stunned(a) and not Stagger.is_on(a):
		ambient._play(a, "idle")
	var walks: bool = a.has("fight") and a.fight.state in ["chase", "home"]
	(a.player as AnimationPlayer).speed_scale = 0.0 if States.frozen(a) and not (a.has("fight") and a.fight.state == "swing") else maxf(0.05, States.pace(a, stats.numbers_of_states())) if walks else 1.0
	return false


# It cannot take a step, or cannot strike: it stands; a frozen one as it was.
func _stand(a: Dictionary) -> void:
	if a.get("fight") is Dictionary:
		a.fight.erase("pace")
	if not States.frozen(a):
		var stunned: bool = States.stunned(a) and a.player != null and (a.player as AnimationPlayer).has_animation("stunned")
		ambient._play(a, "stunned" if stunned else "idle")


# What a monster's blow leaves on the hero.
func _lay_on_hero(a: Dictionary, atk: Dictionary, level: int, state: Dictionary) -> void:
	if godmode() == GOD_WHOLE or guard.has("immune") or not Rules.flag("fight.states", true):
		return
	var numbers: Dictionary = stats.numbers_of_states()
	for l in atk.get("lays", []):
		if l.has("dot"):
			var type := int(l.damage_type)
			var each: float = stats.monster_damage(float(l.scalar), level) * float(stats.let_through(level, type, state)) \
				* clampf(1.0 - stats._gives("DOT_DPS_Reduction_Percent"), 0.0, 1.0) * clampf(1.0 - stats._gives("DOT_DPS_Reduction_Percent_Per_Damage_Type", type), 0.0, 1.0)
			States.burn(on_hero, "%d:%d" % [int(atk.power), int(l.dot)], each, float(l.seconds), type, int(l.stacks))
			print("combat: %s lays %.1f a second for %.1f s on the hero" % [String(atk.name), each, float(l.seconds)])
			continue
		if l.has("vulnerable"):
			if not States.lay(on_hero, States.VULNERABLE, float(l.seconds) if float(l.seconds) > 0.0 else float(numbers.vulnerable_seconds), 0.0, 0, numbers).is_empty():
				print("combat: the hero is vulnerable by %s" % String(atk.name))
			continue
		var kind := int(l.cc)
		var seconds := (float(l.seconds) if kind != States.CHILL else float(numbers.chill_seconds)) * float(stats.suffers(kind))
		var mine: Dictionary = numbers.merged({"freeze_seconds": float(numbers.freeze_seconds) * float(stats.suffers(States.FREEZE))}, true)
		for got in States.lay(on_hero, kind, seconds, float(l.v), -1 if _free > 0.0 or guard.has("free") or guard.has("immune") else _withstands if "attacking" in hero and float(hero.attacking) > 0.0 else 0, mine):
			print("combat: the hero is %s by %s" % [States.NAMES[got], String(atk.name)])
			_tell("controlled", {"cc": got}, state, a)
	_bind_hero()


# The bodies with states show them (state_looks.gd).
var steps_seen := []     # what steps raise (step_looks.gd bodies(), by scenes.gd)
var also_seen := []      # others whose effects it draws: the barriers that stand (scenes.gd)
# The actors a frame of the fight has anything to do with: the monsters, those not known yet and those with a state on them.
# A town's people are none of these, and all of them were gone through twice a frame. Chosen anew every FIGHTERS_EACH s
# (ours), and at once when actors came or went or a state is laid.
const FIGHTERS_EACH := 0.25
var _fighters := []
var _fighters_of = null
var _fighters_n := -1
var _fighters_last = null      # the list's last one: another may have come in the place of one that went
var _fighters_at := 0
func fighters() -> Array:
	var all: Array = ambient.actors
	var now := Time.get_ticks_msec()
	var known := is_same(all, _fighters_of) and now - _fighters_at < FIGHTERS_EACH * 1000.0 and _fighters_n >= 0
	if known and all.size() > _fighters_n and (_fighters_n == 0 or is_same(all[_fighters_n - 1], _fighters_last)):
		# (some came, as they do each frame while a part of the world is put down: these alone are asked)
		var came := _fighters_in(all.slice(_fighters_n))
		_fighters_n = all.size()
		_fighters_last = all.back()
		if not came.is_empty():
			_fighters = _fighters + came
	elif not known or all.size() != _fighters_n or not is_same(all.back() if not all.is_empty() else null, _fighters_last):
		_fighters_of = all
		_fighters_n = all.size()
		_fighters_last = all.back() if not all.is_empty() else null
		_fighters_at = now
		_fighters = _fighters_in(all)
	return _fighters


func _fighters_in(list: Array) -> Array:
	var kinds := {}      # (asked once a kind: thousands of plain things of a few kinds stand in Hell)
	return list.filter(func(a):
		var id := int(a.get("actor", -1))
		var is_one = kinds.get(id)
		if is_one == null:
			is_one = not _met.has(id) or not monster(id).is_empty()
			kinds[id] = is_one
		return is_one or a.has("fight") or a.has("states") or a.has("shows"))


func _look(dt: float) -> void:
	var bodies := []
	var struck_only := []      # those who show a blow and nothing else come last: only so many bodies are shown at once (fight.state_looks_most)
	if hero is Node3D and (on_hero.has("states") or on_hero.has("shows")):
		bodies.append([on_hero, hero, -1, true, float(hero.radius) if "radius" in hero else 0.45])
	for a in fighters():
		if (a.has("states") or a.has("shows")) and not a.get("dead", false):
			if a.has("states") and States.stunned(a) and not (a.has("fight") and a.fight.state == "swing"):
				_stand(a)
			(bodies if a.has("states") or (a.shows as Dictionary).values().any(func(s): return not s.has("flash")) else struck_only).append([a, a.node, int(a.get("actor", -1)), false, float(a.get("radius", 0.45))])
	bodies.append_array(struck_only)
	for a in _allies_out:
		if a.has("shows") and is_instance_valid(a.get("node")) and not bodies.any(func(b): return is_same(b[0], a)):
			bodies.append([a, a.node, int(a.get("actor", -1)), false, float(a.get("radius", 0.45))])
	var fallen: Array = ambient.ground.bodies() if "ground" in ambient and ambient.ground != null and is_instance_valid(ambient.ground) else []
	looks.tick(ambient, also_seen + bodies + missiles.bodies() + zones.bodies() + traits.bodies() + fallen + steps_seen, dt)
	_expect_in -= dt
	if _expect_in <= 0.0:
		_expect_in = 1.0
		_expect()


# What the hero's bar may lay on the monsters met and they on him is read before the first blow.
var _expect_in := 0.0
func _expect() -> void:
	if not Rules.flag("fight.state_looks", true) or not Rules.flag("fight.states", true):
		return
	var mine := {}
	for u in (hero.skills if hero != null and "skills" in hero else []) + ([hero.basic_attack] if hero != null and "basic_attack" in hero else []):
		for l in (u as Dictionary).get("lays", []):
			for s in StateLooks.seen_of(l):
				mine[s] = true
		for n in SkillZones.names(u):
			looks.expect([n], int((u as Dictionary).get("actor", -1)), false)
			mine[n] = true
		for one in [u] + (u as Dictionary).get("then", []):
			if int(stats.fight_numbers.get("hit_effect", -1)) > 0 and ambient.has_method("_view") and ambient._view() != null and "play_actor" in ambient._view():
				looks.expect(["fx%d@0" % int(stats.fight_numbers.hit_effect)], int(ambient._view().play_actor), true)
			if int((one as Dictionary).get("impact", -1)) > 0:
				mine["fx%d@0" % int(one.impact)] = true
			for s in HitLooks.names(one, held_type()):
				mine[s] = true
			looks.expect(swing_names(one), int(ambient._view().play_actor) if ambient.has_method("_view") and ambient._view() != null and "play_actor" in ambient._view() else -1, true)
	var view: Node = ambient._view() if ambient.has_method("_view") else null
	var asked := {}
	for a in _allies_out:
		for at in a.ally.blows:
			_expect_missile(at)
			for s in HitLooks.names(at):
				mine[s] = true
	for a in ambient.actors:
		var actor := int(a.get("actor", -1))
		if a.has("traits") and not a.get("dead", false):
			looks.expect(MonsterTraits.names(a), actor, false)
			for s in MonsterTraits.stood_names(a):
				looks.expect(s[1], int(s[0]), false)
			for t in a.traits:
				for d in t.does:
					missiles.expect(ambient, looks, d.missile)
		if asked.has(actor) or not _met.has(actor) or a.get("dead", false):
			continue
		asked[actor] = true
		if monster(actor).is_empty():      # a person, a thing: no blow lays anything on it
			continue
		looks.expect(mine.keys(), actor, false)
		looks.expect(Stagger.looks_of(monster(actor)), actor, false)
		for k in monster(actor).get("casts", []):
			looks.expect((k.get("shows", []) as Array).map(func(e): return e.name), actor, false)
		for at in monster(actor).get("attacks", []):
			_expect_missile(at)
			looks.expect((at.get("shows", []) as Array).map(func(e): return e.name), actor, false)
			var hits := HitLooks.names(at)
			for o in _allies_out:
				looks.expect(hits, int(o.get("actor", -1)), false)
			if view != null and "play_actor" in view:
				looks.expect(hits, int(view.play_actor), true)
			if view != null and "play_actor" in view:
				looks.expect([at].map(func(k): return "fx%d@0" % int(k.get("impact", -1))) if int(at.get("impact", -1)) > 0 else [], int(view.play_actor), true)
		if view != null and "play_actor" in view:
			for at in monster(actor).get("attacks", []) + monster(actor).get("casts", []):
				for l in at.get("lays", []):
					looks.expect(StateLooks.seen_of(l), int(view.play_actor), true)


func _expect_missile(blow: Dictionary) -> void:
	if float(blow.reach) >= Rules.num("fight.ranged_from", 3.0) and Rules.flag("fight.missiles", true):
		missiles.expect(ambient, looks, blow.get("missile", {}))
		var view: Node = ambient._view() if ambient.has_method("_view") else null
		var seen := int((blow.get("missile", {}) as Dictionary).get("hits", {}).get("target", -1))
		if seen > 0 and view != null and "play_actor" in view:
			looks.expect(["fx%d@0" % seen], int(view.play_actor), true)


# What the states forbid the hero (hero.gd can_move, can_act, pace).
func _bind_hero() -> void:
	if hero != null and "can_move" in hero:
		hero.can_move = not States.held(on_hero)
		hero.can_act = not States.quiet(on_hero)
		hero.pace = HeroEffects.pace(stats, _move, States.pace(on_hero, stats.numbers_of_states())) * guard.pace()
		if hero.has_method("stand_as"):
			hero.stand_as("stunned" if States.stunned(on_hero) else "idle", States.frozen(on_hero))


func _hero_states(dt: float) -> void:
	_free = maxf(0.0, _free - dt)
	if not on_hero.has("states"):
		return
	if godmode() == GOD_WHOLE:       # turned on with something on him: it goes too
		States.clear(on_hero)
	for d in States.tick(on_hero, dt):
		if not ("life" in hero) or float(hero.life) <= 0.0:
			break
		d.damage = guard.takes(float(d.damage))
		var had := float(hero.life)
		if godmode() == GOD_OFF:
			hero.life = maxf(1.0 if guard.has("undying") else 0.0, had - float(d.damage))
		looks.fell(hero, int(d.type))
		print("combat: %.1f damage over time to the hero, life %.0f" % [float(d.damage), float(hero.life)])
		var lost := {"damage_type": int(d.type), "part": minf(had, float(d.damage)) / maxf(1.0, float(hero.life_max))}
		runes.happened(self, "hurt", lost)
		if hero.has_method("give_resource"):
			hero.give_resource(HeroResource.by_hurt(stats, int(hero.resource_type)) * 100.0 * float(lost.part))
		if float(hero.life) <= 0.0:
			_hero_falls()
	_bind_hero()


## The hero's swing has begun (hero.gd attack): the effects of its clip (AnimationDefinition.ptPermutations[].snoEffectGroup) and of his
## power (snoCastingEffectGroup) in their time. `steps`: [{at, seconds, effect}], of the clip at its own speed.
func swings(use: Dictionary, steps: Array, speed: float) -> void:
	var shows: Array = (use.get("cast_shows", []) as Array) + steps.filter(func(s): return int(s.effect) > 0).map(func(s): return {"name": "clip%d" % int(s.effect), "at": s.at, "seconds": s.seconds})
	casts.show(on_hero, shows.map(func(s): return {"name": s.name, "at": float(s.at) / speed, "seconds": float(s.seconds) / speed}))


static func swing_names(use: Dictionary) -> Array:
	var got: Array = (use.get("cast_shows", []) as Array).map(func(s): return s.name)
	var clips: Dictionary = (use.get("phased", {}) as Dictionary).get("clips", {})
	for g in clips.values().map(func(k): return int(k.get("effect", -1))) if not clips.is_empty() else [int(use.get("swing_effect", -1))]:
		if g > 0:
			got.append("clip%d" % g)
	return got


# The hero uses a skill or his basic attack (hero.gd attack).
func used(use: Dictionary) -> void:
	if hero != null and hero.has_method("hurry_evade"):      # "Attacks Reduce Evade's Cooldown by ...": HYPOTHESIS, each use of a skill or attack
		hero.hurry_evade(stats._gives("Evade_Reduce_Cooldown_On_Attack"))
	_withstands = int((use.get("controls", {}) as Dictionary).get("immune", 0))
	var gone: Array = States.shake_off(on_hero, int((use.get("controls", {}) as Dictionary).get("breaks", 0)))
	if not gone.is_empty():
		print("combat: %s frees the hero: %s" % [String(use.get("name", "")), ", ".join(gone.map(func(k): return String(States.NAMES.get(k, str(k)))))])
		_bind_hero()
	forms.used(self, use)
	use["longer"] = stats.lasts_longer(use)      # (what the skill does lasts that much longer: hero_guard.gd, summons.gd, skill_stacks.gd, skill_zones.gd)
	guard.begin(self, use)
	summons.used(self, use)
	stacks.used(self, use)
	zones.used(self, use)
	_tell("cast", use)


# DevTools' godmode (rule fight.godmode): the hero loses no life. GOD_LIFE: that alone, all that a blow lays on him works as ever
# (stuns, chills, poisons, the resource he gets by being hurt). GOD_WHOLE: nothing takes hold of him either, and his things do not wear.
const GOD_OFF := 0
const GOD_LIFE := 1
const GOD_WHOLE := 2
static func godmode() -> int:
	return clampi(Rules.whole("fight.godmode", GOD_OFF), GOD_OFF, GOD_WHOLE)


# An event of the fight, to all that waits for one: the powers, the runes, the lines that give resource.
func _tell(event: String, basic := {}, state := {}, a := {}) -> void:
	if event == "kill" and not basic.get("by_mercenary", false):
		HeroEffects.kill(self, state.get("elite", false))
	if event == "dodge":
		forms.dodged(self)
	powers.happened(stats, event, basic, state, a)
	stacks.event(self, event, basic)
	runes.happened(self, event, basic, state)
	way.event(self, event, basic, state, a)
	told.emit(event, basic, a)
	if hero != null and hero.has_method("give_resource"):
		var given := HeroResource.at(stats, event, basic, state, int(hero.resource_type), float(hero.resource_max))
		if event == "hit" and given > 0.0:
			given = given if _on_hit_in <= 0.0 else 0.0
			_on_hit_in = float(stats.hit_gap) if given > 0.0 else _on_hit_in
		hero.give_resource(given)


# What a power or a word of runes gives at once (power_lines.gd "now").
func _does(l: Dictionary, times: float) -> void:
	if hero == null or not hero.has_method("give_resource"):
		return
	if l.what == "restore":
		hero.give_resource(float(l.v) * times * (float(hero.resource_max) if l.get("share", false) else 1.0))
	elif l.what == "hurry":
		hero.hurry(float(l.v) * times, l)
	elif l.what == "reset":      # "each other Companion Skill has a 40% chance to reset its Cooldown"; HYPOTHESIS: one with charges has them all
		for u in hero.skills:
			if u is Dictionary and int(u.get("power", -1)) != int(l.get("by", -1)) and stats._fits({"tags": l.tags} if l.has("tags") else {"powers": l.get("powers", [])}, u, {}, 0) and rng.randf() < float(l.v) * times:
				hero.hurry(1e6, {"powers": [int(u.power)]})
	elif l.what == "stack":
		stacks.gain(self, String(l.of), roundi(float(l.v) * times))
	elif l.what == "berserk":
		HeroStates.berserk(self, float(l.v) * times)
	elif l.what == "heal" and "life_max" in hero:
		HeroEffects.heal(stats, hero, float(l.v) * times * float(hero.life_max))
	elif l.what == "lay" and not (l.get("foe", {}) as Dictionary).is_empty() and not l.foe.get("dead", false) and ambient.life_of(l.foe) > 0.0:
		_lay_on(l.foe, {"power": int(l.get("id", -1)), "tags": [], "lays": [{"vulnerable": true, "seconds": float(l.v)} if l.get("vulnerable", false) else {"cc": int(l.kind), "seconds": float(l.v)}]}, int(hero.level), state_with(l.foe))
	print("combat: at once: %s %.2f x%.2f; resource %.1f of %.0f, waits %s" % [l.what, float(l.v), times, float(hero.resource), float(hero.resource_max), hero.skill_waits])


## Whether the hero is in a fight: a monster is after him within the globals' flCombatRadius, or the last such moment and the last blow he gave
## or took are no more than flOutOfCombatTransitionTime ago. HYPOTHESIS: that is what the two numbers mean.
var _calm := INF      # s since then
func fighting() -> bool:
	return _calm <= float(stats.fight_numbers.get("over", 0.0))


# The ranks the hero has bought (skills.gd power_ranks) and the upgrades (power_upgrades): the bar's skills count with them
# from now on.
func learned(bought: Dictionary, upgrades := {}) -> void:
	stats.learn(bought, upgrades)
	_ranks_follow()


# The bar's skills whose numbers were read at other ranks than the hero has now are read again: on the worker when the scene
# gives one (`job`: Game.run), and no sooner than it is free (asked once a second). Their clips, waits and charges stay.
var job := Callable()
var _ranks_run := false
func _ranks_follow() -> void:
	if _ranks_run or hero == null or not is_instance_valid(hero) or not ("skills" in hero):
		return
	var late: Array = hero.skills.filter(func(u): return u is Dictionary and u.has("rank_key") and int(u.rank_key) != Stats.rank_key)
	if late.is_empty():
		return
	var actor := int(late[0].get("actor", -1))
	var powers := late.map(func(u): return int(u.power))
	if job.is_valid():
		var from = storage
		_ranks_run = job.call(func():
				var own := Stats.new(from)
				return powers.map(func(pw): return own.power_use(actor, pw)),
			func(got):
				_ranks_run = false
				_ranks_take(late, got))
	elif not busy.is_valid() or not busy.call():
		_ranks_take(late, powers.map(func(pw): return stats.power_use(actor, pw)))


func _ranks_take(late: Array, got) -> void:
	for i in late.size() if got is Array else 0:
		var was := int(late[i].get("rank", 1))
		var did := float(late[i].get("scalar", 0.0))
		if (got[i] as Dictionary).is_empty():
			late[i]["rank_key"] = Stats.rank_key      # not read this time: the old numbers stay
			continue
		(late[i] as Dictionary).merge(got[i], true)
		for one in late[i].get("then", []):      # its further uses go by its rank
			var again: Dictionary = stats.power_use(int(one.actor), int(one.power), int(late[i].rank))
			for k in ["scalar", "rank", "class_scalar"]:
				if again.has(k):
					one[k] = again[k]
		if was != int(late[i].rank) or not is_equal_approx(did, float(late[i].scalar)):
			print("combat: %s now at rank %d, was %d: share %.3f of the weapon's damage" % [late[i].name, int(late[i].rank), was, float(late[i].scalar)])


# The most of the hero's resource counted again; he keeps what he has of it.
func resource_changed() -> void:
	_ranks_follow()
	if hero == null or not hero.has_method("give_resource") or int(hero.resource_type) < 0:
		return
	var had := float(hero.resource_max)
	hero.resource_max = HeroResource.most(stats, int(hero.resource_type), int(hero.level))
	hero.resource_regen = HeroResource.regen(stats, int(hero.resource_type), int(hero.level))
	if "resource_metre" in hero:
		hero.resource_metre = HeroResource.by_metre(stats, int(hero.resource_type))
	_resource_in = 1.0
	hero.resource = clampf(float(hero.resource), 0.0, float(hero.resource_max))
	if hero.resource_fresh:
		hero.resource_fresh = false
		hero.resource = float(hero.resource_max) * HeroResource.start(stats, int(hero.resource_type))
	if not is_equal_approx(had, float(hero.resource_max)):
		print("combat: the hero's most of the resource %.1f, was %.1f" % [float(hero.resource_max), had])
	second_changed()


# The class's second resource, as the uses read of him tell it (stats.gd second_of): his basic attack or a skill of the bar.
func second_changed() -> void:
	if not ("second_kind" in hero):
		return
	var kind := {}
	for u in [hero.basic_attack] + hero.skills:
		if u is Dictionary and not (u.get("second", {}) as Dictionary).is_empty():
			kind = u.second
			break
	if not HeroResource.has_second(kind, int(hero.level)):
		hero.second_max = 0.0       # what a save gave waits: the class may not be read yet
		return
	var type := int(kind.type)
	if hero.second_max <= 0.0:
		print("combat: the hero's second resource \"%s\"%s" % [kind.name, ", in points" if kind.points else ""])
	hero.second_kind = kind
	hero.second_max = HeroResource.own_most(stats, type) if kind.points else HeroResource.most(stats, type, int(hero.level))
	hero.second_regen = 0.0 if kind.points else HeroResource.regen(stats, type, int(hero.level))
	if hero.second_fresh:
		hero.second_fresh = false
		hero.second = float(hero.second_max) * HeroResource.start(stats, type)
	hero.second = clampf(float(hero.second), 0.0, float(hero.second_max))


# What the lines that ask for a state may ask of the hero and `a` (stats.gd fight_state): how far apart
# they stand (from the hero to a's edge, as his reach is measured), a's rank, the part of life each has.
func state_with(a: Dictionary) -> Dictionary:
	var gap := 0.0
	if hero is Node3D and a.get("node") is Node3D and is_instance_valid(a.node):
		gap = maxf(0.0, Reach.apart((a.node as Node3D).position, (hero as Node3D).position) - float(a.get("radius", 0.0)))
	var whole: float = ambient.life_of(a) if ambient != null and not a.is_empty() else -1.0
	var own := -1.0
	if hero != null and "life" in hero and "life_max" in hero and float(hero.get("life_max")) > 0.0:
		own = float(hero.get("life")) / float(hero.get("life_max"))
	var state: Dictionary = stats.fight_state(gap, int(a.get("rank", monster(int(a.get("actor", -1))).get("rarity", 0))), float(a.get("life", 0.0)) / whole if whole > 0.0 else -1.0, own)
	state["felt"] = powers.felt(a)
	forms.into(self, state, a)
	state.merge(States.of(a))
	state.merge(Stagger.of(a))
	if States.of(on_hero).has("cc"):
		state["own_cc"] = true
	return state


# A hit reaction: the "hit" clip (KEY_HIT) once, then back to what it was doing after the
# clip's interrupt frame (clip_timing.recover; HIT_CLIP_MOST when it has none). A monster that
# was not fighting turns on the hero.
func react(a: Dictionary) -> void:
	var player: AnimationPlayer = a.get("player")
	var f := _fight(a)
	if f.is_empty() or Stagger.is_on(a):
		return
	MonsterWays.stops(f)
	if f.state == "swing" and (f.get("atk", {}) as Dictionary).get("keeps", {}).get("breaks", false):      # (bInterruptOnDamage)
		f.state = "chase"
		f.repath = 0.0
		f.blow = -1.0
		f.erase("later")
	# A boss (rank 4) does not reel: hit after hit held Andariel (589956, phase 5) till she fell without one blow. OURS; what
	# stops him is his stagger (stagger.gd).
	var firm: bool = int(monster(int(a.get("actor", -1))).get("rarity", 0)) == stats.RANK_BOSS and not Rules.flag("fight.boss_reels", false) or f.state == "swing" and (f.get("atk", {}) as Dictionary).get("firm", false)
	# A blow makes one wince over what it does (flinch_modifier.gd); GetHit takes the whole body and breaks off a swing. Which
	# blows ask for GetHit is not known: those who can wince only do that. Before, each blow broke off theirs: elites struck by
	# a quick hero never struck back.
	if player != null and player.has_animation("flinch") and Rules.flag("fight.flinch_by_files", true) and Flinch.wince(player):
		a["winced"] = int(a.get("winced", 0)) + 1      # (clip_sound.gd)
		if f.state == "idle":
			f.state = "chase"
	elif player != null and player.has_animation("hit") and not firm:
		player.play("hit", ClipAnim.blend(player, "hit", 0.05))
		player.seek(0.0, true)
		var known = _known_of(int(a.get("actor", -1)))
		var t := float(known.free) if known != null and float(known.free) > 0.0 else HIT_CLIP_MOST
		f.state = "hit"
		f.t = t
		f.blow = -1.0
		print("combat: %d reels (hit clip, free again in %.2f s)" % [int(a.get("actor", -1)), t])
	elif f.state == "idle":
		f.state = "chase"


# The power an actor's sets list under a key's name (a key is a power's name).
var _key_powers := {}
func _key_power(actor: int, key: String) -> int:
	var k := "%d:%s" % [actor, key]
	if not _key_powers.has(k):
		var found := -1
		for set_id in anim_sets(actor):
			for e in _rec(set_id).get("ptPowerEntryList", []):
				if e is Dictionary and e.get("snoPower") is Dictionary and String(e.snoPower.get("name", "")) == key:
					found = _sno(e.snoPower)
					break
			if found > 0:
				break
		_key_powers[k] = found
	return _key_powers[k]


func _died(a: Dictionary) -> void:
	# (how it went as it died: its falling body goes on with it, ragdoll.gd)
	if is_instance_valid(a.get("node")) and a.get("player") is AnimationPlayer and String((a.player as AnimationPlayer).current_animation) in ["walk", "run", "sprint"] \
			and int(a.get("path_i", 0)) < (a.get("path", PackedVector3Array()) as PackedVector3Array).size():
		a["died_going"] = (a.node as Node3D).basis.x.normalized() * float(a.get("speed", 0.0))
	if a.get("paced", false) and a.get("player") is AnimationPlayer:
		a.erase("paced")
		(a.player as AnimationPlayer).speed_scale = 1.0
	if a.has("states"):
		States.clear(a)
		if a.get("player") is AnimationPlayer:
			(a.player as AnimationPlayer).speed_scale = 1.0
	casts.died(self, a)
	traits.died(self, a)
	Stagger.clear(a)
	var m := monster(int(a.get("actor", -1)))
	# a thing that broke (no monster): its pieces lie and fade by its own record's times, which
	# the scene read with its clips (corpse_times: the actor's entry "corpse")
	var times: Dictionary = m if not m.is_empty() else (a.get("corpse", {}) as Dictionary)
	# a thing whose break clip has a fade event (TriggerEventFade of its effect group) fades by
	# that event: after its delay, over its duration. A monster's body keeps its actor's times.
	if m.is_empty():
		var plain: Dictionary = (a.get("deaths", {}) as Dictionary).get(-1, {})
		var fx: Dictionary = plain.get("fx", {})
		if float(fx.get("fade", 0.0)) > 0.0:
			times = {"corpse_stay": float(fx.get("fade_delay", 0.0)), "corpse_fade": float(fx.fade), "gives": bool(times.get("gives", true))}
	a["fight"] = {"state": "dead", "t": float(times.get("corpse_stay", 0.0)), "fade": float(times.get("corpse_fade", 0.0)), "fade_left": float(times.get("corpse_fade", 0.0))}
	_fighters_n = -1      # (a thing that breaks was none of the fighters: its sounds and its going begin with this frame)
	a["rarity"] = int(a.get("rank", m.get("rarity", 0)))
	a["gives"] = bool(times.get("gives", true)) or a.get("gives_too", false)      # (a thing whose record was not read: as before)
	a["loot_sure"] = bool(m.get("loot_sure", false))
	print("combat: %d %s; its %s %.0f s and fades over %.0f s" % [int(a.get("actor", -1)), "dies" if not m.is_empty() else "breaks",
		"body lies" if not m.is_empty() else "pieces lie", float(a.fight.t), float(a.fight.fade)])
	killed.emit(a)
	# OURS (fight.thing_xp): a thing that breaks is no kill, it gives no experience
	if m.is_empty() and not Rules.flag("fight.thing_xp", false):
		return
	# OURS (fight.cast_summons_give): one that a monster called gives none (loot.gd: nor leaves anything)
	if a.has("summoned_by") and not Rules.flag("fight.cast_summons_give", false):
		return
	if a.get("no_xp", false) and Rules.flag("fight.spawner_says", true):      # (its spawner's record: fSpawnedMonstersGiveXP 0)
		return
	# the kill's experience (stats.kill_xp: a monster stands at the hero's level, as its life does)
	if hero != null and "level" in hero:
		gain(stats.kill_xp(Stats.monster_level(int(hero.get("level"))), int(a.get("rarity", 0))))


# Experience for the hero, and the levels it brings: while he has what his level needs
# (stats.xp_to_next: ExperienceTable.nDeltaXP) and is below the table's last level, the level
# rises and the rest is carried over. Each level sets his life to that level's
# (stats.hero_life: flHealthBase x LevelScaling.flHPScalar and what he wears) and to the full of it (ours: the
# game's own gifts of a level, the skill point among them, are not given yet). Returns the
# levels gained.
signal experience_gained(amount: int, total: int, needed: int)
signal levelled(level: int)
signal paragon_levelled(level: int)
func gain(amount: int) -> int:
	if hero == null or amount <= 0 or not ("experience" in hero) or not ("level" in hero):
		return 0
	if mercenaries != null:
		mercenaries.earns(self, amount)
	var level := int(hero.get("level"))
	var have := int(hero.get("experience")) + amount
	var cap := stats.level_cap()
	var gained := 0
	while level < cap and stats.xp_to_next(level) > 0 and have >= stats.xp_to_next(level):
		have -= stats.xp_to_next(level)
		level += 1
		gained += 1
	var paragon := []   # [paragon level, experience towards the next]: past the last level
	if level >= cap:
		if "paragon_level" in hero:
			paragon = Paragon.earn(int(hero.paragon_level), int(hero.paragon_experience), have, stats.paragon_xp)
		have = 0
	hero.set("experience", have)
	if paragon.is_empty():
		experience_gained.emit(amount, have, stats.xp_to_next(level))
	else:
		var before := int(hero.paragon_level)
		hero.paragon_level = paragon[0]
		hero.paragon_experience = paragon[1]
		experience_gained.emit(amount, paragon[1], stats.paragon_to_next(paragon[0]))
		if int(paragon[0]) > before:
			print("combat: paragon level %d (experience %d of %d)" % [paragon[0], paragon[1], stats.paragon_to_next(paragon[0])])
			paragon_levelled.emit(int(paragon[0]))
	if gained > 0:
		hero.set("level", level)
		if "life_max" in hero and float(hero.get("life_max")) > 0.0:
			hero.set("life_max", stats.hero_life(level))
			hero.set("life", float(hero.get("life_max")))
		if ambient != null and "level" in ambient:
			ambient.level = Stats.monster_level(level)   # the monsters stand at his level (ambient.gd life_of)
			# Ours: those already in the scene rise with him when they are unhurt (their life is
			# counted again at the new level, stats.actor_life); a wounded one keeps the fight
			# it is in. HYPOTHESIS: the game sets a monster's level as it appears, by the players near.
			if "actors" in ambient:
				for a in ambient.actors:
					if a.has("life_max") and not a.get("dead", false) and float(a.life_max) > 0.0 and float(a.get("life", 0.0)) >= float(a.life_max):
						a.erase("life_max")
						a.erase("life")
		print("combat: level %d (experience %d of %d)" % [level, have, stats.xp_to_next(level)])
		levelled.emit(level)
	return gained


# The hero's whole life counted again after what he wears has changed (stats.wear). Ours: he keeps the
# share of it he had, so putting a thing on or off neither heals nor hurts.
func worn_changed() -> void:
	resource_changed()
	if hero == null or not ("life_max" in hero) or not ("level" in hero) or float(hero.get("life_max")) <= 0.0:
		return
	var had := float(hero.get("life_max"))
	var most: float = stats.hero_life(int(hero.get("level")))
	if is_equal_approx(most, had):
		return
	hero.set("life", most * clampf(float(hero.get("life")) / had, 0.0, 1.0))
	hero.set("life_max", most)
	print("combat: the hero's whole life %.1f, was %.1f" % [most, had])


# A monster's fighting state, made on first need; {} for what is no monster (a person, a thing).
## A placed fight's ground, for a monster a prefab sets with points of its own (the prologue's
## miniboss: prefab Prologue_ManualBossFight, the boss's marker linked to seven MarkerLocation
## points, and a Trigger_Box_2m linked to the boss; scenes.gd place_prefab gives them as `all`,
## with "links"). `points`: the linked points' places; `trigger`: the linked trigger's place
## (Vector3.INF: none) and `trigger_radius` its reach.
## OURS, what the records do not say the points are for:
##   - the monster sleeps (no AGGRO) until the hero comes within the trigger (fight.arena_wakes);
##   - its home is the middle of the points and it lets go only when the hero has left the
##     ring round them: the farthest point's distance plus fight.arena_margin (in place of LEASH).
## Call it once the actor stands (before or after it was first met).
func arena(a: Dictionary, points: Array, trigger := Vector3.INF, trigger_radius := 2.0) -> void:
	if a.is_empty() or a.get("node") == null:
		return
	var here: Vector3 = (a.node as Node3D).position
	var mid := here
	var far := 0.0
	if not points.is_empty():
		mid = Vector3.ZERO
		for p in points:
			mid += p
		mid /= float(points.size())
		for p in points:
			far = maxf(far, (p as Vector3).distance_to(mid))
	a["arena"] = {"points": points, "home": mid, "leash": (far + Rules.num("fight.arena_margin", 6.0)) if far > 0.0 else -1.0,
		"trigger": trigger, "trigger_radius": trigger_radius, "awake": trigger == Vector3.INF or not Rules.flag("fight.arena_wakes", true)}
	print("combat: %d fights on a ground of %d points, leash %.1f m, %s" % [int(a.get("actor", -1)), points.size(), float(a.arena.leash),
		"awake" if a.arena.awake else "asleep until the hero is within %.1f m of %s" % [trigger_radius, trigger]])


func _fight(a: Dictionary) -> Dictionary:
	if a.has("fight"):
		return a.fight
	var m := monster(int(a.get("actor", -1)))
	if m.is_empty() or (m.attack as Dictionary).is_empty():
		return {}
	a["fight"] = {"state": "chase" if a.has("summoned_by") else "idle", "t": 0.0, "blow": -1.0, "repath": 0.0, "home": (a.node as Node3D).position, "born": (a.node as Node3D).position, "was_walk": bool(a.get("walk", false)), "was_speed": float(a.get("speed", 1.2))}
	return a.fight


# One frame of every monster's fight. To be called from the scene each frame while the hero is
# in play (after ambient's own _process). A monster stands (ambient's wandering) until the hero
# comes within AGGRO; then it runs at him at its family's run speed along the walk grid's path,
# and within its attack's reach (tAttackRadius, counted from the two bodies) plays the attack
# clip; the blow lands at the clip's contact frame if the hero is still in reach, taking
# stats.monster_damage of the power's share; it is free again at the clip's interrupt frame.
# A dead one lies for corpse_stay s, fades over corpse_fade s and is hidden.
var _ran := {}
var _resource_in := 0.0
func tick(dt: float) -> void:
	if ambient == null or hero == null:
		return
	_calm += dt
	powers.tick(stats, dt)
	guard.tick(self, dt)
	forms.tick(self)
	summons.tick(self, dt)
	if mercenaries != null:
		mercenaries.tick(self, dt)
	zones.tick(self, dt)
	stacks.tick(self, dt)
	way.tick(self, dt)
	MonsterCasts._show_tick(on_hero, dt, not ("attacking" in hero) or float(hero.attacking) <= 0.0)
	for o in _allies_out:
		MonsterCasts._show_tick(o, dt, false)
	var move: Array = stats._told_gives("move", {}, {}, 0)
	var boots := HeroEffects.speed(stats)
	if move != _move or boots != _boots:
		_move = move
		_boots = boots
		_bind_hero()
	runes.tick(self, dt)
	_on_hit_in = maxf(0.0, _on_hit_in - dt)
	_hero_states(dt)
	_look(dt)
	_resource_in -= dt
	if _resource_in <= 0.0:      # ours: once a second, for a new level or a rule changed meanwhile
		resource_changed()
	if stats.running_given != _ran:      # a bonus of some seconds to his life or his resource began or ended
		_ran = stats.running_given
		worn_changed()
	if _heal_left > 0.0 and "life" in hero and float(hero.life) > 0.0:
		var given := minf(_heal_left, _heal_rate * dt)
		_heal_left -= given
		HeroEffects.heal(stats, hero, given)
	HeroEffects.tick(self, dt)
	if _hero_down >= 0.0:
		_hero_down -= dt
		if _hero_down < 0.0:
			_hero_rises()
	var hero_at: Vector3 = hero.position
	# a hero whose life was never set (life_max 0: a scene without stats) counts as alive
	var hero_alive := true
	if "life" in hero and "life_max" in hero and float(hero.get("life_max")) > 0.0:
		hero_alive = float(hero.get("life")) > 0.0
	# Ours: a hero the player does not steer (hero.gd `controlled` false: a talk, a cutscene, a
	# scripted walk) is left alone, as a dead one is: no monster turns on him, and those after
	# him walk home.
	if "controlled" in hero and not bool(hero.get("controlled")):
		hero_alive = false
	if guard.has("hidden"):      # "Stealthed characters cannot be directly targeted by enemies": they let go of him
		hero_alive = false
	var strangers := false
	_places_left = int(Rules.num("fight.way_places", 4000))
	casts.bring(self)
	_allies_look(dt)
	missiles.tick(dt)
	_fly(dt, hero_at, hero_alive)
	traits.fly(self, dt)
	for a in fighters():
		if a.get("held", false) or a.get("peace", false) or not is_instance_valid(a.node) or not (a.node as Node3D).visible:
			continue
		# an actor is met once its records are known (above)
		var met := int(a.get("actor", -1))
		if not _met.has(met) and not a.get("dead", false):
			if not _may_meet(met):
				strangers = true
				continue
			_met[met] = true
		if not a.has("ranked"):
			_look_of_rank(a)
			for g in a.get("out_fx", []) if Rules.flag("fight.spawner_says", true) else []:      # (placements: what its spawner's record shows as it comes out)
				MonsterCasts.impact(a, int(g), Rules.num("fight.summoned_seen", 3.0))
		if a.get("dead", false):
			if (not a.has("fight") or a.fight.state != "dead") and not monster(int(a.get("actor", -1))).is_empty():
				_died(a)   # killed by something else than strike()
			if a.has("fight"):
				_corpse(a, dt)
			continue
		if a.get("player") == null or ambient.life_of(a) <= 0.0:
			continue
		if a.get("paced", false):
			ambient.tempo_off(a)
		if a.has("states") and _states_tick(a, dt):
			continue
		var f := _fight(a)
		if f.is_empty():
			continue
		var m := monster(int(a.actor))
		if not a.has("trait_asked") and traits.give(self, a):
			a["trait_asked"] = true
		if not a.has("tagged") and MonsterTraits.ready():
			MonsterTraits.tagged(a, m)
		if casts.tick(self, a, dt):
			continue
		MonsterTraits.covered(a, dt)
		if hero_alive:
			traits.tick(self, a, dt)
		Stagger.tick(self, a, dt)
		if hero_alive and String(f.state) in ["chase", "swing", "hit"]:
			BossPhases.tick(self, a, m, f, dt)
		# the attacks' own cooldowns run in every state
		if f.has("cool"):
			for pw in f.cool:
				f.cool[pw] = maxf(0.0, float(f.cool[pw]) - dt)
		if String(f.state) == "swing" and States.quiet(a) and not States.may_use(a, f.get("atk", {}).get("controls", {})):      # its blow is broken off
			f.state = "chase"
			f.repath = 0.0
		var atk: Dictionary = f.atk if String(f.state) == "swing" and f.has("atk") else {}
		var node: Node3D = a.node
		var foe := _foe_of(a, f, hero_at, hero_alive, dt)      # one who goes with the hero, {} the hero himself
		var at: Vector3 = hero_at if foe.is_empty() else (foe.node as Node3D).position
		var gap: float = _gap(a, at, foe)
		if String(f.state) in ["chase", "swing", "hit"] and hero_alive and _gap(a, hero_at) <= float(stats.fight_numbers.get("radius", 0.0)):
			_calm = 0.0
		if String(f.state) != "swing":      # (_foe_of may have broken it off)
			atk = {}
		if atk.is_empty():
			atk = BossPhases.pick(self, a, m, f) if String(f.state) == "chase" and hero_alive and f.has("turning") else {}
			if atk.is_empty():
				atk = casts.pick(self, a, f, m, gap, dt) if String(f.state) == "chase" and hero_alive else {}
			if atk.is_empty() and String(f.state) == "chase" and hero_alive and foe.is_empty():
				atk = traits.pick(self, a, f, m, gap, dt)
			if not foe.is_empty() and String(atk.get("cast", "")) == "curse":      # (it lays on the hero alone)
				atk = {}
			if atk.is_empty():
				atk = _pick_attack(a, m, gap) if String(f.state) == "chase" else m.attack
		match String(f.state):
			"idle":
				# a placed fight (arena()): asleep until the hero steps into its trigger
				if a.has("arena") and not bool(a.arena.awake):
					if hero_alive and hero_at.distance_to(a.arena.trigger) <= float(a.arena.trigger_radius) + float(hero.get("radius") if "radius" in hero else 0.0):
						a.arena.awake = true
						print("combat: %d wakes (the hero stepped into its trigger)" % int(a.get("actor", -1)))
						f.state = "chase"
						f.repath = 0.0
					continue
				if hero_alive and gap <= AGGRO and not barred(a, at):
					f.state = "chase"
					f.repath = 0.0
					ways.noticed(self, a, f, m, gap)
				# OURS (fight.stray_back): one that found no way back stands in its own place again once the hero is far
				elif f.home != f.born and _gap(a, hero_at) > Rules.num("fight.stray_back", 45.0):
					node.position = f.born
					f.home = f.born
				if String(f.state) == "idle":
					props.idle(self, a, f, m, dt)
				else:
					PropUses.ends(self, a, f)
			"hit":
				f.t -= dt
				if f.t <= 0.0:
					f.state = "chase"
					f.repath = 0.0
			"swing":
				f.t -= dt
				_next_step(a, f, dt)
				if f.has("rush"):
					MonsterWays.rushes(self, a, f, dt)
				if not (atk.get("windows", []) as Array).is_empty():
					MonsterWays.turns_in_blow(a, f, m, atk, at, dt)
				if float(f.blow) >= 0.0:
					f.blow -= dt
					if float(f.blow) < 0.0:
						_let_go(a, atk.get("lands", atk), f.get("aim", at), at, hero_alive, foe)
				# its further payloads, each at a contact frame of its own (_later_payloads)
				for l in f.get("later", []):
					l.left -= dt
					if float(l.left) < 0.0:
						_let_go(a, l.blow, f.get("aim", at), at, hero_alive, foe)
				if f.has("later"):
					f.later = f.later.filter(func(l): return float(l.left) >= 0.0)
				if f.t <= 0.0:
					# OURS (fight.attack_rest): a breath before the next blow, half to one and a half times the rule's seconds
					f["rest"] = Rules.num("fight.attack_rest", 1.0) * rng.randf_range(0.5, 1.5)
					f.state = "chase"
					f.repath = 0.0
			"home":
				a.walk = false
				if States.held(a):
					_stand(a)
					continue
				f["home_for"] = float(f.get("home_for", 0.0)) + dt
				# the globals' flRetreatTeleportTime: one not home after so long is put there
				if float(stats.retreat.get("teleport", 0.0)) > 0.0 and float(f.home_for) > float(stats.retreat.teleport) and node.position.distance_to(f.home) > 1.0:
					node.position = f.home
					a.path = PackedVector3Array()
					a.path_i = 0
					f.home_left = 0.0
				elif a.path_i < (a.path as PackedVector3Array).size():
					ambient._step(a, dt)
				elif float(f.get("home_left", 0.0)) > 1.0:   # the way ended before his place
					_go_home(a, f)
				else:
					f.state = "idle"
					a.walk = f.was_walk
					a.speed = f.was_speed
					ambient._play(a, "idle")
			"chase":
				if a.has("idle_own"):      # it lay or knelt as its marker put it: once it fights it stands as itself (OURS: for good)
					Townsfolk.own(a)
				a.walk = false   # ambient's wandering leaves it alone while it fights
				PropUses.ends(self, a, f)
				f["rest"] = float(f.get("rest", 0.0)) - dt
				if int(f.get("walls_no", 0)) != traits.walls_no:      # a wall was put down, or went: its way is asked for anew
					f["walls_no"] = traits.walls_no
					f.repath = 0.0
					f.erase("shut")
				var let_go: bool = node.position.distance_to(f.home) > _leash(m) or _abandons(a, f, m, atk, gap, at, dt)
				if a.has("arena") and float(a.arena.leash) > 0.0:
					let_go = hero_at.distance_to(a.arena.home) > float(a.arena.leash)
				if not hero_alive or let_go:
					f["home_left"] = INF     # not asked yet
					f.erase("foe")
					MonsterWays.stops(f)
					f.erase("lost")
					a.path = PackedVector3Array()
					_go_home(a, f)
					a.speed = float(m.walk) if float(m.walk) > 0.0 else float(f.was_speed)
					# the globals' flRetreatSpeed: it goes home at that, at a run
					var runs: bool = float(stats.retreat.get("speed", 0.0)) > 0.0 and (a.player as AnimationPlayer).has_animation("run")
					if runs:
						a.speed = float(stats.retreat.speed)
					f.state = "home"
					f["home_for"] = 0.0
					ambient._play(a, "run" if runs else "walk")
				elif ways.acts(self, a, f, m, atk, gap, at, dt):
					f.erase("pace")
				elif gap <= float(atk.reach) and States.may_use(a, atk.get("controls", {})) and float(f.rest) <= 0.0 and (_through(atk) or not barred(a, at)):
					if not ways.ready(self, a, m, atk, at, dt):
						continue
					var to := at - node.position
					var aside := angle_difference(MonsterWays.yaw(node), atan2(to.y, to.x))      # (before it is turned to him)
					if (atk.get("windows", []) as Array).is_empty() and Vector2(to.x, to.y).length() > 1e-3:
						ambient._face(a, Vector3(to.x, to.y, 0).normalized())
					var player: AnimationPlayer = a.player
					if atk.has("others"):
						var other := _one_of(atk, gap, aside, float(a.get("life", 1.0)) / maxf(1e-3, float(a.get("life_max", 1.0))))
						if player.has_animation(step_slot(String(other.slot), other.get("steps", []), 0)):
							atk = other
					var length := float(atk.clip_length)
					var steps: Array = atk.get("steps", [])
					var slot := step_slot(String(atk.get("slot", "attack")), steps, 0)
					if player.has_animation(slot):
						player.play(slot, ClipAnim.blend(player, slot, 0.08))
						player.seek(0.0, true)
						if steps.is_empty():
							length = player.get_animation(slot).length
					f["since"] = 0.0
					f["steps"] = range(1, steps.size()).map(func(i): return [float(steps[i].at), step_slot(String(atk.slot), steps, i)])
					casts.begin(a, atk)
					BossPhases.begun(f, atk)
					if a.has("states") and int(atk.get("controls", {}).get("breaks", 0)) != 0:
						var off: Array = States.shake_off(a, int(atk.controls.breaks))
						if not off.is_empty():
							print("combat: %s frees %d: %s" % [String(atk.name), int(a.get("actor", -1)), ", ".join(off.map(func(k): return String(States.NAMES.get(k, str(k)))))])
					f.state = "swing"
					f.erase("pace")
					f.atk = atk
					f["aim"] = at
					f.erase("next")
					if float(atk.get("cooldown", 0.0)) > 0.0:
						if not f.has("cool"):
							f.cool = {}
						f.cool[int(atk.power)] = float(atk.cooldown)
					ways.begins(self, a, f, atk, at)
					f.t = float(atk.recover) if float(atk.recover) > 0.0 else length
					f.blow = float(atk.hit_at) if float(atk.hit_at) >= 0.0 else length * Rules.num("fight.blow_at", 0.5)   # ours: the middle, for a clip with no contact frame
					f.erase("later")
					if Rules.flag("fight.later_payloads", true) and not (atk.get("later", []) as Array).is_empty():
						f["later"] = (atk.later as Array).map(func(l): return {"left": float(f.blow) + float(l.after), "blow": (atk as Dictionary).merged(l, true)})
						f.t = maxf(float(f.t), float(f.later[-1].left) + 0.05)      # it is not free before its last one
				elif States.held(a) or (gap <= float(atk.reach) and (_through(atk) or not barred(a, at))):
					_stand(a)
				else:
					f.repath -= dt
					if f.repath <= 0.0 and _places_left > 0 and not _shut_off(a, f, at):
						var way := _way(a, at)
						f.repath = REPATH if way.reached else maxf(REPATH, Rules.num("fight.repath_shut", 2.0))
						if way.reached:
							f.erase("shut")
						else:
							if not f.has("shut"):
								print("combat: %d has no way to the hero from %s to %s (%s, %d places); it goes as near as it can, %d points" % [int(a.get("actor", -1)),
									node.position.snapped(Vector3.ONE * 0.1), at.snapped(Vector3.ONE * 0.1), "cut short" if way.get("cut", false) else "closed", int(way.expanded), (way.path as PackedVector3Array).size()])
							f["shut"] = {"to": at, "from": node.position, "grid": _grid_no()}
					if a.path_i < (a.path as PackedVector3Array).size():
						MonsterWays.run(self, a, f, m, gap, States.pace(a, stats.numbers_of_states()) * MonsterCasts.times(a, "pace"), dt, atk)
					else:
						ambient._play(a, "idle")
	if strangers and not (busy.is_valid() and busy.call()):      # asked for, so that the job under way ends sooner
		meet_waiting()


# The next phase of the clip, when its time has come.
func _next_step(a: Dictionary, f: Dictionary, dt: float) -> void:
	f["since"] = float(f.get("since", 0.0)) + dt
	var steps: Array = f.get("steps", [])
	while not steps.is_empty() and float(f.since) >= float(steps[0][0]):
		var slot: String = steps.pop_front()[1]
		if (a.player as AnimationPlayer).has_animation(slot):
			(a.player as AnimationPlayer).play(slot, ClipAnim.blend(a.player, slot, 0.08))
			(a.player as AnimationPlayer).seek(0.0, true)


# Ours: a far attack (reach from fight.ranged_from: a bow, a bolt) leaves at the clip's contact frame and lands after its missile's
# flight, the gap at that moment at fight.projectile_speed m/s (no record read says how fast it is; which actor it is: missiles.gd).
# The monster does not wait for it: one that falls or reels meanwhile has shot all the same.
var _flying := []      # [{left, a, blow, aim}]

# (`at`: where the one it fights stands; `foe`: his entry, {} for the hero)
func _gap(a: Dictionary, at: Vector3, foe := {}) -> float:
	var his: float = float(foe.get("radius", 0.0)) if not foe.is_empty() else float(hero.get("radius")) if "radius" in hero else 0.0
	return Reach.apart((a.node as Node3D).position, at) - float(a.get("radius", 0.0)) - his


func _let_go(a: Dictionary, blow: Dictionary, aim: Vector3, at: Vector3, hero_alive: bool, foe := {}) -> void:
	var gap := _gap(a, at, foe)
	if float(blow.reach) < Rules.num("fight.ranged_from", 3.0) or blow.has("cast"):
		_land(a, blow, aim, at, hero_alive, foe)
	elif hero_alive and gap <= float(blow.reach) and (_through(blow) or not barred(a, at)):
		_flying.append({"left": loose(a, blow, foe.node if not foe.is_empty() else hero, gap), "a": a, "blow": blow, "aim": aim, "foe": foe})


## `a` lets a blow go at `to` (a node), `gap` m off: s until it is there, 0 for one struck by hand. Its missile is seen meanwhile.
func loose(a: Dictionary, blow: Dictionary, to, gap: float) -> float:
	if float(blow.reach) < Rules.num("fight.ranged_from", 3.0):
		return 0.0
	var told := float((blow.get("missile", {}) as Dictionary).get("speed", 0.0))
	var seconds := maxf(0.0, gap) / maxf(1.0, told if told > 0.0 else Rules.num("fight.projectile_speed", 20.0))
	if to is Node3D:
		missiles.send(ambient, blow.get("missile", {}), a.node, to, seconds)
	return seconds


# Whether walls do not stop its missile (missiles.gd way_of).
static func _through(blow: Dictionary) -> bool:
	return (blow.get("missile", {}) as Dictionary).get("through", false)


func _land(a: Dictionary, blow: Dictionary, aim: Vector3, hero_at: Vector3, hero_alive: bool, foe := {}) -> void:
	# OURS (fight.area_from, fight.area_radius): a heavy blow from afar (the bone wall, 0.2 of the monster's
	# measure, reach 30 m) falls where the hero stood as it began: who has left that place is not hit
	var left_it: bool = float(blow.reach) >= Rules.num("fight.ranged_from", 3.0) and float(blow.scalar) >= Rules.num("fight.area_from", 0.1) \
			and hero_at.distance_to(aim) > Rules.num("fight.area_radius", 3.0)
	var lands: bool = hero_alive and _gap(a, hero_at, foe) <= float(blow.reach) and not left_it
	var wall: bool = lands and not _through(blow) and barred(a, hero_at)
	if (not lands or wall) and float(blow.reach) >= Rules.num("fight.ranged_from", 3.0):
		missiles.ended(ambient, blow.get("missile", {}), _bar_at if wall else aim if left_it else hero_at, "scene" if wall else "expired")
	if lands and not wall:
		if foe.is_empty() or blow.has("cast"):
			_blow(a, blow)
		else:      # OURS: he bears it. No record read says what life one who goes with the hero has, nor what becomes of him
			print("combat: %d strikes %d, who goes with the hero, with %s" % [int(a.get("actor", -1)), int(foe.get("actor", -1)), String(blow.name)])
			a["struck_ally_with"] = blow
			MonsterCasts.impact(foe, int(blow.get("impact", -1)))
			HitLooks.put(foe, blow, (a.node as Node3D).position, (foe.node as Node3D).position)
			ally_struck.emit(foe, a)


func _fly(dt: float, hero_at: Vector3, hero_alive: bool) -> void:
	if _flying.is_empty():
		return
	for s in _flying:
		s.left -= dt
	var here := _flying.filter(func(s): return float(s.left) <= 0.0)
	_flying = _flying.filter(func(s): return float(s.left) > 0.0) if hero_alive else []
	for s in here:
		if s.a.get("dead", false) and (s.blow.get("missile", {}) as Dictionary).get("his", false):      # (it ended with him)
			continue
		if is_instance_valid(s.a.get("node")) and (s.foe.is_empty() or _stands_by(s.foe)):
			_land(s.a, s.blow, s.aim, hero_at if s.foe.is_empty() else (s.foe.node as Node3D).position, hero_alive and ("life" not in hero or float(hero.life_max) <= 0.0 or float(hero.life) > 0.0), s.foe)


# ---- whom a monster fights ----
# The hero, or one who goes with him and fights (followers.gd). The records only point at the answer: ptMonsterData's
# eAITargetStyleNormal is a number without a name (9 on the skeleton's archer), its gbidAITargetingStyleNormal is of balance
# type 42 and its arAIBehaviors of group 3, neither of which the client has (docs/11_helper_tables.md BT2, DT5). So OURS throughout: once in
# fight.target_every s the nearest, where one who goes with the hero counts fight.target_ally_extra m farther, who struck
# it in the last fight.target_struck_for s fight.target_struck m nearer and the one it is at fight.target_keep m nearer;
# only the hero while he is farther than fight.target_hero_within m.
signal ally_struck(ally: Dictionary, by: Dictionary)
var _allies_out := []      # the entries of those who go with the hero and fight
var _allies_in := 0.0

func _allies_look(dt: float) -> void:
	_allies_in -= dt
	if _allies_in <= 0.0:
		_allies_in = 0.25
		_allies_out = ambient.actors.filter(_stands_by) if Rules.flag("fight.target_allies", true) and Rules.flag("followers.fight", true) else []


func _stands_by(a: Dictionary) -> bool:
	return (a.get("with_hero", false) or a.get("guarded", false) or int(a.get("team", -1)) == Stats.TEAM_ALLIES) and not a.get("dead", false) and not a.get("held", false) and is_instance_valid(a.get("node")) and (a.node as Node3D).visible \
		and (a.get("guarded", false) or not (a.get("ally", {}) as Dictionary).get("blows", []).is_empty()) and not ActorFields.unseen(stats.facts(int(a.get("actor", -1))))


## A blow of `by` (the entry of one who goes with the hero, {} the hero) reached the monster: it may turn on him.
func struck(a: Dictionary, by := {}) -> void:
	ways.struck(a, monster(int(a.get("actor", -1))))
	if by.is_empty():
		_calm = 0.0
	a["struck"] = [Time.get_ticks_msec(), (by.node as Node).get_instance_id() if not by.is_empty() and is_instance_valid(by.get("node")) else 0]


## Whether one of the hero's side who chooses a foe `d` m from himself takes this one before nearer ones: it fights and brings others
## into the fight (monster_casts.gd brings). OURS, fight.callers_first m.
func comes_first(a: Dictionary, d: float) -> bool:
	if d > Rules.num("fight.callers_first", 14.0) or not (a.get("fight") is Dictionary) or String(a.fight.state) in ["idle", "home", "dead"] or not met(int(a.get("actor", -1))):
		return false
	return MonsterCasts.brings(a, monster(int(a.actor)))


func _foe_of(a: Dictionary, f: Dictionary, hero_at: Vector3, hero_alive: bool, dt: float) -> Dictionary:
	var now: Dictionary = f.get("foe", {})
	if not now.is_empty() and not _stands_by(now):
		f.erase("foe")
		f["choose_in"] = 0.0
		now = {}
		if String(f.state) == "swing":      # its blow was his
			f.state = "chase"
			f.repath = 0.0
	if not (String(f.state) in ["idle", "chase"]) or (a.has("arena") and not bool(a.arena.awake)):
		return now
	var by: Dictionary = a.get("taunted_by", {})
	if not by.is_empty() and States.taunted(a) and _stands_by(by):      # "Taunt": it goes for the one who taunts it
		if not is_same(by, now):
			f["foe"] = by
			f.erase("next")
			f.repath = 0.0
			print("combat: %d is taunted by %d" % [int(a.get("actor", -1)), int(by.get("actor", -1))])
		return by
	f["choose_in"] = float(f.get("choose_in", 0.0)) - dt
	if float(f.choose_in) > 0.0:
		return now
	f.choose_in = Rules.num("fight.target_every", 1.0)
	var best := {}
	if not _allies_out.is_empty() and hero_alive and _gap(a, hero_at) <= Rules.num("fight.target_hero_within", 24.0):
		var last: Array = a.get("struck", [0, -1])
		var from := int(last[1]) if Time.get_ticks_msec() - int(last[0]) < Rules.num("fight.target_struck_for", 5.0) * 1000.0 else -1
		var least := INF
		for o in [{}] + _allies_out:
			if not o.is_empty() and not _stands_by(o):
				continue
			var at: Vector3 = hero_at if o.is_empty() else (o.node as Node3D).position
			var far := _gap(a, at, o) + (0.0 if o.is_empty() else Rules.num("fight.target_ally_extra", 2.0))
			if from == (0 if o.is_empty() else (o.node as Node).get_instance_id()):
				far -= Rules.num("fight.target_struck", 4.0)
			if String(f.state) == "chase" and is_same(o, now) or (o.is_empty() and now.is_empty() and String(f.state) == "chase"):
				far -= Rules.num("fight.target_keep", 2.0)
			if barred(a, at):
				far += 1000.0
			if far < least:
				least = far
				best = o
	if not is_same(best, now) and not (best.is_empty() and now.is_empty()):
		f.erase("next")      # (the blow was drawn for the other's distance)
		f.repath = 0.0
		if String(f.state) == "chase":
			print("combat: %d turns on %s" % [int(a.get("actor", -1)), "the hero" if best.is_empty() else "%d, who goes with him" % int(best.get("actor", -1))])
	if best.is_empty():
		f.erase("foe")
	else:
		f["foe"] = best
	return best


# ---- closed doors ----
# A closed door stands between `a` and the place `to`: neither notices or strikes the other through it (a door is as thick
# as its body, ambient's radius). The closed doors are looked up once in fight.doors_every seconds.
var _doors := []
var _doors_at := -1000.0

# So does a wall: solid in the walk grid from 1 to 2.5 m over the line between them. PowerDefinition has a field for it,
# eLOSCheck, that does not tell them apart (-1 on most powers of the classes, 0 on the monsters' blows and on passives, 1 on one
# of 451 looked at). OURS, then (rule fight.walls); asked once in WALL_EACH s of each.
const WALL_EACH := 0.3
func _walled(a: Dictionary, to: Vector3) -> bool:
	var store = ambient.get("storage")
	if a.has("box") or store == null or not store.has_method("nav_column") or not Rules.flag("fight.walls", true):
		return false
	var now := Time.get_ticks_msec()
	var kept: Dictionary = a.get("walled", {})
	if not kept.is_empty() and now - int(kept.at) < WALL_EACH * 1000.0 and (kept.to as Vector3).distance_to(to) < 1.0:
		return kept.is
	var from: Vector3 = (a.node as Node3D).position
	var n := int(Vector2(from.x - to.x, from.y - to.y).length() / 0.5)
	var wall := false
	var where := to
	# (not within its own body: a big one may lean into a wall)
	for i in range(1 + int(float(a.get("radius", 0.0)) / 0.5), n):
		if store.nav_column(from.lerp(to, float(i) / n) + Vector3(0, 0, 1.0), 0, 2) == "###":
			wall = true
			where = from.lerp(to, float(i) / n)
			break
	a["walled"] = {"at": now, "to": to, "is": wall, "where": where}
	return wall


# Whether the line between two places, seen from above, runs through a body's box ({"at", "x", "y", "half"}, ambient.gd _box_on).
static func crosses(box: Dictionary, from: Vector3, to: Vector3) -> bool:
	return BoxWay.crosses(box, from, to)


var _bar_at := Vector3.ZERO      # where what barred the last one asked for stands
func barred(a: Dictionary, to: Vector3) -> bool:
	if _walled(a, to):
		_bar_at = a.walled.get("where", to)
		return true
	for w in traits.boxes():      # (those a trait put down: monster_traits.gd)
		if absf((w.at as Vector3).z - (a.node as Node3D).position.z) <= 3.0 and crosses(w.box, (a.node as Node3D).position, to):
			_bar_at = w.at
			return true
	var now := Time.get_ticks_msec() * 0.001
	if now - _doors_at > Rules.num("fight.doors_every", 0.5):
		_doors_at = now
		_doors = ambient.actors.filter(func(d): return d.get("door", false) and not d.get("opened", false) and float(d.get("radius", 0.0)) > 0.0 and is_instance_valid(d.get("node")))
	if _doors.is_empty():
		return false
	var from: Vector3 = (a.node as Node3D).position
	for d in _doors:
		if d.get("opened", false) or not is_instance_valid(d.node):
			continue
		var at: Vector3 = (d.node as Node3D).position
		if absf(at.z - from.z) > 3.0:
			continue
		_bar_at = at
		if d.has("box"):
			if crosses(d.box, from, to):
				return true
			continue
		var c := Vector2(at.x, at.y)
		if Geometry2D.get_closest_point_to_segment(c, Vector2(from.x, from.y), Vector2(to.x, to.y)).distance_to(c) < float(d.radius):
			return true
	return false


# ---- the monsters' ways ----
# All of it ours. A search is held to fight.way_places places, and once so many were gone through in a frame the other
# monsters ask in the next ones. That nothing leads to the hero is kept till he has moved by 1 m, the monster has (once
# it is as near as it can come), or the walk grid is another: a goal that is closed sends a search over all the ground.
var _places_left := 0


func _grid_no() -> int:
	var store = ambient.get("storage")
	return int(store.nav_version()) if store != null and store.has_method("nav_version") else 0


func _way(a: Dictionary, to: Vector3) -> Dictionary:
	var way: Dictionary = ambient.way_near((a.node as Node3D).position, to, int(Rules.num("fight.way_places", 4000)))
	_places_left -= int(way.expanded)
	if (way.path as PackedVector3Array).size() < 2 and not way.get("cut", false):
		# it stands off the walk grid: a slope, a ledge
		var from: Vector3 = (a.node as Node3D).position
		var down = _off_slope(ambient.get("storage"), from)
		if down != null:
			way = ambient.way_near(down, to, int(Rules.num("fight.way_places", 4000)))
			_places_left -= int(way.expanded)
			if (way.path as PackedVector3Array).is_empty() and way.reached:
				way.path = PackedVector3Array([down])
			if not (way.path as PackedVector3Array).is_empty():
				way.path = PackedVector3Array([from]) + (way.path as PackedVector3Array)
	if not traits.boxes().is_empty() and not (way.path as PackedVector3Array).is_empty():
		var store = ambient.get("storage")
		var round_it := BoxWay.around(way.path, traits.boxes().map(func(w): return w.box), float(a.get("radius", 0.45)),
			func(p: Vector3, q: Vector3) -> bool: return true if store == null or not store.has_method("nav_straight") or store.nav_straight(p, q) else false)
		way.path = round_it.path
		way.reached = way.reached and round_it.whole
	a.path = way.path
	a.path_i = 1
	return way


# The nearest place of the walk grid one that stands off it can step to, null when there is none. The grid has no place on
# steep ground, and a search from there starts at the column beside, which may lie more than a metre lower: such a way
# is refused (hero_way.gd START_RISE). OURS: up to fight.slope_reach m aside, no steeper than fight.slope_steep (rise over run,
# with a metre to spare), so that a roof or the floor below is not taken.
static func _off_slope(grid, from: Vector3):
	if grid == null or not grid.has_method("nav_floor"):
		return null
	var most := Rules.num("fight.slope_reach", 4.0)
	var r := 0.0
	while r <= most:
		var best = null
		for k in (1 if r == 0.0 else 16):
			var f = grid.nav_floor(from + Vector3(r, 0, 0).rotated(Vector3(0, 0, 1), TAU * k / 16.0), 0)
			if f != null and absf(f.z - from.z) <= 1.0 + r * Rules.num("fight.slope_steep", 1.5) and (best == null or absf(f.z - from.z) < absf(best.z - from.z)):
				best = f
		if best != null:
			return best
		r += 0.5
	return null


func _shut_off(a: Dictionary, f: Dictionary, to: Vector3) -> bool:
	if not f.has("shut"):
		return false
	var s: Dictionary = f.shut
	return s.grid == _grid_no() and (s.to as Vector3).distance_to(to) < 1.0 \
		and (a.path_i < (a.path as PackedVector3Array).size() or (s.from as Vector3).distance_to((a.node as Node3D).position) < 1.0)


# Home, by stretches where the way is longer than a search is held to. When a stretch brings it no nearer (1 m), its
# place is from now on where it stands: else it would turn on the hero and let go of him again, a search each time.
func _go_home(a: Dictionary, f: Dictionary) -> void:
	if _places_left <= 0:
		return   # in the next frame
	var at: Vector3 = (a.node as Node3D).position
	var left := at.distance_to(f.home)
	if float(f.home_left) < INF and left > float(f.home_left) - 1.0:
		print("combat: %d has no way home from %s to %s; it stays" % [int(a.get("actor", -1)), at.snapped(Vector3.ONE * 0.1), (f.home as Vector3).snapped(Vector3.ONE * 0.1)])
		f.home = at
		f.home_left = 0.0
		return
	var way := _way(a, f.home)
	f.home_left = 0.0 if way.reached else left


func _blow(a: Dictionary, atk: Dictionary) -> void:
	var curse: bool = String(atk.get("cast", "")) == "curse"
	if atk.has("does"):
		traits.cast(self, a, atk.does)
		return
	if atk.has("cast") and not curse:
		casts.cast(self, a, atk)
		return
	var level: int = Stats.monster_level(int(hero.get("level")) if "level" in hero else 1)
	var state := state_with(a)
	# OURS (fight.evade_dodges): a blow that lands while he evades (the power's 0.4 s) misses. The power's record has no such
	# word (bInvulnerableDuring and the like are 0); it counts as a dodge.
	if Time.get_ticks_msec() < _safe_until:
		return
	if hero.has_method("evades_blows") and hero.evades_blows():
		print("combat: the hero evades %s of %d" % [String(atk.name), int(a.get("actor", -1))])
		_tell("dodge", {}, state, a)
		hero_dodged.emit(a)
		return
	var dodge: float = stats.dodge_chance(level, state.near)
	if dodge > 0.0 and rng.randf() < dodge:   # nothing is drawn without a chance, nor below
		print("combat: the hero dodges %s of %d (chance %.3f)" % [String(atk.name), int(a.get("actor", -1)), dodge])
		_tell("dodge", {}, state, a)
		hero_dodged.emit(a)
		return
	if curse:      # it does no damage, it only lays
		print("combat: %d casts %s on the hero" % [int(a.get("actor", -1)), String(atk.name)])
		_lay_on_hero(a, atk, level, state)
		return
	var through: float = stats.let_through(level, int(atk.get("damage_type", 0)), state)
	var block: float = stats.block_chance()
	if block > 0.0 and rng.randf() < block:
		through *= 1.0 - float(stats.block_share(level))
		print("combat: the hero blocks %s, %.0f %% of it" % [String(atk.name), 100.0 * float(stats.block_share(level))])
		_tell("block", {}, state, a)
	var damage: float = stats.monster_damage(float(atk.scalar), level) * stats.blow_share(int(a.get("actor", -1))) * MonsterCasts.times(a, "blow") * through * States.weakened(a)
	if States.of(on_hero).has("vulnerable"):      # (the globals' flVulnerableDamageBonus, as on a foe)
		damage *= 1.0 + float(stats.state_numbers.vulnerable)
	if Rules.flag("fight.monster_spread", true):      # the payload's own spread, else the globals' flDefaultDamageVariance
		var spread := float(atk.get("spread", -1.0))
		damage *= 1.0 + (spread if spread >= 0.0 else float(stats.damage_variance)) * _rng.randf_range(-1.0, 1.0)
	# what a critical blow of a foe adds is the globals' (flMonsterCritDamageScalar); its chance is OURS (fight.foe_crit), for nothing tells it
	if rng.randf() < Rules.num("fight.foe_crit", 0.0):
		damage *= 1.0 + float(stats.foe_crit)
		print("combat: a critical blow of %d, x%.2f" % [int(a.get("actor", -1)), 1.0 + float(stats.foe_crit)])
	zones.acts(self, a)      # a curse on it answers its blow
	if guard.has("immune"):
		print("combat: %s of %d does nothing to the hero: he is immune" % [String(atk.name), int(a.get("actor", -1))])
		return
	if godmode() == GOD_WHOLE:
		damage = 0.0
	elif mercenaries != null and mercenaries.saves(self, a, damage):
		damage = 0.0
	elif godmode() == GOD_OFF:
		if MonsterTraits.breaks(a) > 1.0:
			guard.takes(minf(guard.barrier(), damage * (MonsterTraits.breaks(a) - 1.0)))
		damage = guard.takes(damage)      # his barriers first
	var had: float = float(hero.get("life")) if "life" in hero else 0.0
	if "life" in hero and had > 0.0 and godmode() == GOD_OFF:
		hero.set("life", maxf(1.0 if guard.has("undying") else 0.0, had - damage))
	print("combat: %d hits the hero with %s for %.1f, life %.0f of %.0f" % [int(a.get("actor", -1)), String(atk.name), damage,
		float(hero.get("life")) if "life" in hero else -1.0, float(hero.get("life_max")) if "life_max" in hero else -1.0])
	_tell("hurt", {"damage_type": int(atk.get("damage_type", 0)), "part": minf(had, damage) / maxf(1.0, float(hero.get("life_max")) if "life_max" in hero else 1.0)}, state, a)
	MonsterCasts.impact(on_hero, int(atk.get("impact", -1)))
	if damage > 0.0 or godmode() != GOD_OFF:
		HitLooks.put(on_hero, atk, (a.node as Node3D).position, (hero as Node3D).position if hero is Node3D else Vector3.INF)
	_calm = 0.0
	MonsterCasts.impact(on_hero, int(stats.fight_numbers.get("hit_effect", -1)))      # (the globals' snoLocalPlayerHitEffect, at every blow)
	var hits: Dictionary = (atk.get("missile", {}) as Dictionary).get("hits", {})
	if int(hits.get("target", -1)) != int(atk.get("impact", -1)):      # (what the power's missile shows on the one it strikes)
		MonsterCasts.impact(on_hero, int(hits.get("target", -1)), float(hits.get("seconds", 0.0)))
	a["blow_sounds"] = atk.get("sounds", {})      # (clip_sound.gd)
	hero_hurt.emit(damage, a)
	if had > 0.0 and float(hero.get("life")) <= 0.0:
		_hero_falls(a)
	elif had > 0.0:
		_lay_on_hero(a, atk, level, state)
		if a.has("traits"):
			traits.struck(self, a)
		HeroEffects.thorns(self, a)


# The hero's death and return. OURS throughout (the game's server decides both; the client
# holds the clip and, for the gear, GlobalData.flDurabilityLossPercent, taken by vendors.gd
# wear() which the play scene calls on `hero_died`):
#   - he falls: his death clip plays (scenes.gd loads it by stats.death_key from his anim sets),
#     keys and clicks do nothing (hero.gd `down`), the monsters let go and walk home (tick);
#   - after fight.revive_seconds he stands again with fight.revive_life of his life, at the
#     place he had when the scene began (fight.revive_at_start) or where he fell.
# HYPOTHESIS, the game's own: a "revive at checkpoint" prompt, the checkpoint set by the server, and
# monsters that keep their wounds; none of these is read here.
var _hero_down := -1.0          # s until he rises; < 0: he stands
var _hero_was_controlled := true
var _revive_at := Vector3.ZERO
func _hero_falls(by: Dictionary = {}) -> void:
	_hero_down = Rules.num("fight.revive_seconds", 5.0)
	powers.clear(stats)
	guard.clear()
	summons.clear()
	zones.clear()
	stacks.clear()
	way.clear()
	runes.clear()
	States.clear(on_hero)
	on_hero.erase("shows")
	on_hero.erase("to_show")
	_bind_hero()
	if "attack_target" in hero:
		hero.set("attack_target", null)   # the foe a click named is let go
	if "down" in hero:
		_hero_was_controlled = bool(hero.get("controlled")) if "controlled" in hero else true
		hero.set("down", true)
		if "attacking" in hero:
			hero.set("attacking", 0.0)
		if "path" in hero:
			hero.set("path", PackedVector3Array())
		if hero.has_method("_play"):
			hero.call("_play", "death")
	# his body to physics, where his death's effects say so and his bones have solids (the
	# meta "fall", scenes.gd; ragdoll.gd). The push is away from the one that felled him; the
	# floor is the walk grid's.
	var fall: Dictionary = hero.get_meta("fall", {}) if hero is Node else {}
	if not fall.is_empty() and "model" in hero and is_instance_valid(hero.get("model")):
		var model: Node3D = hero.get("model")
		var skels := model.find_children("*", "Skeleton3D", true, false)
		var up: Transform3D = hero.get("up") if "up" in hero else Transform3D.IDENTITY
		var push := Vector3.ZERO
		if is_instance_valid(by.get("node")):
			push = up.basis * ((hero as Node3D).position - (by.node as Node3D).position)
		var store = hero.get("storage") if "storage" in hero else null
		var ground := func(at: Vector3):
			var f = store.nav_floor(up.affine_inverse() * at + Vector3(0, 0, 0.25), 0) if store != null else null
			return up * (f as Vector3) if f is Vector3 else null
		if not skels.is_empty():
			var n: int = Ragdoll.start(skels[0], fall.ragdoll, fall.get("physics", {}), push, fall.get("fx", {}), model.global_position, {"ground": ground})
			print("combat: the hero falls by physics: %d bodies of %d bones" % [n, (skels[0] as Skeleton3D).get_bone_count()])
			if n > 0 and hero.get("player") != null and is_instance_valid(hero.get("player")):
				(hero.get("player") as AnimationPlayer).pause()
	print("combat: the hero falls; he rises in %.0f s" % _hero_down)
	hero_died.emit()


func _hero_rises() -> void:
	_hero_down = -1.0
	powers.clear(stats)
	guard.clear()
	summons.clear()
	zones.clear()
	stacks.clear()
	way.clear()
	if "life_max" in hero:
		hero.set("life", maxf(1.0, float(hero.get("life_max")) * Rules.num("fight.revive_life", 1.0)))
	if Rules.flag("fight.revive_at_start", true) and "position" in hero:
		hero.position = _revive_at
	if "model" in hero and is_instance_valid(hero.get("model")):
		Ragdoll.clear(hero.get("model"))   # his bones are the clips' again
	if "down" in hero:
		hero.set("down", false)
		if hero.has_method("_play"):
			hero.call("_play", "idle")
	_foes_back()
	print("combat: the hero rises at %s with life %.0f" % [hero.position if "position" in hero else Vector3.ZERO, float(hero.get("life")) if "life" in hero else 0.0])
	hero_revived.emit()


# OURS (fight.foes_back; in the game the server resets them): those who were after the fallen hero stand in their places
# again, and he cannot be hurt for fight.revive_safe s.
var _safe_until := 0
func _foes_back() -> void:
	_safe_until = Time.get_ticks_msec() + int(Rules.num("fight.revive_safe", 3.0) * 1000.0)
	if not Rules.flag("fight.foes_back", true):
		return
	var n := 0
	for a in ambient.actors:
		if not (a.get("fight") is Dictionary) or a.get("dead", false) or not is_instance_valid(a.get("node")) or not (a.fight.get("home") is Vector3):
			continue
		var f: Dictionary = a.fight
		if not (String(f.get("state", "idle")) in ["chase", "swing", "hit", "home"]) and f.home == f.born:
			continue
		f.erase("foe")
		f.home = f.born      # (one that had found no way back has another for a while)
		(a.node as Node3D).position = f.home
		a.path = PackedVector3Array()
		a.path_i = 0
		f.state = "idle"
		f.blow = -1.0
		a.walk = f.get("was_walk", false)
		a.speed = f.get("was_speed", a.get("speed", 1.2))
		ambient._play(a, "idle")
		n += 1
	if n > 0:
		print("combat: %d foes are back in their places" % n)


# The body: left lying while "t" runs, then its meshes fade (GeometryInstance3D.transparency)
# over the fade time and the node is hidden. Ours: the fade as a plain transparency (the
# game's own way of dissolving a corpse is not read).
# A champion, an elite and a super elite are bigger than their kind and stand in their aura (the globals' fl…MonsterSizeScalar
# and sno…EffectGroup). The rank is its spawner's, or the one its record fixes.
func _look_of_rank(a: Dictionary) -> void:
	a["ranked"] = true
	var of: Dictionary = stats.rank_looks.get(int(a.get("rank", monster(int(a.get("actor", -1))).get("rarity", 0))), {})
	if of.is_empty() or a.get("dead", false) or not Rules.flag("fight.rank_looks", true):
		return
	var by := float(of.size)
	if by > 0.0 and not is_equal_approx(by, 1.0):
		a["scale"] = (a.get("scale", Vector3.ONE) as Vector3) * by
		(a.node as Node3D).basis = (a.node as Node3D).basis.scaled(Vector3.ONE * by)
		a["radius"] = float(a.get("radius", 0.0)) * by
	if int(of.group) > 0:
		(a.get_or_add("shows", {}) as Dictionary)["fx%d" % int(of.group)] = {"left": INF, "clip": false}


# How far from its place a monster follows: the globals' flRetreatRadius, in a dungeon flDungeonRetreatRadiusOverride; the
# rule fight.leash, when it is not 0, in their place; a world boss (ptMonsterData.bIsWorldBoss) flWorldBossRetreatRadiusOverride.
# One whose ptMonsterData.bDoesRetreat is 0 (bosses, minibosses, traps) never lets go for the distance: a HYPOTHESIS from who has it.
# (Those for camps and events are not told apart: docs/10_actors.md.) `m`: what monster() gives of it.
func _leash(m := {}) -> float:
	if not m.get("retreats", true) and Rules.flag("fight.some_never_retreat", true):
		return INF
	if LEASH > 0.0:
		return LEASH
	if m.get("world_boss", false) and float(stats.retreat.get("world_boss", 0.0)) > 0.0:
		return float(stats.retreat.world_boss)
	var view: Node = ambient._view() if ambient != null and ambient.has_method("_view") else null
	var inside: bool = view != null and is_instance_valid(view) and String(view.get("dungeon_file") if view.get("dungeon_file") != null else "") != ""
	var far := float(stats.retreat.get("dungeon" if inside else "radius", 0.0))
	return far if far > 0.0 else 30.0


# Whether it gives its target up: for the globals' flTargetAbandonTime (a boss: flBossTargetAbandonTime) it had it out of its notice (fight.aggro),
# or behind something no way leads round, without coming nearer or being struck. HYPOTHESIS: the record has the times alone; that it is
# this they count is ours to say, and how much nearer starts it anew is OURS (fight.abandon_nearer). Not one of a placed fight, nor one called.
func _abandons(a: Dictionary, f: Dictionary, m: Dictionary, atk: Dictionary, gap: float, at: Vector3, dt: float) -> bool:
	var most := float(stats.retreat.get("boss_abandon" if int(a.get("rank", m.get("rarity", 0))) == Stats.RANK_BOSS else "abandon", 0.0))
	if most <= 0.0 or a.has("arena") or a.has("summoned_by") or not Rules.flag("fight.gives_up", true):
		return false
	var shut: bool = f.has("shut") and barred(a, at)
	var struck := int(a.get("struck", [0])[0])
	if States.held(a) or not shut and gap <= maxf(AGGRO, float(atk.get("reach", 0.0))):
		f.erase("lost")
		return false
	if not f.has("lost") or gap < float(f.lost.least) - Rules.num("fight.abandon_nearer", 0.5) or struck != int(f.lost.struck):
		f["lost"] = {"least": gap, "struck": struck, "for": 0.0}
		return false
	f.lost["for"] += dt
	if float(f.lost["for"]) <= most:
		return false
	print("combat: %d gives the hero up after %.0f s, %.1f m off" % [int(a.get("actor", -1)), most, gap])
	return true


func _corpse(a: Dictionary, dt: float) -> void:
	var f: Dictionary = a.fight
	if float(f.t) > 0.0:
		f.t -= dt
		return
	if float(f.fade) <= 0.0:
		return   # an actor with no fade time keeps its body
	f.fade_left -= dt
	var k := clampf(1.0 - float(f.fade_left) / float(f.fade), 0.0, 1.0)
	for mi in (a.node as Node3D).find_children("*", "GeometryInstance3D", true, false):
		(mi as GeometryInstance3D).transparency = k
	if float(f.fade_left) <= 0.0:
		(a.node as Node3D).visible = false
		Ragdoll.clear(a.node)   # its physics goes with it
		print("combat: the body of %d is gone" % int(a.get("actor", -1)))
