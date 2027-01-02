# Life of the hero and of the scene's actors, from the game's records.
#   globals (1360) ptContent[0].flHealthBase                  the base life (50)
#   LevelScaling (206158) rows by nLevel: flHPScalar           a player's life at that level
#                                         flMonsterHPScalar    a monster's
#   ActorDefinition.ptMonsterData[0].flHPScalarOverride        a monster's own times a plain one's life,
#                                    .flDamageScalarOverride   and blow (own_share). 4.75 and 1.33 are
#                                                              what a record says that says nothing
#                                                              (a warg, Vani): not applied
#                                    .fIsNPC                   a person, not to be hurt
# Ours: how they go together (base x the level's scalar): the game's
# formula is in its code; difficulty is not counted yet; a
# monster's level taken as the hero's (HYPOTHESIS: the game reads it from MonsterLevelCurves by the player's);
# NPCs taking no harm.
extends RefCounted

const Ranks = preload("res://viewer/ranks.gd")
const DungeonAffixes = preload("res://viewer/dungeon_affixes.gd")
const Rules = preload("res://viewer/rules.gd")
const HitLooks = preload("res://viewer/hit_looks.gd")
const PowerFields = preload("res://viewer/power_fields.gd")
const Controls = preload("res://viewer/controls.gd")
const Reading = preload("res://viewer/reading.gd")
const Globals = preload("res://viewer/globals.gd")
const Paragon = preload("res://viewer/paragon.gd")
const GameText = preload("res://viewer/game_text.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const CollisionFlags = preload("res://viewer/collision_flags.gd")
const GLOBALS := 1360
var rank_looks := {}      # rank (ranks.gd) -> {"group" its aura's effect group, "size" times its kind's}
var retreat := {}         # how a monster gives up: {"radius" m from its place, "dungeon" the same in a dungeon, "world_boss" a world boss's, "speed" m/s home,
                          # "teleport" s till it is put there, "abandon" s it follows one out of its reach, "boss_abandon" a boss}
var fight_numbers := {}   # {"radius" m (flCombatRadius), "over" s (flOutOfCombatTransitionTime), "slows" [light, medium, heavy], "hit_effect" the effect group on a hero struck,
                          # "rank_xp" rank -> times a plain one's experience}
const LEVEL_SCALING := 206158
const EXPERIENCE := 1309   # the balance table "ExperienceTable"

var storage
var health_base := 0.0
var _rows := {}      # nLevel -> row
static var _actors := {}    # actor SNO -> {npc, scalar, monster}; one for every Stats: the worker reads, the play asks


# The numbers of the globals and the tables are the same for every Stats: read by the first one, taken by the rest
# (the scene, the world's people and the worker's jobs make their own in the middle of the play).
static var _base := {}
static var _lock := Mutex.new()
const BASE := ["health_base", "damage_variance", "crit_damage", "foe_crit", "most_armor", "most_block", "most_attack_speed", "most_resistance", "most_less_wait",
	"hit_gap", "evade_zone", "state_numbers", "_tiers", "_rows", "_xp", "paragon_xp", "retreat", "rank_looks", "fight_numbers", "lucky"]


func _init(p_storage) -> void:
	storage = p_storage
	_lock.lock()
	if _base.is_empty():
		_read_base()
		if health_base > 0.0 and not _rows.is_empty() and not _xp.is_empty():      # else asked again by the next one
			for k in BASE:
				_base[k] = get(k)
	else:
		for k in BASE:
			set(k, _base[k])
	state_numbers = state_numbers.duplicate()
	_read_named_elements()
	_lock.unlock()


## Whether a record may be read here and now: the storage serves one thread at a time, so on the main thread not while
## the worker's job runs (read there more than once it took the game down).
static func may_read() -> bool:
	return Reading.may()


func _read_base() -> void:
	var g = JSON.parse_string(storage.record_json(GLOBALS))
	if g is Dictionary and g.get("ptContent") is Array and not (g.ptContent as Array).is_empty():
		health_base = float(g.ptContent[0].get("flHealthBase", 0.0))
		damage_variance = float(g.ptContent[0].get("flDefaultDamageVariance", 0.0))
		crit_damage = float(g.ptContent[0].get("flPlayerCritDamageScalar", 0.0))
		foe_crit = float(g.ptContent[0].get("flMonsterCritDamageScalar", 0.0))
		most_armor = float(g.ptContent[0].get("flMaxArmorReduction", 0.0))
		most_block = float(g.ptContent[0].get("flMaxBlockDamageReductionPercentCap", 0.0))
		most_attack_speed = float(g.ptContent[0].get("flAttackSpeedBonusPassiveCap", 1.0))
		most_resistance = float(g.ptContent[0].get("flMaxResistanceReduction", 0.0))
		var of: Dictionary = g.ptContent[0]
		Globals.take(of)
		most_less_wait = float(of.get("flCooldownReductionPercentageCap", 1.0))
		hit_gap = float(of.get("flResourceOnHitCooldown", 0.0))
		lucky = {"life": float(of.get("flProcHitpointsOnHitChance", 0.0)), "resource": float(of.get("flProcResourceOnHitChance", 0.0)), "chill": float(of.get("flChillProcAmount", 0.0)) / 100.0}
		evade_zone = float(of.get("flControllerEvadeZone", 0.0))
		retreat = {"radius": float(of.get("flRetreatRadius", 0.0)), "dungeon": float(of.get("flDungeonRetreatRadiusOverride", 0.0)),
			"world_boss": float(of.get("flWorldBossRetreatRadiusOverride", 0.0)), "speed": float(of.get("flRetreatSpeed", 0.0)), "teleport": float(of.get("flRetreatTeleportTime", 0.0)),
			"abandon": float(of.get("flTargetAbandonTime", 0.0)), "boss_abandon": float(of.get("flBossTargetAbandonTime", 0.0))}
		var slows: Dictionary = of.get("tSlowAmountSettings") if of.get("tSlowAmountSettings") is Dictionary else {}
		var struck = of.get("snoLocalPlayerHitEffect")
		fight_numbers = {"radius": float(of.get("flCombatRadius", 0.0)), "over": float(of.get("flOutOfCombatTransitionTime", 0.0)),
			"slows": ["flLight", "flMedium", "flHeavy"].map(func(k): return float(slows.get(k, 0.0))), "hit_effect": int(struck.get("sno", -1)) if struck is Dictionary else -1,
			"rank_xp": {Ranks.CHAMPION: float(of.get("flChampionMonsterXPScalar", 1.0)), Ranks.ELITE: float(of.get("flEliteMonsterXPScalar", 1.0)),
				Ranks.UNIQUE: float(of.get("flEliteMonsterXPScalar", 1.0)), Ranks.SUPER_ELITE: float(of.get("flSuperEliteMonsterXPScalar", 1.0)), Ranks.MINION: float(of.get("flMinionMonsterXPScalar", 1.0))}}
		for k in [[Ranks.CHAMPION, "snoChampionEffectGroup", "flChampionMonsterSizeScalar"], [Ranks.ELITE, "snoEliteEffectGroup", "flEliteMonsterSizeScalar"],
				[Ranks.UNIQUE, "snoEliteEffectGroup", "flEliteMonsterSizeScalar"], [Ranks.MINION, "snoMinionEffectGroup", ""],
				[Ranks.SUPER_ELITE, "snoEliteEffectGroup", "flSuperEliteMonsterSizeScalar"]]:      # (HYPOTHESIS: a unique elite as an elite; a super elite has no aura of its own there: the elite's)
			var aura = of.get(k[1])
			rank_looks[k[0]] = {"group": int(aura.get("sno", 0)) if aura is Dictionary else 0, "size": float(of.get(k[2], 1.0))}
		Controls.take_globals(of)
		for k in [["chill_least", "flMinChillSlowAmount"], ["chill_most", "flMaxChillSlowAmount"], ["chill_seconds", "flChillDuration"], ["freeze_seconds", "flFrozenDuration"],
				["vulnerable", "flVulnerableDamageBonus"], ["vulnerable_seconds", "flVulnerableDurationSeconds"]]:
			state_numbers[k[0]] = float(of.get(k[1], 0.0))
	var t = JSON.parse_string(storage.record_json(LEVEL_SCALING))
	if t is Dictionary and t.get("ptData") is Array and not (t.ptData as Array).is_empty():
		for r in t.ptData[0].get("tEntries", []):
			_rows[int(r.get("nLevel", 0))] = r
	var x = JSON.parse_string(storage.record_json(EXPERIENCE))
	if x is Dictionary and x.get("ptData") is Array and not (x.ptData as Array).is_empty():
		for r in x.ptData[0].get("tEntries", []):
			_xp.append(int(r.get("nDeltaXP", 0)) if r is Dictionary else 0)
	paragon_xp = Paragon.read_experience(storage)
	var d = JSON.parse_string(storage.record_json(DIFFICULTIES))
	if d is Dictionary and d.get("ptData") is Array and not (d.ptData as Array).is_empty():
		for r in d.ptData[0].get("tEntries", []):
			_tiers[int(r.get("nTier", 0))] = {"life": float(r.get("flMonsterHPScalar", 1.0)), "blow": float(r.get("flMonsterDamageScalar", 1.0))}
	Ranks.read(storage)
	print("stats: base life %s, %d levels" % [health_base, _rows.size()])


# Experience and levels, from
#   ExperienceTable (1309) ptData[0].tEntries[level - 1].nDeltaXP   what a hero of that level
#       needs for the next one (300 at level 1, 2250 at 2, 5000 at 3 ...); 0 on the row of the
#       last level (100), so the table itself says where levelling ends;
#   LevelScaling row flXPScalar: read, not applied (nDeltaXP / flXPScalar is a smooth curve,
#       353, 6353, 9353 ...; HYPOTHESIS: it scales what a level needs, not what a kill gives).
# Ours: what a kill gives. No experience stands on a monster's record, its family or the
# globals (only the rarities' scalars: flEliteMonsterXPScalar 6, flSuperEliteMonsterXPScalar 5, flChampionMonsterXPScalar 3,
# by which a plain one's is multiplied; flMinionMonsterXPScalar 2, by ranks.gd), and the award is
# the server's; so a plain monster of the hero's level gives the KILLS_FOR_LEVEL-th part of what
# that level needs. Quests name no experience either (their tFirstTimeReward.snoTrackedReward is
# empty in the prologue), so they give none here.
# ours (rules.gd fight.kills_for_level): kills of plain monsters that fill one level
var _xp: Array[int] = []        # by level - 1: nDeltaXP
func xp_to_next(level: int) -> int:
	return _xp[level - 1] if level >= 1 and level <= _xp.size() else 0


# The last level: the first whose row asks for nothing more, or the rule fight.level_cap when that
# comes first. HYPOTHESIS: 70. GlobalData holds an unnamed 70 beside the paragon points' number,
# and from row 70 on every level needs the same.
func level_cap() -> int:
	var last := maxi(1, _xp.size())
	for i in _xp.size():
		if _xp[i] <= 0:
			last = i + 1
			break
	return mini(last, Rules.whole("fight.level_cap", 70))


# From the last level on, experience counts towards paragon levels (paragon.gd earn).
var paragon_xp := PackedInt64Array()
func paragon_to_next(paragon_level: int) -> int:
	return Paragon.needed(paragon_level, paragon_xp)


func kill_xp(level: int, rank := 0) -> int:
	var times := float(fight_numbers.get("rank_xp", {}).get(rank, 1.0)) if Rules.flag("fight.rank_xp", true) else 1.0
	return int(ceil(float(xp_to_next(mini(level, level_cap()))) / Rules.num("fight.kills_for_level", 10.0) * times * (1.0 + DungeonAffixes.more("experience"))))


## The share a buff's slow takes of the pace as the globals have it (tCrowdControl.bUseGlobalSlowAmount: tSlowAmountSettings), -1 when the buff
## has its own (tSlowAmount). HYPOTHESIS: eGlobalSlowAmountType 0, 1, 2 are light, medium, heavy, in the order of their fields.
func slow_of(control: Dictionary) -> float:
	var slows: Array = fight_numbers.get("slows", [])
	if int(control.get("bUseGlobalSlowAmount", 0)) == 0 or slows.is_empty():
		return -1.0
	return float(slows[clampi(int(control.get("eGlobalSlowAmountType", 0)), 0, slows.size() - 1)])


func player_life(level: int) -> float:
	return health_base * float(_rows.get(level, {}).get("flHPScalar", 1.0))


## Whether an actor's record is a person nobody can hurt: ptMonsterData.fIsNPC, unless its eDefaultTeam is 19, the
## monsters' own. Over 508 records: 19 at 63 of 68 monsters and at 10 with fIsNPC, each a foe by its name
## (Monster_Frac_Prologue_Vani, NPC_QST_Step_Nonbeliever_Hostile); townsfolk have 0, those who fight at his side 1 or 2.
const TEAM_FOES := 19
const TEAM_ALLIES := 2      # those who fight at his side (the fighting ones among the story's people, NPC_QST_Lorath_Combat)

static func is_person(r: Dictionary) -> bool:
	var md = r.get("ptMonsterData")
	return md is Array and not md.is_empty() and md[0] is Dictionary and int(md[0].get("fIsNPC", 0)) != 0 and int(r.get("eDefaultTeam", 0)) != TEAM_FOES


## Whether an actor's record is a foe of the hero's: its eDefaultTeam is the monsters' own. Of 135 monsters taken at
## random all have it; the horses, dogs and cows of towns, mounts and companions have 0 or 1 without being fIsNPC, and
## the horses of Kyovashad could be killed.
static func is_foe(r: Dictionary) -> bool:
	var md = r.get("ptMonsterData")
	return md is Array and not md.is_empty() and md[0] is Dictionary and int(r.get("eDefaultTeam", 0)) == TEAM_FOES


## Persons by their records who are foes for a while (combat.gd turn_foe): actor -> true.
static var turned := {}


## What was read of an actor is read anew.
static func forget(actor: int) -> void:
	_lock.lock()
	_actors.erase(actor)
	_lock.unlock()


func _actor(actor: int) -> Dictionary:
	_lock.lock()
	var known = _actors.get(actor)
	_lock.unlock()
	if known == null:
		# "operable": DoorGizmoData.fGizmoPlayerOperable; "others": its fDisableNonFriendlyOperation 0; "reach":
		# flNPCInteractDistance, 0 without; "speaker": ptVOData's snoSpeaker; "radius": wcylBounds.wdRadius, -1 without (ambient.gd)
		var e := {"npc": false, "foe": false, "scalar": 1.0, "monster": false, "unread": true, "operable": true, "others": true, "reach": 0.0, "speaker": -1, "radius": -1.0}
		if actor > 0 and not may_read():
			return e
		var r = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
		if actor > 0 and not (r is Dictionary):
			e.erase("unread")
			return e   # an actor without a record: a thing, not a person nobody can hurt
		if r is Dictionary:
			if r.get("wcylBounds") is Dictionary:
				e.radius = float(r.wcylBounds.get("wdRadius", -1.0))
				var z = r.get("tScaleRange")      # how big it stands: [the least, what chance adds]
				if z is Array and not z.is_empty() and float(z[0]) > 0.0:
					e["size"] = float(z[0])
				var b = r.wcylBounds.get("wpBase")      # a body that stands beside its marker ("off"; ambient.gd place_of)
				if b is Array and b.size() == 3 and Vector2(b[0], b[1]).length() > maxf(float(e.radius), 0.5):
					e["off"] = Vector3(b[0], b[1], b[2])
			e["coll"] = CollisionFlags.of_actor(storage, r)      # whom he holds up, and who him
			var g = r.get("ptGizmoData")
			if g is Array and not (g as Array).is_empty() and g[0] is Dictionary:
				e.operable = int(g[0].get("fGizmoPlayerOperable", 1)) != 0
				e.others = int(g[0].get("fDisableNonFriendlyOperation", 0)) == 0
				e["portal"] = String(g[0].get("__type", "")) == "PortalGizmoData"
				e["gate"] = String(g[0].get("__type", "")) == "DoorGizmoData"
			for k in ["ptNPCData", "ptMonsterData"]:
				for x in (r.get(k) if r.get(k) is Array else []):
					if x is Dictionary:
						e.reach = maxf(float(e.reach), float(x.get("flNPCInteractDistance", 0.0)))
			for x in (r.get("ptVOData") if r.get("ptVOData") is Array else []):
				if x is Dictionary and x.get("snoSpeaker") is Dictionary:
					e.speaker = int(x.snoSpeaker.get("sno", -1))
		var md = r.get("ptMonsterData") if r is Dictionary else null
		if md is Array and not md.is_empty() and md[0] is Dictionary:
			e.monster = true
			# one with no animations at all stands in the world as a prop does: the Tree of Whispers' trunk (1102393)
			e["still"] = not (r.get("snoAnimTree") is Dictionary) and (not (r.get("arAnimSets") is Array) or (r.arAnimSets as Array).is_empty())
			e.npc = is_person(r) and not turned.has(actor)
			e.foe = is_foe(r) or turned.has(actor)
			var s := float(md[0].get("flHPScalarOverride", 0.0))
			if s > 0.0:
				e.scalar = s
			e["own_life"] = own_share(s, NO_OWN_LIFE)
			e["own_blow"] = own_share(float(md[0].get("flDamageScalarOverride", 0.0)), NO_OWN_BLOW)
			e["rank"] = int(md[0].get("eOverriddenMonsterRarity", -1))
			e["role"] = _role(md[0])
		if r is Dictionary:
			e.merge(ActorFields.of(r))
			if turned.has(actor):      # whoever turned him has lifted what kept him from harm
				for k in ["unhurt", "undying", "unseen"]:
					e.erase(k)
		e.erase("unread")
		_lock.lock()
		_actors[actor] = e
		_lock.unlock()
		return e
	return known


# A foe's role: the marks of its family's archetype (MonsterFamilyDefinition.arArchetypes[].unk_301c43c, the one named
# by ptMonsterData.szArchetype). Read over all 149 families by the archetypes' names (HYPOTHESIS, the names are plain):
# 64 those that come in swarms (the spiders' mini, the fallen's grunt and lunatic, swarmers, bats, flies), 1 the big
# ones (brutes, champions, minibosses), 4 those who strike from afar, 32 those who strike near, 128 the harmless.
# OURS: what a role's life and blow are of a plain foe's (rules fight.swarm_life ...): the game has it on its servers.
const ROLE_BIG := 1
const ROLE_SWARM := 64

func _role(md: Dictionary) -> int:
	var fam := int(md.snoMonsterFamily.get("sno", -1)) if md.get("snoMonsterFamily") is Dictionary else -1
	_lock.lock()
	var kinds = _families.get(fam)
	_lock.unlock()
	if kinds == null:
		kinds = {}
		var r = JSON.parse_string(storage.record_json(fam)) if fam > 0 else null
		for a in (r.get("arArchetypes", []) if r is Dictionary else []):
			if a is Dictionary:
				kinds[int(a.get("szArchetypeName", -1))] = int(a.get("unk_301c43c", 0))
		_lock.lock()
		_families[fam] = kinds
		_lock.unlock()
	return int(kinds.get(int(md.get("szArchetype", -2)), 0))


static var _families := {}   # monster family -> {archetype's name hash: its marks}

# What a monster's record gives of its own: 0 when it holds the value of a record left as it was. Of 2,859 monsters looked
# at 1,000 hold 4.75 and 1.33, whatever their rank; the rest are bosses, minibosses and named elites with numbers that
# someone chose (a miniboss mostly 30, Lilith 60, Malnok 7.5). HYPOTHESIS: they are times a plain monster's.
const NO_OWN_LIFE := 4.75
const NO_OWN_BLOW := 1.33
static func own_share(v: float, none: float) -> float:
	return 0.0 if v <= 0.0 or absf(v - none) < 0.005 else v


const RANK_BOSS := Ranks.BOSS

# Times a plain foe's life or blow: the record's own; else by his rank (OURS: rules fight.boss_life, fight.elite_life);
# else by the role his family gives him.
# `rank`: the rank of the one asked for when a spawner gave it (eSpawnMonsterRarity), 0: his record's own.
func _of_role(actor: int, what: String, rank := 0, level := 0) -> float:
	var e := _actor(actor)
	if float(e.get("own_" + what, 0.0)) > 0.0 and Rules.flag("fight.own_shares", true):
		return float(e["own_" + what])
	if rank <= 0:
		rank = int(e.get("rank", -1))
	if what == "life" and rank > 0:
		if rank == RANK_BOSS:
			return Rules.num("fight.boss_life", 30.0)
		# LevelScaling.flMonsterRarityHPScalar[rank] at that level: the elites (1, 2, 5) have 5 lives at level 1, 14 from level 15 on,
		# champions and minions (6, 7) 3 to 6.7, 3 one; 0 (0 and the boss) is no number
		var by: Array = _rows.get(level, {}).get("flMonsterRarityHPScalar", []) if Rules.flag("fight.rank_life", true) else []
		if rank < by.size() and float(by[rank]) > 0.0:
			return float(by[rank])
		if Ranks.is_elite(rank):
			return Rules.num("fight.elite_life", 4.75)
	var role := int(e.get("role", 0))
	if role & ROLE_SWARM:
		return Rules.num("fight.swarm_" + what, 0.35 if what == "life" else 0.5)
	if role & ROLE_BIG:
		return Rules.num("fight.big_" + what, 2.0 if what == "life" else 1.5)
	return 1.0


## What part of a plain foe's blow this one's is (its role).
func blow_share(actor: int) -> float:
	return _of_role(actor, "blow") * of_tier("blow")


## What the actor's record says (_actor); with "unread" while it is not known: not to be kept then.
func facts(actor: int) -> Dictionary:
	return _actor(actor)


# The names of the heroes' actors: read with their class (class_of, by the worker as the hero loads).
static var _names := {}
static func name_of(p_storage, actor: int) -> String:
	_lock.lock()
	var n = _names.get(actor)
	_lock.unlock()
	if n == null:
		if not may_read():
			return ""      # not known yet
		n = String((p_storage.sno_info(actor) as Dictionary).get("name", ""))
		_lock.lock()
		_names[actor] = n
		_lock.unlock()
	return n


## Whether the actor's record is read (it is now, when it may be): till then its life is not known.
func knows(actor: int) -> bool:
	return not _actor(actor).has("unread")


# A scene actor's life at `level`: 0 for a person (no harm comes to him), -1 for a thing that is
# no monster (a barrel, a snow pile: it breaks at the first hit).
## The level the monsters stand at: WorldDefinition.nMonsterLevelOverride of the world he is in (31 worlds; place_facts.gd), else, OURS,
## the hero's own. HYPOTHESIS by the field's name: that it holds whatever the hero's level is.
static var world_level := 0
static func monster_level(hero_level: int) -> int:
	return world_level if world_level > 0 and Rules.flag("world.monster_level", true) else hero_level


# The difficulty's own times a monster's "life" or "blow": DifficultyTiers (1973217) flMonsterHPScalar, flMonsterDamageScalar of the tier
# fight.difficulty_tier (OURS which one: the game here has no choice of it yet; the first has 1 and 1).
const DIFFICULTIES := 1973217
var _tiers := {}
func of_tier(what: String) -> float:
	return float((_tiers.get(Rules.whole("fight.difficulty_tier", 1), {}) as Dictionary).get(what, 1.0))


func actor_life(actor: int, level: int, rank := 0) -> float:
	var e := _actor(actor)
	if not e.monster:
		return -1.0
	if e.npc or (e.monster and not e.foe):
		return 0.0
	return health_base * float(_rows.get(level, {}).get("flMonsterHPScalar", 1.0)) * _of_role(actor, "life", rank, level) * of_tier("life")


# His rank by his own record; 0: none, or not read yet.
func rank_by_record(a: Dictionary) -> int:
	return maxi(0, int(_actor(int(a.get("actor", -1))).get("rank", 0)))


# The damage a weapon hit is scaled from. Ours, until the hero's weapon is read from the items:
# the life of a monster of that level, so a basic attack's scalar (0.45 to 0.75 of the weapon's
# damage by class) fells one in two or three hits (OURS: the number of hits aimed at).
# Not in the client's records: which items a class starts with (PlayerClassDefinition names
# none; items.gd starting_items holds our stand-in rule). The weapon's own damage is an affix
# of its type by item power (items.gd: Weapon_Damage_Min, 1 at power 10), far too little to be
# the whole of it against a monster's 20 life at level 1: what else the game multiplies in
# (attributes, the level) is in its code, so the stand-in below stays until that is known.
# With fight.weapon_damage_from_item (rules.gd) and a weapon held, it is the weapon's own:
# the middle of items.gd weapon_hit (the type's damage affix x GlobalData.flHealthBase: that
# file's hypothesis), which the play scene keeps in `weapon_hit` (prologue.gd).
static var weapon_hit := Vector2.ZERO   # (least, most) of the weapon held; ZERO: none
func weapon_damage(level: int) -> float:
	if weapon_hit.y > 0.0 and Rules.flag("fight.weapon_damage_from_item", true):
		return (weapon_hit.x + weapon_hit.y) * 0.5
	return Rules.num("fight.weapon_damage_share", 1.0) * health_base * float(_rows.get(level, {}).get("flMonsterHPScalar", 1.0))   # the share: ours (rules.gd)


# What one hit of a power deals (combat.gd), from
#   the power's payload: tDamage.tHitpointScalar           the share of the weapon's damage
#                        eClassBaseDamageScalar            an index into the level's row below
#                        tDamageVariance                   its own spread, 0 on every basic attack
#   LevelScaling row:    flClassBaseDamageScalar[8]        1 for every index at every level read
#   globals (1360):      flDefaultDamageVariance (0.1)     the spread when the payload gives none
# Ours: how they go together (weapon x share x class scalar x (1 +- spread)): the formula is in
# the game's code; what the hero wears comes in by damage_factor (below); a critical blow is
# combat.gd's to draw (crit_chance, crit_factor); a monster's armour is not counted.
# `roll` in 0..1 picks the place in the spread (0.5: the middle).
var damage_variance := 0.0
var most_less_wait := 1.0        # flCooldownReductionPercentageCap (hero_resource.gd)
var evade_zone := 0.0            # flControllerEvadeZone (hero.gd): HYPOTHESIS, how far the pad's stick is pushed to name a way
var hit_gap := 0.0               # flResourceOnHitCooldown, s
var lucky := {"life": 0.0, "resource": 0.0, "chill": 0.0}      # of the globals, for lucky hits (hero_effects.gd)
# The states' numbers of the globals (states.gd), and the most a body is slowed: Movement_Scalar_Reduction_Total's
# "Min(0.8, ...)" in the attribute table (slow_most).
var state_numbers := {"chill_least": 0.0, "chill_most": 0.0, "chill_seconds": 0.0, "freeze_seconds": 0.0, "vulnerable": 0.0, "vulnerable_seconds": 0.0, "slow_most": 1.0}
var _slow_read := false
func numbers_of_states() -> Dictionary:
	if not _slow_read:
		_slow_read = true
		var m := RegEx.create_from_string("Min\\(([0-9.]+), *Movement_Scalar_Reduction_Percent").search(String(_attribute_row("Movement_Scalar_Reduction_Total").get("formula", "")))
		if m != null:
			state_numbers.slow_most = float(m.get_string(1))
		state_numbers["weakened"] = float(PowerLines.told(storage).get("weakened", 0.0))
	return state_numbers


# How long a state of `kind` lasts on a foe, laid by `basic`. HYPOTHESIS: the lines of longer control add up.
func state_seconds(kind: int, basic: Dictionary, seconds: float) -> float:
	return seconds * maxf(0.0, 1.0 + DungeonAffixes.more("control")) * maxf(0.0, 1.0 + _gives("CC_Duration_Bonus_Percent") + _gives("CC_Duration_Bonus_Percent_Per_Type", kind)
		+ _tag_gives("CC_Duration_Bonus_Percent_All_Per_Skill_Tag", basic) + _gives("CC_Duration_Bonus_Percent_Per_Power", int(basic.get("power", 0))))


# The share of a control's time the hero suffers.
func suffers(kind: int) -> float:
	return clampf(1.0 - _gives("CC_Duration_Reduction"), 0.0, 1.0) * clampf(1.0 - _gives("CC_Duration_Reduction_Per_Type", kind), 0.0, 1.0)


# What an entry of power_use's "lays" with a "dot" deals in a second. HYPOTHESIS: worked out as it is laid, from the
# foe's and the hero's state then; it is never a critical blow; the lines of damage over time add into the plain group.
func dot_damage(l: Dictionary, basic: Dictionary, level: int, state := {}) -> float:
	return hit_damage(basic.merged({"scalar": l.scalar, "class_scalar": l.class_scalar, "damage_type": l.damage_type, "dot": true, "points_times": float(basic.get("stack_times", 1.0))}, true), level, 0.5, state)


func hit_damage(basic: Dictionary, level: int, roll := 0.5, state := {}) -> float:
	var row: Dictionary = _rows.get(level, {})
	var cs: Array = row.get("flClassBaseDamageScalar", [])
	var i := int(basic.get("class_scalar", 0))
	var k := float(cs[i]) if i >= 0 and i < cs.size() else 1.0
	var v := float(basic.get("variance", 0.0))
	if v <= 0.0 and not basic.get("own_spread", false):
		v = damage_variance
	return float(basic.get("scalar", 1.0)) * float(basic.get("points_times", 1.0)) * weapon_damage(level) * k * (1.0 + v * (2.0 * clampf(roll, 0.0, 1.0) - 1.0)) * damage_factor(basic, level, state) * DungeonAffixes.harm(int(basic.get("damage_type", 0)), bool(basic.get("dot", false)), state) \
		* (1.0 + (float(state_numbers.vulnerable) if _is(state, "vulnerable") else 0.0))      # flVulnerableDamageBonus, a factor of its own


# ---- the hero's attributes: what the things he wears give in a fight ------------------------
# From the game:
#   the attribute table (attribute_table.gd: names, defaults and formulas). Worked out here as it
#       is written there: <core>_Total, Armor_Total, Resistance_Total#<element>, Default_HP_Max_Total;
#   the character window's own formulas (UI globals, arEntries[].arValues[].tFormula):
#       (1 + Damage_Percent_All_From_Skills) * (1 + Multiplicative_Damage_Percent_All_From_Skills) - 1
#       (1 + Damage_Type_Percent_Bonus#Fire + NonPhysical_Damage_Percent_Bonus) * (1 + Multiplicative_...#Fire) - 1
#       (1 + Crit_Damage_Percent) * (1 + Multiplicative_Crit_Damage_Percent) * (1 + 0.5) - 1
#       (Effective_Weapon_Damage_Min + ..._Delta / 2) * (1 + Main_Hand_Damage_Percent_Bonus)
#       1 - (1 - ComputeResistanceDamageReduction(element)) * (1 - ComputeArmorDamageReduction()),
#       for the physical element too: armour and resistance both stand against every hit;
#   globals (1360): flPlayerCritDamageScalar (that 0.5), flMaxArmorReduction, flMaxResistanceReduction;
#   LevelScaling row: flArmorDamageReductionScalar, nArmorDampingFactor and the two of resistance;
#   the class's arCoreStatBenefit[1]: the core number behind its damage and flContributionScalar.
# HYPOTHESIS:
#   - the share armour takes is scalar x armour / (armour + damping), resistance the same: with the
#     row's own nPlayerEstimatedArmor it is 0.50 on every row from 1 to 70, with nPlayerIdealArmor
#     and nPlayerIdealResistance 0.51 to 0.52;
#   - the plain damage lines add up in one group, whichever they are; every "Multiplicative_" name is a
#     factor of its own, and several lines of one such name multiply; "Bucketed_" ones add in theirs;
#   - several Damage_Reduction lines multiply what they let through;
#   - TableHealthFromFlat(x, level) is x: the lines' flat life is in shown life points (1 to 4 at item
#     power 1 against a hero's 50, 1226 to 1450 at 900 against 1526 at level 70);
#   - a blow of the bar or the basic attack is a "skill" for Damage_Percent_All_From_Skills.
# OURS (rules.gd): fight.core_damage_per_point, what a point of the core number adds (times the class's
#   scalar), counted against the hero's own number, so a hero with nothing worn hits as before;
#   fight.crit_base (Crit_Percent_Base: 0 in the table); fight.core_armor_per_point and
#   fight.core_resistance_per_point (Core_Stat_Minor_Benefit_Scalar_...: 0 in the table).
# Skill tags, weapon kinds, the state of the two in a fight, attack speed, dodge and block: further down.
# NOT COUNTED: gems, and szFlatAttribLevelFormula (as in items.gd).
# Kept for every Stats alike, as `weapon_hit` is: the scene and the play make their own.
static var given := {}          # "<name>" or "<name>#<parameter>" -> what the things give of it
static var core := {}           # core name -> the hero's own number, without things
static var core_main := ""      # the core number behind his class's damage
static var core_scalar := 0.0   # its flContributionScalar
const AttributeTable = preload("res://viewer/attribute_table.gd")
const CORE_NAMES := ["Strength", "Intelligence", "Willpower", "Dexterity"]   # eContributingCoreStat's order


# What `things` give (worn items, or anything of their shape: {base: {armor}, affixes: [{attributes,
# values, params}]}, as the paragon nodes' sum), `own` core numbers and the class SNO. To be called
# when any of them changes. A line without `params` is taken as one without a parameter. A thing may have
# {powers: [SNO]} besides (paragon.gd worn()); an affix with a power of its own is known by its `sno`.
const ClassWays = preload("res://viewer/class_ways.gd")
func wear(things: Array, own := {}, class_sno := -1, level := 0, weapon := 0) -> void:
	var of_ways := {"lines": [], "acts": []}
	class_names = {}
	servants = {}
	if class_sno > 0 and level > 0:      # what his class gives him (class_ways.gd)
		var record := _class_record(class_sno)
		var read := PowerLines.ways(storage)
		var of_class := ClassWays.powers(record, level, weapon, read.enchants.get(class_sno, []))
		class_names = ClassWays.numbers(record, level, weapon, _name_of)
		servants = ClassWays.servants(record, level)
		of_ways = WayLines.worn(read.of, record, of_class, power_record, func(p, f): return _told_number(p, f, rank_of(int(p.get("__sno", -1)))), class_names, _name_of)
		of_class = of_class.filter(func(i): return not read.of.has(int(i)))
		if not of_class.is_empty():
			things = things + [{"affixes": [], "powers": of_class}]
	var counts := Rules.flag("fight.gear_counts", true)
	var lines := PowerLines.worn(PowerLines.lines(storage), things) if counts and not things.is_empty() and Rules.flag("fight.powers_count", true) else []
	if counts and Rules.flag("fight.powers_count", true):
		lines = lines + of_ways.lines
	way_acts = of_ways.acts if counts else []
	told = lines.filter(func(l): return not l.has("on"))
	timed = lines.filter(func(l): return l.has("on")) if Rules.flag("fight.timed_powers", true) else []
	_rates = lines.any(func(l): return l.what == "rate")
	worn_times += 1
	given = gather(things if told.is_empty() else things + [PowerLines.plain(told)]) if counts else {}
	rank_key = _rank_key()
	core = own.duplicate()
	core_main = ""
	core_scalar = 0.0
	var b := _core_benefit(class_sno)
	if not b.is_empty():
		core_main = b.name
		core_scalar = b.scalar


# What the class's own ways are now (class_ways.gd, way_lines.gd): the names formulas ask for, whom a skill raises, what way_fight.gd does.
const WayLines = preload("res://viewer/way_lines.gd")
static var class_names := {}      # as a formula writes them -> the number
static var servants := {}         # a skill -> the actor it raises
static var way_acts := []
func _name_of(sno: int) -> String:
	return String(storage.sno_info(sno).get("name", "")) if sno > 0 else ""


static var _class_records := {}   # class SNO -> its record
func _class_record(class_sno: int) -> Dictionary:
	_lock.lock()
	var had = _class_records.get(class_sno)
	_lock.unlock()
	if had == null:
		var r = JSON.parse_string(storage.record_json(class_sno))
		had = r if r is Dictionary else {}
		if r is Dictionary:
			_lock.lock()
			_class_records[class_sno] = r
			_lock.unlock()
	return had


static var _benefits := {}   # class SNO -> {name, scalar}
func _core_benefit(class_sno: int) -> Dictionary:
	_lock.lock()
	var had = _benefits.get(class_sno)
	_lock.unlock()
	if class_sno <= 0 or had != null:
		return had if had != null else {}
	var r = JSON.parse_string(storage.record_json(class_sno))
	if not (r is Dictionary):
		return {}   # not read this time: asked again
	var out := {}
	var list = r.get("arCoreStatBenefit", [])
	if list is Array and list.size() > 1 and list[1] is Dictionary:
		for k in list[1]:
			var rows = list[1][k]
			if rows is Array and not rows.is_empty() and rows[0] is Dictionary and rows[0].has("eContributingCoreStat"):
				var i := int(rows[0].eContributingCoreStat)
				if i >= 0 and i < CORE_NAMES.size():
					out = {"name": CORE_NAMES[i], "scalar": float(rows[0].get("flContributionScalar", 0.0))}
	_lock.lock()
	_benefits[class_sno] = out
	_lock.unlock()
	return out


# Attributes that name their elements instead of taking one as the parameter: "<name>_<elements>" beside a
# <name> with the parameter kind Element, by the table and the attributes kept as data (DATA_ATTRIBUTES,
# eAttribParamType 0): Bucketed_Multiplicative_Damage_Type_FireHoly (a ruby in a weapon) is
# Bucketed_Multiplicative_Damage_Type for Fire and for Holy. Its text: "Fire and Holy Damage Multiplier".
# HYPOTHESIS: such a line joins the same sum as the <name>'s own of that element.
const DATA_ATTRIBUTES := 1907204
const PARAM_ELEMENT := 0
const ELEMENT_NAMES := ["Physical", "Fire", "Lightning", "Cold", "Poison", "Shadow", "Holy"]   # by eDamageType
static var _named_elements := {}     # the attribute's name -> [<name>, [eDamageType]]
func _read_named_elements() -> void:
	if not _named_elements.is_empty():
		return
	_attribute_row("")
	var names := _attributes.keys()
	var bases := names.filter(func(n): return _attributes[n].get("param", "") == "Element")
	var d = JSON.parse_string(storage.record_json(DATA_ATTRIBUTES))
	if d is Dictionary and d.get("ptData") is Array and not (d.ptData as Array).is_empty():
		for r in d.ptData[0].get("tEntries", []):
			names.append(String(r.get("szName", "")))
			if int(r.get("eAttribParamType", -1)) == PARAM_ELEMENT:
				bases.append(String(r.get("szName", "")))
	var one := "(?:%s)" % "|".join(ELEMENT_NAMES)
	var ends := RegEx.create_from_string("^(.+)_((?:%s)(?:(?:And|Or|_)?%s)*)$" % [one, one])
	var each := RegEx.create_from_string(one)
	for n in names:
		var m := ends.search(String(n))
		if m != null and bases.has(m.get_string(1)):
			_named_elements[String(n)] = [m.get_string(1), each.search_all(m.get_string(2)).map(func(e): return ELEMENT_NAMES.find(e.get_string()))]
	print("stats: attributes that name their elements: %s" % _named_elements)


static func gather(things: Array) -> Dictionary:
	var out := {}
	for thing in things:
		if not (thing is Dictionary):
			continue
		var armor := float((thing.get("base", {}) as Dictionary).get("armor", 0.0))
		if armor > 0.0:
			_join(out, "Armor", armor)
		for e in thing.get("affixes", []):
			var names: Array = e.get("attributes", [])
			var values: Array = e.get("values", [])
			var params: Array = e.get("params", [])
			for i in mini(names.size(), values.size()):
				if String(names[i]) == "" or values[i] == null:
					continue
				var p := int(params[i]) if i < params.size() else -1
				if _named_elements.has(String(names[i])):
					for t in _named_elements[String(names[i])][1]:
						_join(out, _key(_named_elements[String(names[i])][0], t), float(values[i]))
					continue
				_join(out, _key(String(names[i]), p), float(values[i]))
	return out


static func _join(out: Dictionary, key: String, v: float) -> void:
	if not out.has(key):
		out[key] = v
	elif key.begins_with("Multiplicative_"):
		out[key] = (1.0 + float(out[key])) * (1.0 + v) - 1.0
	elif key.begins_with("Damage_Reduction") or key.begins_with("Damage_Percent_Reduction") or key.contains("Cooldown_Reduction_Percent") or key.contains("Cost_Reduction_Percent"):
		out[key] = 1.0 - (1.0 - float(out[key])) * (1.0 - v)
	else:
		out[key] = float(out[key]) + v


func _gives(name: String, param := -1) -> float:
	var key := _key(name, param)
	return float(given.get(key, 0.0)) + float(running_given.get(key, 0.0))


# "<name>#<parameter>"; a tag's hash is written signed in one record and unsigned in another.
static func _key(name: String, param: int) -> String:
	return name if param == -1 or param == 0xFFFFFFFF else "%s#%d" % [name, param & 0xFFFFFFFF]


# The attribute table: name -> {default, param, formula}. A file of the player's own, no record.
static var _attributes := {}
func _attribute_row(name: String) -> Dictionary:
	if _attributes.is_empty():
		var path: String = AttributeTable.path(storage)
		var f := FileAccess.open(path, FileAccess.READ) if path != "" else null
		while f != null and not f.eof_reached():
			var c := f.get_line().split("|")
			if c.size() < 7 or not c[1].strip_edges().is_valid_int():
				continue
			_attributes[c[2].strip_edges().trim_prefix("`").trim_suffix("`")] = {"default": c[4].strip_edges(),
				"param": c[5].strip_edges(), "formula": c[6].strip_edges().trim_prefix("`").trim_suffix("`")}
		if _attributes.is_empty():
			push_warning("stats: no table of attributes, what the things give is not counted")
			_attributes[""] = {}
	return _attributes.get(name, {})


# The hero's number of an attribute at `level`: by the table's formula when it has one, else what the
# things give and his own, else the table's default. `asked` may carry a parameter as the formulas
# write it ("Resistance_All#NONE"); one that takes a parameter and names none has the caller's.
# null for what is not known.
func attribute(asked: String, level: int, param := -1, depth := 0):
	var name := asked.get_slice("#", 0)
	if name == "Level":
		return float(level)
	var row := _attribute_row(name)
	if row.is_empty() or depth > 8:
		return null
	if asked.contains("#"):
		var written := asked.get_slice("#", 1)
		param = int(written) if written.is_valid_int() else -1
	match name:
		"Hitpoints_Max": return player_life(level)
		"Resource_Max": return HeroResource.own_most(self, param)   # ours (hero_resource.gd), as what comes by itself
		"Item_Durability_Effectiveness": return 1.0   # ours, as in items.gd: things do not wear out here
		"Core_Stat_Minor_Benefit_Scalar_Strength": return Rules.num("fight.core_armor_per_point", 0.0)
		"Core_Stat_Minor_Benefit_Scalar_Intelligence": return Rules.num("fight.core_resistance_per_point", 0.0)
		"Core_Stat_Minor_Benefit_Scalar_Willpower": return Rules.num("fight.core_healing_per_point", 0.0)
		"Core_Stat_Minor_Benefit_Scalar_Dexterity": return Rules.num("fight.core_dodge_per_point", 0.0)
	if String(row.formula) != "":
		var toks := _formula_tokens(String(row.formula))
		if toks.is_empty():
			return null
		var st := {"t": toks, "i": 0, "p": {}, "depth": 0, "rank": 1, "bad": false,
			"attribute": func(n: String): return attribute(n, level, param, depth + 1)}
		var v = _f_ternary(st)
		return null if st.bad or int(st.i) < toks.size() else v
	var key := name if String(row.param) == "" else _key(name, param)
	var from: float = float(row.default) if String(row.default).is_valid_float() else 0.0
	var sum := float(given.get(key, from)) + float(running_given.get(key, 0.0)) + float(core.get(name, 0.0))
	if RESOURCE_TOO.has(name) and param >= 0 and seconds.has(param):
		sum += HeroResource.own_regen(self, param) if name == "Resource_Regen_Per_Second" else 0.0
	elif RESOURCE_TOO.has(name) and param >= 0:
		for also in RESOURCE_TOO[name]:      # lines for the hero's own resource, whichever it is
			sum += _gives(also)
		if name == "Resource_Regen_Per_Second":
			sum += HeroResource.own_regen(self, param)
	return sum


# HYPOTHESIS: the lines of "all primary" resources, which the table's formulas do not name, join these sums; a
# power's line of the hero's resource has no parameter either.
const HeroResource = preload("res://viewer/hero_resource.gd")
const RESOURCE_TOO := {"Resource_Max_Bonus": ["Resource_All_Primary_Max_Bonus"], "Resource_Max_Percent_Bonus": ["Resource_Max_Percent_Bonus", "Generic_ResourceGain_And_ResourceMax_Combined"],
	"Resource_Regen_Per_Second": ["Resource_Regen_Per_Second"], "Resource_Regen_Bonus_Percent": ["Resource_Regen_All_Primary_Bonus_Percent"],
	"Resource_Regen_Percent_Per_Second": ["Resource_Regen_Percent_Per_Second"], "Resource_Gain_And_Regen_Bonus_Percent": ["Resource_Gain_And_Regen_Bonus_Percent_All_Primary"]}


func _number(asked: String, level: int, param := -1) -> float:
	var v = attribute(asked, level, param)
	return float(v) if v != null else 0.0


# The hero's whole life at `level` with what he wears; player_life with nothing worn.
func hero_life(level: int) -> float:
	var most := _number("Default_HP_Max_Total", level) if not (given.is_empty() and running_given.is_empty()) else 0.0
	return most if most > 0.0 else player_life(level)


# What the attributes make of a blow: 1 with nothing worn.
func damage_factor(basic: Dictionary, level: int, state := {}) -> float:
	if given.is_empty() and told.is_empty() and timed.is_empty() and running.is_empty():
		return 1.0
	var t := int(basic.get("damage_type", 0))
	# "+x% Damage per Combo Point Spent" (AttributeDescriptions): HYPOTHESIS, in the plain group, as its "+" says
	var by_points := _gives("Damage_Bonus_Percent_Per_Combo_Point") * float(basic.get("points", 0))
	var by_powers := _told_gives("damage", basic, state, t)
	var power := int(basic.get("power", -1))
	var plain := _gives("Damage_Percent_All_From_Skills") + _gives("Damage_Type_Percent_Bonus", t)
	var k := (1.0 + _gives("Main_Hand_Damage_Percent_Bonus")) * (1.0 + _gives("Multiplicative_Damage_Percent_All_From_Skills")) \
		* (1.0 + _gives("Multiplicative_Damage_Type_Percent_Bonus", t)) * (1.0 + (_gives("Multiplicative_Direct_Damage_Percent_Bonus") if not basic.get("dot", false) else 0.0)) \
		* (1.0 + _gives("Bucketed_Multiplicative_Damage")) * (1.0 + _gives("Bucketed_Multiplicative_Damage_Type", t))
	if basic.get("dot", false):
		var over := _told_gives("dot", basic, state, t)
		plain += _gives("DOT_DPS_Bonus_Percent") + _gives("DOT_DPS_Bonus_Percent_Per_Damage_Type", t) + over[0]
		k *= (1.0 + _gives("Multiplicative_DOT_DPS_Bonus_Percent")) * (1.0 + _gives("Multiplicative_DOT_DPS_Bonus_Percent_Per_Damage_Type", t)) * over[1]
	if t != 0:
		plain += _gives("NonPhysical_Damage_Percent_Bonus")
		k *= 1.0 + _gives("Multiplicative_Nonphysical_Damage_Percent_Bonus")
	if power > 0:
		plain += _gives("Power_Damage_Percent_Bonus", power)
		k *= 1.0 + _gives("Multiplicative_Power_Damage_Percent_Bonus", power)
	plain += _tag_gives("Damage_Percent_Bonus_Per_Skill_Tag", basic) + _weapon_gives("Damage_Percent_Bonus_Per_Weapon_Requirement") + _state_gives(STATE_DAMAGE + LAID_DAMAGE, state)
	k *= 1.0 + _tag_gives("Multiplicative_Damage_Percent_Bonus_Per_Skill_Tag", basic)
	for l in STATE_DAMAGE + LAID_DAMAGE:
		if _is(state, l[1]):
			k *= 1.0 + _gives("Multiplicative_" + String(l[0]), l[2] if l.size() > 2 else -1)
	if _is(state, "elite"):
		plain += _gives("Damage_Type_Percent_Bonus_Vs_Elites", t)
	if _is(state, "high"):
		k *= 1.0 + _tag_gives("Multiplicative_Damage_Percent_Bonus_Per_Skill_Tag_To_High_Health", basic)
	k *= core_times(level)
	if basic.has("by_pet"):      # struck by one he called
		k *= HeroEffects.pet_damage(self, basic.by_pet)
	for unit in armies:      # "You deal n bonus damage while you have at least one Skeletal Warrior alive"
		plain += _gives("NecroArmy_Damage_Bonus_With_Active_Pet_Type", int(unit))
	var held := HeroStates.damage(self, state)
	plain += held[0]
	k *= held[1]
	return maxf(0.0, (1.0 + plain + by_points + by_powers[0]) * k * by_powers[1])


const HeroEffects = preload("res://viewer/hero_effects.gd")
const HeroStates = preload("res://viewer/hero_states.gd")
static var armies := []      # the units of a necromancer's army who are out (summons.gd): 0 warriors, 1 mages, 2 the golem


# What his core number makes of the damage of his skills.
func core_times(level: int) -> float:
	if core_main == "":
		return 1.0
	var per := core_scalar * Rules.num("fight.core_damage_per_point", 0.001)
	var total = attribute(core_main + "_Total", level)
	return (1.0 + per * float(total)) / (1.0 + per * float(core.get(core_main, 0.0))) if total != null else 1.0


# The chance (0..1) that a blow is a critical one, and what it is multiplied by then.
var crit_damage := 0.0   # flPlayerCritDamageScalar
var foe_crit := 0.0      # flMonsterCritDamageScalar: what a foe's critical blow adds. No record and no text of the game tells its chance (rule fight.foe_crit)
func crit_chance(basic: Dictionary, state := {}) -> float:
	var asked := _tag_gives("Crit_Percent_Bonus_Per_Skill_Tag", basic) + _weapon_gives("Crit_Percent_Bonus_Per_Weapon_Requirement") + _state_gives(STATE_CRIT + LAID_CRIT, state)
	if _is(state, "elite"):
		asked += _gives("Damage_Type_Crit_Percent_Bonus_Vs_Elites", int(basic.get("damage_type", 0)))
	var by_powers := _told_gives("crit_chance", basic, state, int(basic.get("damage_type", 0)))
	return clampf((asked + Rules.num("fight.crit_base", 0.0) + _gives("Crit_Percent_Bonus") + by_powers[0]
		+ _gives("Damage_Type_Crit_Percent_Bonus", int(basic.get("damage_type", 0))) + DungeonAffixes.more("crit")) * by_powers[1], 0.0, 1.0)


# HYPOTHESIS: the critical damage of a skill's tag, a weapon kind and a distance adds to Crit_Damage_Percent.
func crit_factor(basic: Dictionary, state := {}) -> float:
	var t := int(basic.get("damage_type", 0))
	var asked := _tag_gives("Crit_Damage_Percent_Per_Skill_Tag", basic) + _weapon_gives("Crit_Damage_Percent_Per_Weapon_Requirement") + _state_gives(STATE_CRIT_DAMAGE + LAID_CRIT_DAMAGE, state)
	var by_powers := _told_gives("crit_damage", basic, state, t)
	asked += by_powers[0]
	var own: float = by_powers[1]
	if int(basic.get("power", -1)) > 0:
		asked += _gives("Crit_Damage_Percent_Per_Power", int(basic.power))
		own *= 1.0 + _gives("Multiplicative_Crit_Damage_Percent_Per_Power", int(basic.power))
	var k := own * (1.0 + _gives("Crit_Damage_Percent") + asked) * (1.0 + _tag_gives("Multiplicative_Crit_Damage_Percent_Per_Skill_Tag", basic)) * (1.0 + _gives("Multiplicative_Crit_Damage_Percent")) * (1.0 + crit_damage) \
		* (1.0 + _gives("Damage_Type_Crit_Damage_Percent_Bonus", t)) * (1.0 + _gives("Bucketed_Multiplicative_Crit_Damage"))
	return k * (1.0 + _gives("Non_Physical_Crit_Damage_Percent_Bonus")) if t != 0 else k


# The share of a hit of the kind `damage_type` that armour, resistance and the damage reduction
# worn let through at `level`: 1 with nothing worn.
var most_armor := 0.0        # flMaxArmorReduction
var most_resistance := 0.0   # flMaxResistanceReduction
# `state` (fight_state) adds the lines against elites, close and far foes, and those of a hurt or a hale
# hero, by the window's formula 1 - (1 - Damage_Reduction_From_Near) * (1 + Damage_Increase_From_Near).
func let_through(level: int, damage_type := 0, state := {}) -> float:
	if given.is_empty() and told.is_empty() and timed.is_empty() and running.is_empty():
		return 1.0
	var a := armor_share(level)
	var r := resistance_share(level, damage_type)
	var more: float = _told_gives("reduction", {}, state, damage_type)[1] * HeroStates.softens(self, state)
	for l in [["Damage_Reduction_From_Near", "near"], ["Damage_Reduction_From_Far", "far"], ["Damage_Percent_Reduction_From_Elites", "elite"],
			["Damage_Reduction_At_Low_Health", "own_low"], ["Damage_Reduction_At_High_Health", "own_high"]] + LAID_REDUCTION:
		if _is(state, l[1]):
			more *= clampf(1.0 - _gives(l[0], l[2] if l.size() > 2 else -1), 0.0, 1.0)
	for l in [["Damage_Increase_From_Near", "near"], ["Damage_Increase_From_Far", "far"]]:
		if _is(state, l[1]):
			more *= maxf(0.0, 1.0 + _gives(l[0]))
	return (1.0 - a) * (1.0 - r) * clampf(1.0 - _gives("Damage_Reduction"), 0.0, 1.0) * more


## `part`: of his armour (one he called has a part of it, hero_effects.gd pet_through).
func armor_share(level: int, part := 1.0) -> float:
	var row: Dictionary = _rows.get(level, {})
	var more := 1.0      # HYPOTHESIS: a factor of the whole
	for unit in armies:
		more += _gives("NecroArmy_Armor_Percent_Bonus_With_Active_Pet_Type", int(unit))
	return _taken(_number("Armor_Total", level) * more * part, float(row.get("nArmorDampingFactor", 0)), float(row.get("flArmorDamageReductionScalar", 0.0)), most_armor)


func resistance_share(level: int, damage_type: int, part := 1.0) -> float:
	var row: Dictionary = _rows.get(level, {})
	return _taken(_number("Resistance_Total", level, damage_type) * part, float(row.get("nResistanceDampingFactor", 0)), float(row.get("flResistanceDamageReductionScalar", 0.0)), most_resistance)


static func _taken(have: float, damping: float, scalar: float, most: float) -> float:
	return clampf(scalar * have / (have + damping), 0.0, most) if have > 0.0 and have + damping > 0.0 else 0.0


# ---- the weapon held, and what lines with a weapon's kind ask for -----------------------------
# "..._Per_Weapon_Requirement" lines name an ItemRequirement (group 116): bAnyWeapon, bDualWielding,
# arItemLabels (the labels of ItemTypeDefinition.arItemLabels) with bRequireAllLabels.
# HYPOTHESIS: such a line counts while the weapon a blow is dealt with, or the one-handed thing beside
#   it, fits; unk_d160b0b (1 on PaladinShield alone, whose labels are the one-handed weapons') asks for a
#   thing in the other hand; any one label is enough without bRequireAllLabels.
# NOT COUNTED: a requirement with bAllArsenalSlot (every weapon of the arsenal at once).
# Kept for every Stats alike, as `given` is.
static var held: Array = []        # the weapon in hand, and the one-handed thing beside it
static var held_speed := 1.0       # its attacks per second (items.gd base.speed); 1 with none
static var met: Array = []         # the ItemRequirement SNOs what is held meets
const ITEM_REQUIREMENTS := 116
static var _needs := {}            # SNO -> its fields; read once
static var arms: Array = []        # all the weapons and off-hand things worn, a barbarian's whole arsenal
func _read_needs() -> void:
	_lock.lock()
	if _needs.is_empty():
		var got := {}
		for e in storage.toc_entries(ITEM_REQUIREMENTS):
			var r = JSON.parse_string(storage.record_json(int(e.id)))
			if r is Dictionary:
				got[int(e.id)] = {"any": int(r.get("bAnyWeapon", 0)) != 0, "dual": int(r.get("bDualWielding", 0)) != 0,
					"arsenal": int(r.get("bAllArsenalSlot", 0)) != 0, "beside": int(r.get("unk_d160b0b", 0)) != 0, "all": int(r.get("bRequireAllLabels", 0)) != 0,
					"labels": (r.get("arItemLabels", []) as Array).map(func(l): return int(l))}
		_needs = got
	_lock.unlock()


func hold(weapon: Dictionary, worn: Array = []) -> void:
	held = []
	held_speed = 1.0
	met = []
	arms = worn.filter(func(w): return w is Dictionary and String(w.get("kind", "")) in ["weapon", "offhand"]) if Rules.flag("fight.gear_counts", true) else []
	_read_needs()
	if weapon.is_empty() or not Rules.flag("fight.gear_counts", true):
		return
	held.append(weapon)
	held_speed = maxf(0.01, float((weapon.get("base", {}) as Dictionary).get("speed", 1.0)))
	if not weapon.get("two_handed", false):
		for w in worn:
			if w is Dictionary and not is_same(w, weapon) and String(w.get("kind", "")) in ["weapon", "offhand"] and not w.get("two_handed", false):
				held.append(w)
	for id in _needs:
		if meets(_needs[id], held):
			met.append(id)


# Whether a skill that asks for the ItemRequirement `req` (PowerDefinition.snoSkillRequirement: TwoHandedBludgeoning of
# Hammer of the Ancients, Ranged of Rapid Fire, DualWield of Double Swing) can be used with what is worn: with any one weapon, or any
# two things for one hand each, of all that is worn. HYPOTHESIS: the game takes that weapon out of the arsenal for the blow.
# OURS: one who wears nothing for his hands is not refused (his gear is not known, or he has none yet).
static func may_use(req: int) -> bool:
	if req <= 0 or arms.is_empty() or not _needs.has(req) or _needs[req].get("arsenal", false):
		return true
	for i in arms.size():
		if meets(_needs[req], [arms[i]]):
			return true
		for j in range(i + 1, arms.size()):
			if not arms[i].get("two_handed", false) and not arms[j].get("two_handed", false) and meets(_needs[req], [arms[i], arms[j]]):
				return true
	return false


static func meets(need: Dictionary, things: Array) -> bool:
	if need.get("arsenal", false):
		return false
	var weapons := 0
	var fits := false
	for t in things:
		if String(t.get("kind", "")) == "weapon":
			weapons += 1
		var has := 0
		for l in need.labels:
			if (t.get("labels", []) as Array).has(l):
				has += 1
		if has > 0 and (not need.all or has == (need.labels as Array).size()):
			fits = true
	if (need.dual and weapons < 2) or (need.get("beside", false) and things.size() < 2):
		return false
	return fits or ((need.dual or need.any) and (need.labels as Array).is_empty() and weapons > 0)


# What the lines of `name` give for the weapon kinds held, added up: the character window adds
# Damage_Percent_Bonus_Per_Weapon_Requirement#OneHanded and #DualWield.
func _weapon_gives(name: String) -> float:
	var sum := 0.0
	for id in met:
		sum += _gives(name, id)
	return sum


# The lines of `name` for the tags of a power (power_use "tags"), added up; a "Multiplicative_" name's
# multiply. HYPOTHESIS: a tag marked bSearchOnly (Search_Damage ...) is for the skill window's search alone.
func _tag_gives(name: String, basic: Dictionary) -> float:
	var sum := 0.0
	for t in basic.get("tags", []):
		var v := _gives(name, t)
		sum = (1.0 + sum) * (1.0 + v) - 1.0 if name.begins_with("Multiplicative_") else sum + v
	return sum


# ---- what a line may ask of the two in a fight ------------------------------------------------
# {near, elite, low, high: the foe; own_low, own_high: the hero}, for the "..._To_Near", "..._Vs_Elites",
# "..._To_Low_Health" lines (the game's words for them: close, elites, injured, healthy).
# Which ranks are elites a record says (ranks.gd); that a boss counts as one is a HYPOTHESIS.
# The string list PowerKeywords (227393) says the two of life: POWER_KEYWORD_HEALTHY "more than 80%",
#   POWER_KEYWORD_INJURED "less than 35%"; the numbers stand in no field read, so the rules carry them.
# OURS: how near "close" is (fight.near_range): no record or text read says it.
# What a form, a power he is under, a trap or a curse add: hero_states.gd. The states laid on a foe: states.gd.
func fight_state(gap: float, rarity: int, foe_life: float, own_life: float) -> Dictionary:
	var low := Rules.num("fight.low_health", 0.35)
	var high := Rules.num("fight.high_health", 0.8)
	return {"near": gap <= Rules.num("fight.near_range", 4.0), "elite": Ranks.counts_as_elite(rarity), "boss": rarity == Ranks.BOSS,
		"low": foe_life >= 0.0 and foe_life < low, "high": foe_life > high, "own_low": own_life >= 0.0 and own_life < low, "own_high": own_life > high}


# [line's name, what it asks]: the additive one; beside it "Multiplicative_<name>" multiplies.
const STATE_DAMAGE := [["Damage_Percent_Bonus_Vs_Elites", "elite"], ["Damage_Bonus_To_Near", "near"], ["Damage_Bonus_To_Far", "far"],
	["Damage_Bonus_To_Low_Health", "low"], ["Damage_Bonus_To_High_Health", "high"], ["Damage_Bonus_At_High_Health", "own_high"]]
const STATE_CRIT := [["Crit_Chance_Bonus_To_Near", "near"], ["Crit_Chance_Bonus_To_Far", "far"],
	["Crit_Percent_Bonus_To_Low_Health", "low"], ["Crit_Percent_Bonus_To_High_Health", "high"]]
const STATE_CRIT_DAMAGE := [["Crit_Damage_Bonus_To_Near", "near"], ["Crit_Damage_Bonus_To_Far", "far"]]
static func _is(state: Dictionary, what: String) -> bool:
	if what == "far":
		return state.has("near") and not state.near
	if what == "not_high":
		return state.has("high") and not state.high
	return state.get(what, false)


func _state_gives(lines: Array, state: Dictionary) -> float:
	var sum := 0.0
	for l in lines:
		if _is(state, l[1]):
			sum += _gives(l[0], l[2] if l.size() > 2 else -1)
	return sum


# The lines that ask for what is laid on the foe (states.gd of): the parameter "CC Type" is the kind of control, the
# parameter "Element" the kind of damage over time.
static func _per_kind(name: String, what: String, most: int) -> Array:
	return range(most).map(func(i): return [name, "%s%d" % [what, i], i])


static var LAID_DAMAGE: Array = _per_kind("Damage_Percent_Bonus_Vs_CC_Target", "cc", 14) + _per_kind("Damage_Percent_Bonus_Against_Dot_Type", "dot", 7) \
	+ [["Damage_Percent_Bonus_Vs_CC_All", "cc"], ["Vulnerable_Health_Damage_Bonus", "vulnerable"], ["Damage_Bonus_Percent_To_Weakened", "cc5"]]
static var LAID_CRIT: Array = _per_kind("Crit_Percent_Bonus_Vs_CC_Target", "cc", 14) + [["Crit_Percent_Bonus_Vs_CC_Target_Any", "cc"], ["Crit_Percent_Bonus_To_Vulnerable", "vulnerable"]]
static var LAID_CRIT_DAMAGE: Array = [["Crit_Damage_Percent_Bonus_Vs_CC_Target_Any", "cc"], ["Crit_Damage_Percent_Bonus_To_Vulnerable", "vulnerable"]]
static var LAID_REDUCTION: Array = _per_kind("Damage_Percent_Reduction_From_Dotted_Enemy", "dot", 7) + _per_kind("Damage_Percent_Reduction_From_CCed_Target", "cc", 14) \
	+ [["Damage_Percent_Reduction_From_CCed_Target_Any", "cc"], ["Damage_Percent_Reduction_From_Vulnerable_Target", "vulnerable"], ["Damage_Reduction_While_Crowd_Controlled", "own_cc"]]


# ---- what legendary powers give all the time ---------------------------------------------------
# The powers of the things worn, of the legendary paragon nodes and of the glyphs, read out of their
# descriptions (power_lines.gd says how, and what is hypothesis there): each line gives to every blow, or to
# those of some tags, skills, elements or weapon kinds, in some state of the two (fight_state).
# Those that last some seconds after an event wait in `timed`; power_events.gd says which of them run.
# NOT COUNTED: what asks for a state the game here has not, and what a power does (a new blast, a summons).
# Kept for every Stats alike, as `given` is.
const PowerLines = preload("res://viewer/power_lines.gd")
const SkillCalls = preload("res://viewer/skill_calls.gd")
static var told: Array = []
static var timed: Array = []     # those that begin with an event (power_events.gd): what may begin, not what runs
static var worn_times := 0       # how many times wear() was called

# What runs now on the hero, of one fight alone: combat.gd's `powers` holds it and tells it here.
var running: Array = []
var running_given := {}          # its armour, resistance, dodge ...: as `given`
func run_lines(lines: Array) -> void:
	running = lines
	running_given = gather([PowerLines.plain(lines)]) if not lines.is_empty() else {}


# What holds of the hero himself now (hero_states.gd now): "own_fortified", "own_berserk", "own_shapeshifted", "own_form:<n>", and "stack:<keyword>": how many.
var own_now := {}


func _fits(l: Dictionary, basic: Dictionary, state: Dictionary, damage_type: int) -> bool:
	for w in l.get("when", []):
		if not Array(String(w).split("|")).any(func(one): return _is(state, one) or own_now.has(one)):
			return false
	var has: Array = basic.get("tags", [])
	if l.has("tags") and not (l.tags as Array).any(func(t): return has.has(t)):
		return false
	if l.has("tags_all") and not (l.tags_all as Array).all(func(of): return (of as Array).any(func(t): return has.has(t))):
		return false
	if l.has("not_tags") and (has.is_empty() or (l.not_tags as Array).any(func(t): return has.has(t))):
		return false
	if l.has("powers") and not (l.powers as Array).has(int(basic.get("power", -1))):
		return false
	if l.has("elements") and not (l.elements as Array).has(damage_type):
		return false
	if l.has("not_elements") and (l.not_elements as Array).has(damage_type):
		return false
	return not l.has("weapons") or (l.weapons as Array).any(func(w): return met.has(w))


# [what the lines of `what` add, what they multiply by]; for "reduction" the second is what they let through.
func _told_gives(what: String, basic: Dictionary, state: Dictionary, damage_type: int) -> Array:
	var sum := 0.0
	var k := 1.0
	for l in told + running + state.get("felt", []):
		if l.what != what or not _fits(l, basic, state, damage_type):
			continue
		var v := float(l.v) * (float(own_now.get("stack:" + String(l.per_stack), 0)) if l.has("per_stack") else 1.0)
		if what in ["reduction", "cost", "cooldown"]:
			k *= clampf(1.0 - v, 0.0, 1.0)
		elif l.get("times", false):
			k *= 1.0 + v
		else:
			sum += v
	return [sum, k]


static var _rates := false
## How fast the cooldown of `use` runs: "Defensive Skills gain 40% increased Cooldown Reduction Rate ..., split amongst each equipped Defensive
## Skill". `bar`: the skills equipped.
func cooldown_rate(use: Dictionary, bar: Array) -> float:
	var sum := 1.0
	for l in told + running if _rates else []:
		if l.what == "rate" and _fits(l, use, {}, int(use.get("damage_type", 0))):
			sum += float(l.v) / (maxi(1, bar.filter(func(u): return u is Dictionary and _fits(l, u, {}, int(u.get("damage_type", 0)))).size()) if l.get("split", false) else 1)
	return maxf(0.0, sum)


## How many times as long what the skill does lasts: the lines "+n% <skill> Duration" and "<tag> Duration", and the powers' "longer".
func lasts_longer(use: Dictionary) -> float:
	var by_powers := _told_gives("longer", use, {}, int(use.get("damage_type", 0)))
	return maxf(0.0, 1.0 + _tag_gives("Per_Skill_Tag_Buff_Duration_Bonus_Percent", use) + (_gives("Power_Duration_Bonus_Pct", int(use.power)) if int(use.get("power", -1)) > 0 else 0.0) + by_powers[0]) * by_powers[1]


## A Deadly Strike, by the keyword's own text: "deal [100+100*Global_DeadlyStrikeDamage]x% increased damage. Critical Strikes cannot Deadly
## Strike." What a blow that is no critical one is multiplied by, by the draw `roll` (0..1): 1 for none.
func deadly_factor(basic: Dictionary, state: Dictionary, roll: float) -> float:
	var by_powers := _told_gives("deadly", basic, state, int(basic.get("damage_type", 0)))
	return 2.0 + _gives("Global_DeadlyStrikeDamage") if roll < (_gives("Global_DeadlyStrikeChance") + by_powers[0]) * by_powers[1] else 1.0


# ---- attack speed ------------------------------------------------------------------------------
# PowerDefinition.tAttackSpeed: the formula of a power's attacks per second, "Attacks_Per_Second_Total" on
# every weapon attack, "Attacks_Per_Second_Total * 1.25" on Bash, "1" on what no speed changes. The character
# window's own formula for that number:
#   (1 + Weapon_Speed_Percent_Bonus - ..._Reduction) * (1 + Min(1, Attack_Speed_Percent_Bonus - ..._Reduction) + ...)
# (the 1: globals flAttackSpeedBonusPassiveCap). The first bracket is the weapon's base.speed.
# HYPOTHESIS: the lines for a skill, a tag and Combined_Speed_Percent_Bonus go into the same sum, under the
#   same cap; the clip runs at its own speed at 1 attack per second.
# OURS: a power's own factor (Bash's 1.25) is left out while fight.power_speed is off, so that a hero with
#   nothing worn strikes as he did.
var most_attack_speed := 1.0   # flAttackSpeedBonusPassiveCap
func attacks_per_second(basic: Dictionary) -> float:
	var up := _gives("Attack_Speed_Percent_Bonus") + _gives("Combined_Speed_Percent_Bonus") - _gives("Attack_Speed_Percent_Reduction") \
		+ _tag_gives("Attack_Speed_Percent_Bonus_Per_Skill_Tag", basic)
	if int(basic.get("power", -1)) > 0:
		up += _gives("Attack_Speed_Percent_Bonus_For_Power", int(basic.power))
	var by_powers := _told_gives("speed", basic, {}, int(basic.get("damage_type", 0)))
	return held_speed * maxf(0.05, 1.0 + minf(most_attack_speed, up + by_powers[0])) * by_powers[1]


# How many times faster than its own speed the clip of a blow runs: 1 with nothing worn.
func attack_speed(basic: Dictionary) -> float:
	var from: Dictionary = basic.get("speed_from", {})
	var text := String(from.get("tAttackSpeed", ""))
	var rank := int(basic.get("rank", 1))
	var bare = formula_value(from, text, 0, rank, {"Attacks_Per_Second_Total": 1.0})
	var now = formula_value(from, text, 0, rank, {"Attacks_Per_Second_Total": attacks_per_second(basic)})
	if bare == null or now == null or float(bare) <= 0.0 or float(now) <= 0.0:
		return 1.0
	return float(now) if Rules.flag("fight.power_speed", false) else float(now) / float(bare)


# ---- dodge and block ---------------------------------------------------------------------------
# The character window's formulas:
#   dodge  Dodge_Chance_Bonus * (1 - Dodge_Chance_Reduction_Percent) + Dodge_Chance_Bonus_Additive
#          + Core_Stat_Dodge_Chance_Bonus, 0 with Cannot_Dodge; against a foe close by
#          1 - (1 - that) * (1 - Dodge_Chance_Bonus_Melee), one far off ..._Ranged
#   block  Min(Block_Chance, 1), and Block_Damage_Percent_Total of the blow is taken off (the table's
#          formula, its cap flMaxBlockDamageReductionPercentCap 0.8)
# HYPOTHESIS: a dodged blow does nothing at all; a blow is first dodged, then blocked; the block's share
#   multiplies with armour's. NOT COUNTED: Flat_Block_Amount ("Shield Block Value": what it does to a blow
#   is nowhere written); Evade_Movement_Dodge_Chance.
var most_block := 0.0   # flMaxBlockDamageReductionPercentCap
func dodge_chance(level: int, near := true) -> float:
	if _gives("Cannot_Dodge") > 0.0 or (given.is_empty() and running_given.is_empty()):
		return 0.0
	var plain := _gives("Dodge_Chance_Bonus") * (1.0 - _gives("Dodge_Chance_Reduction_Percent")) + _gives("Dodge_Chance_Bonus_Additive") \
		+ _number("Core_Stat_Dodge_Chance_Bonus", level)
	return clampf(1.0 - (1.0 - plain) * (1.0 - _gives("Dodge_Chance_Bonus_Melee" if near else "Dodge_Chance_Bonus_Ranged")), 0.0, 1.0)


func block_chance() -> float:
	return clampf(_gives("Block_Chance"), 0.0, 1.0)


func block_share(level: int) -> float:   # the part of a blocked blow that is taken off
	return clampf(_number("Block_Damage_Percent_Total", level), 0.0, 1.0)


# What a monster's power deals to the hero, from
#   the monster power's payload tDamage.tHitpointScalar    (0.02 the warg's bite, 0.04 a skeleton's blow)
#   LevelScaling row flMonsterDamageScalar                 the level's scalar (0.935 at level 1)
# Ours: what the share is a share of. No base for a monster's damage was found in the records
# (its "weapon" is the item type Natural, with no damage of its own), so MONSTER_DAMAGE_BASE
# times the hero's whole life at that level stands in for it; flDamageScalarOverride of
# ptMonsterData (1.33 on the warg and on the skeleton alike) is read but not applied, as
# flHPScalarOverride is not. Before armour and resistances: combat.gd takes let_through of it.
# ours (rules.gd fight.monster_damage_base, 2: a bite of 0.02 takes 4 % of the hero's life)
func monster_damage(scalar: float, level: int) -> float:
	return scalar * Rules.num("fight.monster_damage_base", 2.0) * player_life(level) * float(_rows.get(level, {}).get("flMonsterDamageScalar", 1.0))


# A class's basic attack, from its records: PlayerClass (group 74) whose snoActorMale or
# snoActorFemale is `actor` names snoDefaultBasicAttack; that power gives the share of the weapon's
# damage a hit deals (its payload's tDamage.tHitpointScalar, "SF_0": ptScriptFormulas[0]), its
# reach (tAttackRadius, a number or a script formula) and the effect on the one hit
# (snoTargetImpactEffectGroup). The power's name is the key of its animation in the actor's anim
# sets (Barbarian_WeaponAttack -> barM_DW_attk_weaponAttack in bar_skills_DW).
# {} when the actor is no player class. A reach may be a formula (formula_value): the warlock's
# "SF_2" is the number 1 (melee), the sorcerer's "SF_2" names another power's formula (15 m).
# Ours: a reach whose formula does not come to a number taken as RANGED_REACH.
# The clip a monster dies with: the entry of its anim sets named for the kind of damage that killed
# it, by eDamageType; then the plain physical one; then "Death" (things, and actors with no set of
# deaths). The order of the kinds is that of ActorDefinition.ptDeathData[0].arDeathEffectGroups
# (the warg's: none, fire, lightning, none, poison, shadow, holy); HYPOTHESIS: index 3 is cold.
# Not done: the overkill deaths (gib, cut in half, decapitate, lower body) and the choice among
# the "_muscle" / "_skeleton" forms.
const DEATH_KEYS := ["death_physical_default", "Death_Fire", "Death_Lightning", "Death_Frozen", "Death_Poison", "Death_Shadow", "Death_Holy"]
static func death_key(animations: Dictionary, damage_type: int) -> String:
	var tries := []
	if damage_type >= 0 and damage_type < DEATH_KEYS.size():
		tries.append(DEATH_KEYS[damage_type])
	tries.append(DEATH_KEYS[0])
	tries.append("Death")
	for k in tries:
		if animations.has(k):
			return k
	return ""


const PLAYER_CLASSES := 74
# ours (rules.gd fight.ranged_reach): m an aimed power reaches when its record gives no radius
var RANGED_REACH: float:
	get: return Rules.num("fight.ranged_reach", 12.0)
func basic_attack(actor: int) -> Dictionary:
	var c := class_of(actor)
	if c.is_empty() or not (c.record.get("snoDefaultBasicAttack") is Dictionary):
		return {}
	var out := power_use(actor, int(c.record.snoDefaultBasicAttack.get("sno", -1)), 1)
	# how fast the class runs, m/s: 4.5 on all, which the run clips of six of the eight have too (the druid's and the spiritborn's have none)
	out["runs"] = float(c.record.get("flAttributesRunSpeed", 0.0))
	return out


# The PlayerClass (group 74) whose snoActorMale or snoActorFemale is `actor`:
# {id, record, female}; {} when the actor is no player class.
var _classes := {}
func class_of(actor: int) -> Dictionary:
	if not _classes.has(actor):
		_classes[actor] = {}
		name_of(storage, actor)
		_read_needs()      # what else the play asks of the records when he changes his things
		for e in storage.toc_entries(PLAYER_CLASSES):
			var c = JSON.parse_string(storage.record_json(int(e.id)))
			if not (c is Dictionary):
				continue
			for k in ["snoActorMale", "snoActorFemale"]:
				if c.get(k) is Dictionary and int(c[k].get("sno", -1)) == actor:
					_classes[actor] = {"id": int(e.id), "record": c, "female": k == "snoActorFemale"}
					_core_benefit(int(e.id))
			if not (_classes[actor] as Dictionary).is_empty():
				break
	return _classes[actor]


# The tags of a power's record, as unsigned hashes (power_use "tags").
static func _tags_of(p: Dictionary) -> Array:
	var out := []
	var rows: Array = (p.get("arSkillTags", []) as Array).duplicate()
	rows.append(p.get("tPrimaryTag", {}))
	for r in rows:
		if not (r is Dictionary) or int(r.get("bSearchOnly", 0)) != 0 or r.get("gbidSkillTag") == null:
			continue
		var g = r.gbidSkillTag
		var h := (g as String).hex_to_int() if g is String else int(g)
		if h != 0 and h != -1 and h != 0xFFFFFFFF and not out.has(h & 0xFFFFFFFF):
			out.append(h & 0xFFFFFFFF)
	return SkillRemaps.tags(p, out, mods.get(int(p.get("__sno", -1)), {}))


# What kind of damage a power does, with the upgrades bought of it (skill_remaps.gd).
static func damage_type_of(p: Dictionary) -> int:
	return SkillRemaps.damage_type(p, _tags_of(p)) if mods.has(int(p.get("__sno", -1))) else int(p.get("eDamageType", 0))


# What using a power (group 29) means for the hero `actor`, at the skill's `rank` (sLevel in its
# formulas; 0: the hero's own, rank_of; "rank_key" tells what it was read by): the basic attack and every skill alike. {} when the actor is no player class or
# the power cannot be read.
#   "scalar"        the share of the weapon's damage one hit deals: tDamage.tHitpointScalar of the
#                   first of arPayloads that deals damage (Bash: "SF_1" = 0.9 x SkillRankBonus)
#   "class_scalar", "variance", "impact"   that payload's eClassBaseDamageScalar, tDamageVariance,
#                   snoTargetImpactEffectGroup (else snoNormalHitEffectGroup)
#   "reach"         tAttackRadius; "ranged": ePowerTargetingType not 0 (9 on the sorcerer's basic
#                   attack, 0 on the seven others'), or a reach that does not come to a number
#                   (ours: RANGED_REACH then)
#   "cooldown"      tCooldownTime, s; "charges": tMaxCharges, "recharge": tRechargeTime
#   "costs"         arResourceCosts as [{type (eType: the resource, as the class's
#                   tPrimaryResource.eType), cost (tInitialCost), least (tMinRequired)}], those
#                   that come to more than 0. A skill held down (tChannellingCost, no tInitialCost) has "second" too:
#                   what a second of it takes, by its description's own formula (power_lines.gd held). The text's
#                   {Resource Cost} is tMinRequired there: all six such texts come right so, by the second where
#                   tChannellingCost is a beat's (Whirlwind 15, a beat of 0.43 s 6.5) and by the beat where the text
#                   divides by it (Incinerate). One without such a text takes its tMinRequired for a use
#   "cost_share", "wait_share"   tResourceCostReductionCoefficient, tCooldownReductionCoefficient: how much of
#                   the reductions counts for it
#   "gives"         what it gives back, by its description (power_lines.gd gains): [{type, v, per}]. HYPOTHESIS:
#                   PowerFinalizedAttackSpeed in such a number is 1, the clip's own speed
#   "lays"          what its blow leaves on the foe (_lays_of)
#   "own"           what it gives the hero himself (_own_of), "sign": the picture of that while it lasts
#   "calls"         whom it calls to his side (_calls_of)
#   "zones"         the places it takes, and what befalls those in them (_zones_of)
#   "harmless"      its description tells of no damage (power_lines.gd _own): its use strikes nobody, whatever "scalar" says
#   "move"          how it carries the hero (hero_moves.gd read), {} for one that does not
#   "cast"          snoCastingEffectGroup; "damage_type": eDamageType; "learned": bMustBeLearned
#   "tags"          the hashes of tPrimaryTag and arSkillTags (rows of the table SkillTags: Bash has
#                   Skill_Primary_Basic, Skill_Bludgeoning, Skill_Martial), without the bSearchOnly ones
#   "speed_from"    tAttackSpeed's formula and the script formulas it may name (attack_speed)
#   "female"        the actor is the class's snoActorFemale (an anim set's entry may name another
#                   clip for her, snoFemaleOverrideAnim); "class": the class record
# Not read: the other payloads (a second hit, fortify), the buffs it lays, its channelling.
# ---- the class's second resource -------------------------------------------------------------------
# PlayerClassDefinition.tSecondaryResource.eType: the rogue's combo points (4), the warlock's dominance (11), -1 of the others.
#   {type, name (UIToolTips ResourceDesc_<kind>, its title), points, most, level}
# points: it is given by a power of the class's own data (arRogueSpecData[].snoSpecPower) whose text says that the basic
#   skills now generate it (power_lines.gd _points), from its nUnlockLevel on; the most is what the skills' texts tell of (3).
# HYPOTHESIS: all the points are spent by a skill that tells of them; that skill's blow is as many times stronger as the
#   payload its text names for so many points is than its own.
# OURS: there is no choosing of a specialization here: he has that one from its level on (rule fight.combo_points); the most
#   of dominance and what a second gives (fight.second_resource_max, fight.second_resource_regen): no record read holds
#   them, the text says "Regenerated slowly over time".
# NOT COUNTED: what points give besides damage (more arrows, speed, lucky hits); dominance by soul shards and Metamorphosis.
const POINTS_ON := "RogueComboPointsEnabled"      # the function the records ask by
static var seconds := {}         # eType -> second_of's answer, of the classes read
func second_of(c: Dictionary) -> Dictionary:
	if c.is_empty():
		return {}
	if c.has("second"):
		return c.second
	var type := int(c.record.get("tSecondaryResource", {}).get("eType", -1)) if c.record.get("tSecondaryResource") is Dictionary else -1
	if type >= 0 and PowerLines.comes_from(storage, type).is_empty():
		return {}                   # the texts are not read (no English ones): not known, and not kept as an answer
	var out := {}
	if type >= 0:
		var said := GameText.plain(String(storage.text(PowerLines.RESOURCE_WORDS, "ResourceDesc_" + String(PowerLines.RESOURCE_KINDS.get(type, "")))))
		out = {"type": type, "name": said.get_slice(":", 0).strip_edges(), "points": false, "most": 0, "level": 1}
		var by := PowerLines.points_by(storage)
		for part in c.record.values():
			for list in (part as Dictionary).values() if part is Dictionary else []:
				for e in list if list is Array else []:
					if e is Dictionary and e.get("snoSpecPower") is Dictionary and by.has(int(e.snoSpecPower.get("sno", -1))):
						out.points = true
						out.level = int(e.get("nUnlockLevel", 1))
						out.most = PowerLines.points_most(storage)
		_lock.lock()
		var all := seconds.duplicate()
		all[type] = out
		seconds = all
		_lock.unlock()
	c["second"] = out
	return out


# [how many times stronger the blow is with 1, 2, 3 points]; [] for a skill that spends none.
func _by_points(p: Dictionary, sno: int, rank: int) -> Array:
	var told_of: Dictionary = PowerLines.points(storage).get(sno, {})
	var known := AT_ONE.merged({"attributes": 0.0, POINTS_ON: 1.0})
	for on in told_of.get("if", []):
		var v = formula_value(p, String(on), 0, rank, known)
		if v == null or float(v) == 0.0:
			return []
	var scalar := func(n: String):
		var id := GameText.token_hash(n)
		for pl in p.get("arPayloads", []):
			if pl is Dictionary and (int(pl.get("dwID", 0)) & 0xFFFFFFFF) == id and pl.get("tDamage") is Dictionary:
				return formula_value(p, String((pl.tDamage.get("tHitpointScalar", {}) as Dictionary).get("formula", "")), 0, rank, known)
		return null
	var out := []
	for i in (told_of.get("by", []) as Array).size():
		var n := String(told_of.by[i])
		var bare = scalar.call(n.trim_suffix("_%dCP" % (i + 1)))
		if bare == null:
			bare = scalar.call(String(told_of.first))
		var with = scalar.call(n)
		if bare == null or with == null or float(bare) <= 0.0:
			return []
		out.append(float(with) / float(bare))
	return out


const HeroMoves = preload("res://viewer/hero_moves.gd")
const SkillRemaps = preload("res://viewer/skill_remaps.gd")
const States = preload("res://viewer/states.gd")
const AT_ONE := {"Attacks_Per_Second_Total": 1.0, "PowerFinalizedAttackSpeed": 1.0}
func power_use(actor: int, sno: int, rank := 0) -> Dictionary:
	var c := class_of(actor)
	var p = power_record(sno) if sno > 0 and not c.is_empty() else null
	if not (p is Dictionary):
		return {}
	var read_by := rank_key
	SkillRemaps.prepare(storage)
	if rank <= 0:
		rank = rank_of(sno, _tags_of(p))
	var out := {"icon": int(p.get("hIconNormal", 0)), "power": sno, "rank_key": read_by, "actor": actor, "name": String(storage.sno_info(sno).get("name", "")), "rank": rank, "scalar": 1.0, "reach": 1.0, "impact": -1, "ranged": false,
		"damage_type": damage_type_of(p), "female": bool(c.female), "class_scalar": 0, "variance": 0.0, "cast": -1, "class": int(c.id),
		"cooldown": 0.0, "charges": 0, "recharge": 0.0, "costs": [], "learned": int(p.get("bMustBeLearned", 0)) != 0}
	var pictures := PowerFields.icons(p, mods.get(sno, {}))
	out.icon = pictures[0]
	out["icon_off"] = pictures[1]
	out["sheath"] = int(p.get("bForceSheath", 0)) != 0
	out["needs_foe"] = int(p.get("bRequiresActorTarget", 0)) != 0
	out["town"] = int(p.get("bUsableInTown", 1)) != 0
	var whose := int(p.snoClassRequirement.get("sno", -1)) if p.get("snoClassRequirement") is Dictionary else -1
	out["others_class"] = whose > 0 and whose != int(c.id)
	out["tags"] = _tags_of(p)
	out["remap"] = SkillRemaps.remap(p, int(out.damage_type), out.tags)
	out["needs"] = int(p.snoSkillRequirement.get("sno", -1)) if p.get("snoSkillRequirement") is Dictionary else -1
	out["speed_from"] = {"__sno": sno, "tAttackSpeed": p.get("tAttackSpeed", {}).get("formula", ""), "ptScriptFormulas": p.get("ptScriptFormulas", [])}
	if p.get("snoCastingEffectGroup") is Dictionary:
		out.cast = int(p.snoCastingEffectGroup.get("sno", -1))
	out.cast = SkillRemaps.group(p.get("arCastingEffectOverridesByVisualRemap"), int(out.remap), "snoCastingEffectGroup", int(out.cast))
	var value := func(d, key: String):   # the number of a formula field, or null
		return _bare_value(p, String(d.get(key, {}).get("formula", "")), rank) if d is Dictionary and d.get(key) is Dictionary else null
	out.scalar = 0.0
	out["lucky"] = _lucky_of(p, {}, rank)
	# the blow is the first payload that does damage. OURS: with upgrades bought, the first that does it without them too, so
	# that an upgrade's own payload (a second burst) does not stand for the skill's blow; else the first that does any.
	var blows: Array = p.get("arPayloads", []).filter(func(x): return x is Dictionary)
	if mods.has(sno):
		var own := blows.filter(func(x):
			var bare = formula_value(p, String((x.get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "")), 0, rank, BARE) if x.get("tDamage") is Dictionary else null
			return bare != null and float(bare) > 0.0)
		blows = own + blows.filter(func(x): return not own.has(x))
	for pl in blows:
		var s = value.call(pl.get("tDamage", {}), "tHitpointScalar")
		if s == null or float(s) <= 0.0:
			continue
		out.scalar = s
		for k in ["snoTargetImpactEffectGroup", "snoNormalHitEffectGroup"]:
			if pl.get(k) is Dictionary and int(out.impact) <= 0:
				out.impact = int(pl[k].get("sno", -1))
		out["hit"] = HitLooks.of_payload(pl)
		out["lucky"] = _lucky_of(p, pl, rank)
		out.class_scalar = int(pl.get("eClassBaseDamageScalar", 0))
		var dv := PowerFields.spread(pl, func(text): return _bare_value(p, text, rank))
		if dv >= 0.0:
			out.variance = dv
			out["own_spread"] = true
		out["sounds"] = PowerFields.sounds(p, pl)
		break
	var r = formula_value(p, String(p.tAttackRadius.get("formula", "")), 0, rank) if p.get("tAttackRadius") is Dictionary else null
	if r != null:
		out.reach = r
	else:
		out.reach = RANGED_REACH
		out.ranged = true
	if int(p.get("ePowerTargetingType", 0)) != 0:
		out.ranged = true
		# Ours: an aimed power whose tAttackRadius is 0 (a bolt, a shout: Sorcerer_FrostBolt,
		# Rogue_Heartseeker) reaches RANGED_REACH; how far its missile or its ring goes is in
		# the actors and buffs it makes, not read here.
		if float(out.reach) <= 0.0:
			out.reach = RANGED_REACH
	for k in [["cooldown", "tCooldownTime"], ["recharge", "tRechargeTime"], ["charges", "tMaxCharges"]]:
		var v = value.call(p, k[1])
		if v != null:
			out[k[0]] = int(v) if k[0] == "charges" else float(v)
	for rc in p.get("arResourceCosts", []):
		if not (rc is Dictionary):
			continue
		# a beat's length and its cost both go by the hero's speed, a second's cost does not: at the speed 1
		var beat := func(key: String): return _bare_value(p, String(rc.get(key, {}).get("formula", "")), rank, AT_ONE) if rc.get(key) is Dictionary else null
		var cost = beat.call("tInitialCost")
		var least = beat.call("tMinRequired")
		var held = beat.call("tChannellingCost")
		var by_second := String(PowerLines.held(storage).get(sno, ""))
		if by_second != "" and (cost == null or float(cost) <= 0.0) and held != null and float(held) > 0.0 and least != null:
			var second = formula_value(p, by_second, 0, rank, AT_ONE.merged({"RESOURCE_COST": float(least)}))
			if second != null and float(second) > 0.0:
				(out.costs as Array).append({"type": int(rc.get("eType", -1)), "cost": 0.0, "least": float(least), "second": float(second)})
				continue
		if cost != null and float(cost) <= 0.0 and held != null and float(held) > 0.0 and least != null:
			cost = least
		if cost != null and float(cost) > 0.0:
			(out.costs as Array).append({"type": int(rc.get("eType", -1)), "cost": float(cost), "least": float(least) if least != null else float(cost)})
	for k in [["cost_share", "tResourceCostReductionCoefficient"], ["wait_share", "tCooldownReductionCoefficient"]]:
		var v = value.call(p, k[1])
		out[k[0]] = clampf(float(v), 0.0, 1.0) if v != null else 1.0
	out["gives"] = []
	for g in PowerLines.gains(storage).get(sno, []):
		if g.has("mod") and not (mods.get(sno, {}) as Dictionary).has(int(g.mod)):
			continue
		var holds = formula_value(p, String(g["if"]), 0, rank, {POINTS_ON: 1.0}) if String(g["if"]) != "" else 1.0
		var v = formula_value(p, String(g.f), 0, rank, {"PowerFinalizedAttackSpeed": 1.0})
		if holds != null and float(holds) != 0.0 and v != null:
			(out.gives as Array).append({"type": int(g.type) if int(g.type) != PowerLines.SECOND else int(c.record.get("tSecondaryResource", {}).get("eType", -1)), "v": float(v), "per": String(g.per)})
			var every = formula_value(p, String(g.every), 0, rank) if g.has("every") else null      # each so many hits
			if every != null:
				(out.gives as Array).back()["every"] = maxi(1, int(every))
	out["lays"] = _lays_of(p, PowerLines.lays(storage).get(sno, []), rank)
	# (a payload's bApplyVulnerableDebuff is not taken here: 41 of the heroes' skills have it, nearly all on a payload of an upgrade,
	# whose text says so; the blow of Paladin_Purify would leave it without the upgrade bought)
	var says := _said_of(p, PowerLines.own(storage).get(sno, {}), rank)
	out["own"] = _own_of(p, says.lines, rank)
	var sets_off: Dictionary = says.get("triggers", {})
	if not sets_off.is_empty() and _told_number(p, String(sets_off.seconds), rank) > 0.0:
		(out.own as Array).append({"what": "triggers", "n": -1, "v": 0.0, "stacks": 1, "seconds": _told_number(p, String(sets_off.seconds), rank), "powers": sets_off.powers})
	out["harmless"] = says.harmless
	out["sign"] = _sign_of(p, says.lines)
	out["calls"] = _calls_of(p, PowerLines.own(storage).get(sno, {}), says, rank)
	if not (out.calls as Array).is_empty():
		out["pet"] = _pet_of(p, c.record)
	if (out.calls as Array).any(func(k): return not k.command and not k.passive):
		out.harmless = true      # the blows are of those it calls, and what they leave
		out.lays = []
	out["zones"] = _zones_of(p, PowerLines.own(storage).get(sno, {}), says, out.lays, rank)
	for z in out.zones:
		if z.alone:      # nothing of it is struck by himself
			out.harmless = true
			out.lays = []
		else:
			out.lays = (out.lays as Array).filter(func(l): return not l.has("dot") or not (z.dots as Array).any(func(d): return int(d.dot) == int(l.dot)))
	out["move"] = HeroMoves.read(p, func(text: String): return formula_value(p, text, 0, rank))      # whether it carries him
	if not (out.move as Dictionary).is_empty():
		out.move["coll"] = CollisionFlags.of_power(storage, p)
	out["controls"] = States.words_of(p, func(text: String): return formula_value(p, text, 0, rank))
	_stacks_of(p, sno, out, PowerLines.own(storage).get(sno, {}), says, rank)
	out["recasts"] = _recasts_of(p)
	out["recast_for"] = _told_number(p, String((p.get("tRecastTimeoutSeconds", {}) as Dictionary).get("formula", "")), rank)
	out["second"] = second_of(c)
	out["by_points"] = _by_points(p, sno, rank) if out.second.get("points", false) else []
	return out


# The chance of a lucky hit of a blow of the power (0..1): its payload's own, else the power's (both in hundredths).
func _lucky_of(p: Dictionary, pl: Dictionary, rank: int) -> float:
	var of = pl.get("tCombatEffectOverride") if int(pl.get("bHasCombatEffectOverride", 0)) != 0 else p.get("tCombatEffectChance")
	var v = _bare_value(p, String(of.get("formula", "")), rank) if of is Dictionary else null
	return clampf(float(v) / 100.0, 0.0, 1.0) if v != null else 0.0


# The number of a balance table's entry (the records write it in hexadecimal); -1: none.
static func _gbid(v) -> int:
	var n := (v as String).hex_to_int() & 0xFFFFFFFF if v is String else int(v) & 0xFFFFFFFF if v != null else 0xFFFFFFFF
	return -1 if n == 0xFFFFFFFF else n


# The kinds of companions over whom the game shows a bar of life: the rows of PetTypes with bHasMinionHealthBar.
static var _pets_with_life = null
func _with_life() -> Dictionary:
	if _pets_with_life == null:
		var got := {}
		for e in storage.toc_entries(20):
			if String(e.name) == "PetTypes":
				var r = JSON.parse_string(storage.record_json(int(e.id)))
				for t in (r.get("ptData", []) if r is Dictionary else []):
					for row in t.get("tEntries", []):
						if int(row.get("bHasMinionHealthBar", 0)) != 0:
							got[GameText.token_hash(String(row.tHeader.szName)) & 0xFFFFFFFF] = true
		_pets_with_life = got
	return _pets_with_life


# What kind of companion it calls: {"type": PetType's gbid (arPetSpawns[].gbidType, of the power or of its linked passive one), "unit": its
# place in the class's army (tNecroData.arNecroArmyUnitTypes[], known by gbidPetType)}, -1 for none.
func _pet_of(p: Dictionary, of_class: Dictionary) -> Dictionary:
	var out := {"type": -1, "unit": -1, "bar": false}
	var spawns: Array = p.get("arPetSpawns", [])
	for l in p.get("arLinkedPassivePowers", []) if spawns.is_empty() else []:
		var linked = power_record(int(l.get("sno", -1))) if l is Dictionary else null
		if linked is Dictionary and spawns.is_empty():
			spawns = linked.get("arPetSpawns", [])
	for s in spawns:
		if s is Dictionary and s.get("gbidType") != null:
			out.type = _gbid(s.gbidType)
			break
	out.bar = _with_life().has(out.type)
	var army = of_class.get("tNecroData")
	var units: Array = army.get("arNecroArmyUnitTypes", []) if army is Dictionary and out.type != -1 else []
	for i in units.size():
		if units[i] is Dictionary and _gbid(units[i].get("gbidPetType")) == out.type:
			out.unit = i
	return out


# A formula's number; when it names what is not known here (an attribute, a season's or an item's function), the number with those at 0:
# HYPOTHESIS, as in _lays_of, they are bonuses he has not. null for what does not come out even so.
func _bare_value(p: Dictionary, text: String, rank: int, known := {}):
	var v = formula_value(p, text, 0, rank, known)
	return v if v != null or text == "" else formula_value(p, text, 0, rank, known.merged({"attributes": 0.0}))


# The evade: the power named "Evade" (group 29), one for every class. As power_use, with
#   "evade": {cooldown (tCooldownTime), charges (tMaxCharges), recharge (tRechargeTime), seconds (the first arBuffs'
#       tDuration: 0.4 s), ptScriptFormulas}: the formulas, worked out by evade_now() as he is dressed then
#   "phase": the phase it begins with (ptPhaseInitialization[0].arPhaseJumps[0].tPhaseToJumpTo), which the clip's
#       permutations are named by (tPhaseName).
# HYPOTHESIS: the first buff is the evade's own time.
const EVADE := "Evade"
func evade(actor: int) -> Dictionary:
	var out := power_use(actor, power_named(EVADE))
	if out.is_empty():
		return {}
	var p = JSON.parse_string(storage.record_json(int(out.power)))
	var of := {"ptScriptFormulas": p.get("ptScriptFormulas", [])}
	for k in [["cooldown", "tCooldownTime"], ["charges", "tMaxCharges"], ["recharge", "tRechargeTime"]]:
		of[k[0]] = String(p.get(k[1], {}).get("formula", ""))
	out["coll"] = CollisionFlags.of_power(storage, p)      # whom he passes by while he evades
	var buffs: Array = p.get("arBuffs", [])
	of["seconds"] = String((buffs[0] as Dictionary).get("tDuration", {}).get("formula", "")) if not buffs.is_empty() else ""
	out["evade"] = of
	out["phase"] = -1
	for i in p.get("ptPhaseInitialization", []):
		for j in i.get("arPhaseJumps", []):
			if int(out.phase) < 0:
				out.phase = int(j.get("tPhaseToJumpTo", -1))
	return out


## What an evade is now: {most (how many in a row), one (s till the next one is back), seconds, faster, faster_for (s)}.
## Reads no record. NOT COUNTED: things that change the power itself (ItemIsEquipped, AffixIsEquipped), the attack
## speed, unhindered and lessened damage it gives (Evade_Grants_AttackSpeed, Generic_Evade_Unhindered,
## Damage_Reduction_During_Evade), Evade_Movement_Dodge_Chance.
func evade_now(use: Dictionary) -> Dictionary:
	var of: Dictionary = use.get("evade", {})
	var known := {"ItemIsEquipped": 0.0}
	for n in ["Evade_Max_Charges", "Evade_Movement_Speed", "Evade_Movement_Speed_Duration", "Evade_Reduce_Cooldown_On_Attack"]:
		known[n] = _gives(n)
	var value := func(k: String) -> float:
		var v = formula_value(of, String(of.get(k, "")), 0, 1, known)
		return float(v) if v != null else 0.0
	var charges := int(value.call("charges"))
	return {"most": maxi(1, charges), "one": HeroResource.wait(self, use, value.call("recharge" if charges > 0 else "cooldown")),
		"seconds": value.call("seconds"), "faster": known.Evade_Movement_Speed, "faster_for": known.Evade_Movement_Speed_Duration}


# The power of that name; -1 when there is none.
func power_named(name: String) -> int:
	if _power_names.is_empty():
		for e in storage.toc_entries(POWERS):
			_power_names[String(e.name)] = int(e.id)
	return int(_power_names.get(name, -1))


static func _dot_formula(b: Dictionary) -> String:
	return String(((b.get("tDOT", {}) as Dictionary).get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", ""))


# The states a skill's description names (power_lines.gd lays), with the record's numbers: [{cc, seconds, v} | {dot,
# seconds, scalar (a second's share of the weapon's damage), class_scalar, damage_type, stacks} | {vulnerable, seconds
# (0: the globals')}], with chance and every. One whose numbers do not come out is left out.
# HYPOTHESIS: a bonus named in such a formula (an attribute, a season's thing) is 0; a buff's eDamageType 0 is the skill's own kind.
func _lays_of(p: Dictionary, said: Array, rank: int) -> Array:
	var out := []
	var buffs := {}
	for b in p.get("arBuffs", []):
		if b is Dictionary:
			buffs[int(b.get("dwID", 0)) & 0xFFFFFFFF] = b
	var value := func(text: String):
		if text.begins_with("@"):
			text = String((buffs.get(int(text.substr(1)), {}) as Dictionary).get("tDuration", {}).get("formula", ""))
		return formula_value(p, text, 0, rank, {"attributes": 0.0})
	for l in said:
		var one := {}
		var whole := true
		for k in ["seconds", "v", "chance", "every"]:
			if l.has(k):
				var got = value.call(String(l[k]))
				whole = whole and got != null
				one[k] = float(got) if got != null else 0.0
		if l.has("dot"):
			var b: Dictionary = buffs.get(int(l.dot), {})
			var d: Dictionary = b.get("tDOT", {})
			# HYPOTHESIS: "SF_1 * SF_10" where another buff of the record deals SF_1: made for the text, a second's share times the seconds (Blizzard)
			var share := _dot_formula(b)
			var a_second := share.get_slice(" * ", 0)
			if share.count(" * ") == 1 and buffs.values().any(func(o): return _dot_formula(o) == a_second):
				share = a_second
			var scalar = value.call(share)
			var lasts = value.call("@%d" % int(l.dot))
			if scalar == null or lasts == null or float(scalar) <= 0.0:
				continue
			var most = value.call(String(b.get("tMaxStackCount", {}).get("formula", "1")))
			var kind := int(d.get("eDamageType", 0))
			one.merge({"dot": int(l.dot), "seconds": float(lasts), "scalar": float(scalar), "class_scalar": int(d.get("eClassBaseDamageScalar", 0)),
				"damage_type": kind if kind > 0 else damage_type_of(p), "stacks": maxi(1, int(most)) if most != null else 1}, true)
		elif l.has("cc"):
			one["cc"] = int(l.cc)
			for b in buffs.values():      # how much more it gives to a boss's stagger (stagger.gd)
				var c: Dictionary = b.get("tCrowdControl", {})
				var times = value.call(String((c.get("tStaggerMultiplier", {}) as Dictionary).get("formula", ""))) if int(c.get("dwCCFlags", 0)) & (1 << int(l.cc)) else null
				if times != null and float(times) != 1.0:
					one["stagger"] = float(times)
		else:
			one["vulnerable"] = true
		if whole:
			out.append(one)
	return out


## What a stack of each keyword is: name -> {power, what, v, times, each, most, lasts (s, 0 without end), lost}, from the powers that bear the keywords' names.
var _stack_kinds := {}
var _stack_key := -1
func stack_kinds() -> Dictionary:
	if _stack_key != rank_key:
		_stack_key = rank_key
		_stack_kinds = {}
		var told: Dictionary = PowerLines.told(storage).get("stacks", {})
		for name in told:
			var k: Dictionary = told[name]
			var p = power_record(int(k.power)) if int(k.power) > 0 else {}
			if not (p is Dictionary):
				continue
			var lasts := _told_number(p, String(k.lasts), 1) if String(k.lasts) != "" else 0.0
			for b in p.get("arBuffs", []) if not k.lost else []:
				if b is Dictionary and lasts <= 0.0 and _told_number(p, String(b.get("tMaxStackCount", {}).get("formula", "")), 1) > 1.0:
					lasts = _told_number(p, String(b.get("tDuration", {}).get("formula", "")), 1)
			var v := _told_number(p, String(k.f), 1)
			var most := roundi(_told_number(p, String(k.most), 1))
			var forms: Array = (k.get("lines", []) as Array).map(func(l): return {"what": l.what, "v": _told_number(p, String(l.f), 1), "times": l.times}.merged({"tags": (l.tags as Array).map(func(t): return int(t))} if l.has("tags") else {}))
			if k.has("lines") and not forms.is_empty() and lasts <= 0.0 and not (p.get("arBuffs", []) as Array).is_empty():      # (its one buff is the form)
				lasts = _told_number(p, String(p.arBuffs[0].get("tDuration", {}).get("formula", "")), 1)
			elif k.has("lines"):
				lasts = 0.0
			if k.has("lines") and most > 0 or v > 0.0 and most > 0:
				_stack_kinds[name] = {"lines": forms, "power": int(k.power), "icon": _heap_icon(p), "what": k.what, "v": v, "times": k.times, "each": k.each, "most": most, "lasts": lasts, "lost": k.lost}
	return _stack_kinds


## What a foe's mark does (way_lines.gd): the keyword -> {seconds, v}.
func marks() -> Dictionary:
	return PowerLines.ways(storage).marks


## What the damage of the class's kind of servant `unit` is multiplied by through the ways chosen.
func pet_times(unit: int) -> float:
	var k := 1.0
	for w in way_acts:
		if int(w.get("unit", -2)) == unit and w.act in ["pet_more", "pet_less"]:
			k *= 1.0 + float(w.v) * (1.0 if w.act == "pet_more" else -1.0)
	return maxf(0.0, k)


func told_weakened() -> float:
	return float(PowerLines.told(storage).get("weakened", 0.0))


# The picture of what heaps up: the first of its buffs shown in the interface that has one, else the power's own.
func _heap_icon(p: Dictionary) -> int:
	for b in p.get("arBuffs", []):
		if b is Dictionary and int(b.get("bVisibleInUI", 0)) != 0 and int(b.get("hIcon", 0)) != 0:
			return int(b.hIcon)
	return int(p.get("hIconNormal", 0))


# What the skill heaps up and spends, and what its bought upgrades add (skill_stacks.gd), with the record's numbers: "gives_stacks", "pays", "heap", and the
# upgrades' own lines for "own"; "lasting": the longest time of what it does, for "every second for the duration".
func _stacks_of(p: Dictionary, sno: int, out: Dictionary, told_of: Dictionary, says: Dictionary, rank: int) -> void:
	var from := [says.get("stacks", {})]
	for m in told_of.get("mods", []):
		if (mods.get(sno, {}) as Dictionary).has(int(m.mod)):
			from.append(m.stacks)
			(out.own as Array).append_array(_own_of(p, m.lines, rank))
	out["lasting"] = 0.0
	for l in out.own + out.zones + out.calls:
		out.lasting = maxf(out.lasting, float(l.get("seconds", 0.0)))
	out["gives_stacks"] = []
	out["pays"] = []
	out["heap"] = {}
	for f in from:
		for g in f.get("gives", []):
			var one: Dictionary = (g as Dictionary).duplicate()
			one["v"] = _told_number(p, String(g.f), rank)
			for k in ["every", "nth", "chance"]:
				one[k] = _told_number(p, String(g[k]), rank)
			if String(g.get("lasts", "")) != "":
				one["lasts"] = _told_number(p, String(g.lasts), rank)
			one["spread"] = out.lasting if String(g.get("spread", "")) == "@its" else _told_number(p, String(g.get("spread", "")), rank)
			if one.v > 0.0 and (String(g.chance) == "" or float(one.chance) > 0.0) and (String(g.nth) == "" or float(one.nth) > 0.0) and (g.at != "second" or float(one.every) > 0.0):
				out.gives_stacks.append(one)
		for g in f.get("pays", []):
			var v := _told_number(p, String(g.f), rank)
			var take: int = 1 << 20 if g.take == "all" else roundi(_told_number(p, String(g.take), rank))
			if v > 0.0 and (g.take == "" or take > 0):
				out.pays.append({"kind": g.kind, "take": take, "v": v, "each": g.each, "most": _told_number(p, String(g.most), rank)})
		var h: Dictionary = f.get("heap", {})
		if not h.is_empty():
			var v := _told_number(p, String(h.f), rank)
			var most: float = _told_number(p, String(h.n), rank) if h.has("n") else _told_number(p, String(h.most), rank) / maxf(v, 1e-6)
			if v > 0.0 and most >= 1.0:
				out.heap = {"power": sno, "icon": _heap_icon(p), "what": h.what, "v": v, "times": h.times, "each": true, "most": roundi(most), "lasts": out.lasting if not (h.on as Array).is_empty() else 0.0, "lost": h.lost,
					"full": _told_number(p, String(h.full), rank), "on": h.on, "more": []}
	if not (out.heap as Dictionary).is_empty():
		for f in from:
			for m in f.get("more", []):
				var v := _told_number(p, String(m.f), rank)
				if v > 0.0:
					out.heap.more.append({"what": m.what, "v": v, "least": roundi(_told_number(p, String(m.least), rank)) if String(m.least) != "" else 0})


# The powers that further uses play, by the record (arRecastPowerSequence[].tAutomaticRecastStartInfo.snoRecastPower): Iron Maelstrom's second and
# third attack. [{power, if: [[upgrade, inverse]]}]. One without a power (bManuallyStartPower: the skill's own script goes on) is not read.
func _recasts_of(p: Dictionary) -> Array:
	var out := []
	for e in p.get("arRecastPowerSequence", []):
		var to = (e.get("tAutomaticRecastStartInfo", {}) as Dictionary).get("snoRecastPower") if e is Dictionary else null
		if not (to is Dictionary) or int(to.get("sno", -1)) <= 0:
			continue
		var asks := []
		for k in e.get("arStartConditions", []):
			if k is Dictionary:
				asks.append([int(k.get("szPowerMod", 0)) & 0xFFFFFFFF if String(k.get("__type", "")) == "PowerConditionHasModPoints" else -1, int(k.get("bInverse", 0)) != 0])
		out.append({"power": int(to.sno), "if": asks})
	return out


## Whether a further use comes with the upgrades he has. A condition of a kind not read never holds.
func recast_holds(sno: int, one: Dictionary) -> bool:
	return (one["if"] as Array).all(func(k): return int(k[0]) >= 0 and (mods.get(sno, {}) as Dictionary).has(int(k[0])) != bool(k[1]))


## What a power without a description of its own lays on the one it strikes: its buffs that hold (tCrowdControl.dwCCFlags) or hurt over time (tDOT).
## HYPOTHESIS: one of them that lasts some time is laid by its blow.
func laid_by_buffs(sno: int, rank: int) -> Array:
	var p = power_record(sno)
	var said := []
	for b in p.get("arBuffs", []) if p is Dictionary else []:
		if not (b is Dictionary) or _told_number(p, String(b.get("tDuration", {}).get("formula", "")), rank) <= 0.0:
			continue
		var id := int(b.get("dwID", 0)) & 0xFFFFFFFF
		var flags := int((b.get("tCrowdControl", {}) as Dictionary).get("dwCCFlags", 0))
		for kind in 32:
			if flags & (1 << kind) and States.NAMES.has(kind) and kind != States.TAUNT:
				var one := {"cc": kind, "seconds": "@%d" % id}
				if kind in [States.SLOW, States.CHILL]:      # (those need their share too)
					var control: Dictionary = b.tCrowdControl
					var share := slow_of(control) if kind == States.SLOW else -1.0
					if share < 0.0:
						share = _told_number(p, String((control.get("tSlowAmount" if kind == States.SLOW else "tChillAmount", {}) as Dictionary).get("formula", "")), rank) / (1.0 if kind == States.SLOW else 100.0)
					if share <= 0.0:
						continue
					one["v"] = String.num(share, 4)
				said.append(one)
		if _told_number(p, _dot_formula(b), rank) > 0.0:
			said.append({"dot": id})
	return _lays_of(p, said, rank)


# The places a skill takes (skill_zones.gd), with the record's numbers: what skill_zones.gd read gives, "seconds", "every", "arms",
# "weaken", "weak_for" as numbers, "blows" and "acts" as shares of the weapon ([{scalar, class_scalar, damage_type, impact}]), "dots" as _lays_of
# writes them, "lays": the states laid there, "radius", "ground" and "sign". One none of whose damage comes out is left out.
func _zones_of(p: Dictionary, of: Dictionary, says: Dictionary, laid: Array, rank: int) -> Array:
	var out := []
	for k in says.get("zones", []):
		var one: Dictionary = (k as Dictionary).duplicate(true)
		for n in ["seconds", "every", "arms", "weaken", "weak_for"]:
			one[n] = _told_number(p, String(k[n]), rank)
		one.blows = _payloads_of(p, k.blows, rank)
		one.acts = _payloads_of(p, k.acts, rank)
		one.dots = _lays_of(p, (k.dots as Array).map(func(d): return {"dot": d}), rank)
		if (one.blows as Array).is_empty() and (one.dots as Array).is_empty() and not one.laid and not (k.get("holds", false) and float(one.seconds) > 0.0):
			continue
		var in_it: Array = (k.dots as Array)
		one["lays"] = laid.filter(func(l): return not l.has("dot") or (one.laid and l.dot in in_it)) if one.alone or k.has("states") else []
		if one.laid and (one.lays as Array).is_empty() and float(one.weak_for) <= 0.0 and (one.blows as Array).is_empty():
			continue
		one["radius"] = area_of(p, rank) * (0.5 if one.wall else 1.0)
		if float(one.radius) <= 0.0:
			one.radius = Rules.num("fight.prison_radius", 2.25) if k.get("holds", false) else Rules.num("fight.zone_radius", 4.0)
		one.merge(of.get("looks", {}))
		out.append(one)
	return out


## The radius a power's own formulas give it, m: the first that is a number times the hero's bonus to areas (AoE_Size_Bonus_...); 0 without.
func area_of(p: Dictionary, rank := 1) -> float:
	var fs: Array = (p.get("ptScriptFormulas", []) as Array).map(func(f): return String((f.get("tFormula", {}) as Dictionary).get("formula", "")) if f is Dictionary else "")
	var bonus := {}      # the formulas that are the bonus itself
	for turn in 2:
		for i in fs.size():
			if bonus.has(i) or fs[i] == "" or not (String(fs[i]).contains("AoE_Size_Bonus") or _names_one(fs[i], bonus)):
				continue
			var v = _bare_value(p, "SF_%d" % i, rank)
			if v == null or float(v) == 0.0 or float(v) == 1.0 and (String(fs[i]).contains("AoE_Size_Bonus") or String(fs[i]).to_lower().contains("min(")):
				bonus[i] = true
	for i in fs.size():
		if not bonus.has(i) and _names_one(fs[i], bonus):
			var v = _bare_value(p, "SF_%d" % i, rank)
			if v != null and float(v) >= 0.5 and float(v) <= 20.0:
				return float(v)
	return 0.0


static var _sf: RegEx = RegEx.create_from_string("SF_(\\d+)\\b")
static func _names_one(text: String, of: Dictionary) -> bool:
	return _sf.search_all(text).any(func(m): return of.has(int(m.get_string(1))))


# A number as the descriptions' readers write it: a formula, or "@<dwID>", that buff's tDuration. 0 for what does not come out.
func _told_number(p: Dictionary, text: String, rank: int) -> float:
	if text.begins_with("@"):
		for b in p.get("arBuffs", []):
			if b is Dictionary and int(b.get("dwID", 0)) & 0xFFFFFFFF == int(text.substr(1)):
				text = String(b.get("tDuration", {}).get("formula", ""))
	var v = _bare_value(p, text, rank) if text != "" else null
	return float(v) if v != null else 0.0


func _payloads_of(p: Dictionary, ids: Array, rank: int) -> Array:
	var out := []
	for id in ids:
		for pl in p.get("arPayloads", []):
			if pl is Dictionary and int(pl.get("dwID", 0)) & 0xFFFFFFFF == id:
				var scalar := _told_number(p, String((pl.get("tDamage", {}) as Dictionary).get("tHitpointScalar", {}).get("formula", "")), rank)
				if scalar > 0.0:
					var kind := int(pl.get("eForcedDamageType", -1))
					var impact := -1
					for g in ["snoTargetImpactEffectGroup", "snoNormalHitEffectGroup"]:
						if impact <= 0 and pl.get(g) is Dictionary:
							impact = int(pl[g].get("sno", -1))
					out.append({"scalar": scalar, "class_scalar": int(pl.get("eClassBaseDamageScalar", 0)), "damage_type": kind if kind >= 0 else damage_type_of(p), "impact": impact, "hit": HitLooks.of_payload(pl), "lucky": _lucky_of(p, pl, rank)})
	return out


# Whom it calls (skill_calls.gd), with the record's numbers: [{passive, actors: [SNO], count, seconds (0: no end), most (0: none told), every,
# grows, mimic, blows: [{scalar, class_scalar, damage_type, impact}], lays}] and, "command": true, what those there are sent to do.
# A payload is arPayloads[] by its dwID; what its number does not come out of is left out.
func _calls_of(p: Dictionary, of: Dictionary, says: Dictionary, rank: int) -> Array:
	var out := []
	var value := func(text) -> float: return _told_number(p, String(text), rank)
	for k in says.get("calls", []):
		var one := {"command": k.has("command"), "blows": _payloads_of(p, k.blows, rank), "lays": _lays_of(p, (k.dots as Array).map(func(d): return {"dot": d}), rank)}
		if not one.command:
			one["passive"] = bool(k.passive)
			one["count"] = maxi(1, roundi(value.call(k.count)))
			one["seconds"] = value.call(k.seconds)
			one["most"] = roundi(value.call(k.most))
			one["every"] = value.call(k.every)
			one["grows"] = float(k.get("grows", 0.0))
			one["mimic"] = value.call(k.get("mimic", ""))
			one["actors"] = [int(servants[int(p.__sno)])] if servants.has(int(p.get("__sno", -1))) and not (of.who as Array).is_empty() else SkillCalls.chosen(of.who, one.passive, one.count, func(n): return has_upgrade(p, n), String(k.get("label", "")))
			if (one.actors as Array).is_empty() or (k.has("unsaid") and not (of.who as Array).any(func(w): return bool(w.passive))):
				continue
		out.append(one)
	return out if out.any(func(o): return not o.command) else []


# What the description says under the conditions that hold now (power_lines.gd _own): {"lines", "harmless"}.
func _said_of(p: Dictionary, told_of: Dictionary, rank: int) -> Dictionary:
	if told_of.is_empty():
		return {"lines": [], "harmless": false, "calls": [], "zones": []}
	var bits := 0
	for i in (told_of["if"] as Array).size():
		var v = formula_value(p, String(told_of["if"][i]), 0, rank, {"attributes": 0.0})
		if v != null and float(v) != 0.0:
			bits |= 1 << i
	return told_of.by[bits]


# What the skill gives the hero (skill_gains.gd), with the record's numbers: the lines of its text whose numbers come out, with
# "v" and "seconds" worked out, "stacks" and "total" of one that adds up. A buff's tDamageShield counts when its eType is 5
# (SHARE_OF_LIFE: "of your Maximum Life"). An "x%" of 0 or less gives nothing.
const SHARE_OF_LIFE := 5
func _own_of(p: Dictionary, said: Array, rank: int) -> Array:
	var out := []
	var buffs := {}
	for b in p.get("arBuffs", []):
		if b is Dictionary:
			buffs[int(b.get("dwID", 0)) & 0xFFFFFFFF] = b
	var value := func(text: String):
		if text.begins_with("@"):
			text = String((buffs.get(int(text.substr(1)), {}) as Dictionary).get("tDuration", {}).get("formula", ""))
		return formula_value(p, text, 0, rank, {"attributes": 0.0}) if text != "" else null
	for l in said:
		var one: Dictionary = l.duplicate()
		var whole := true
		if l.has("shield"):
			var d: Dictionary = (buffs.get(int(l.shield), {}) as Dictionary).get("tDamageShield", {})
			var much = value.call(String((d.get("tHitpointScalar", {}) as Dictionary).get("formula", ""))) if int(d.get("eType", 0)) == SHARE_OF_LIFE else null
			whole = much != null
			one["v"] = float(much) if whole else 0.0
		elif l.has("f"):
			var v = value.call(String(l.f))
			whole = v != null and float(v) > 0.0
			one["v"] = float(v) if whole else 0.0
		one["seconds"] = 0.0
		if String(l.get("seconds", "")) != "":
			var lasts = value.call(String(l.seconds))
			whole = whole and lasts != null
			one["seconds"] = float(lasts) if lasts != null else 0.0
		if l.has("every"):
			var each = value.call(String(l.every))
			whole = whole and each != null and float(each) > 0.0
			one["every"] = float(each) if each != null else 0.0
		one.erase("total")
		one["stacks"] = 1
		if l.has("most"):
			var most = value.call(String(l.most))
			whole = whole and most != null
			if whole and l.get("total", false):
				one["total"] = float(most)
			one["stacks"] = maxi(1, ceili(float(most) / float(one.v) - 0.001) if one.has("total") else roundi(float(most))) if whole else 1
		if whole:
			out.append(one)
	return out


# The picture of what runs (arBuffs[].hIcon): the first buff shown in the interface that lasts as long as one of `own`;
# 0 when the record has none: the skill's own picture then.
func _sign_of(p: Dictionary, said: Array) -> int:
	for b in p.get("arBuffs", []):
		if b is Dictionary and int(b.get("bVisibleInUI", 0)) != 0 and int(b.get("hIcon", 0)) != 0:
			var id := "@%d" % (int(b.get("dwID", 0)) & 0xFFFFFFFF)
			var lasts := String(b.get("tDuration", {}).get("formula", ""))
			if said.any(func(l): return String(l.get("seconds", "")) in [id, lasts] and String(l.get("seconds", "")) != ""):
				return int(b.hIcon)
	return 0


# A class's skills, from its skill kit (PlayerClassDefinition.snoSkillKit, group 39):
#   "skills"    arActiveSkillEntries as [{power, name, level (nLevelReq)}]
#   "loadout"   arDefaultSkillLoadout: the powers a new hero's bar starts with (Barbarian_Bash,
#               Sorcerer_FrostBolt: one basic skill)
#   "resource"  the class's tPrimaryResource.eType (0 the sorcerer's, 1 the barbarian's)
# {} when the actor is no player class. Not read: the tree itself (arNodes: the points a node
# asks for, dwNodeRequiredPlayerLevel, the SkillTreeRewards rows its gbidReward names), so which
# of them a hero has learned is not decided here.
func skills(actor: int) -> Dictionary:
	var c := class_of(actor)
	if c.is_empty() or not (c.record.get("snoSkillKit") is Dictionary):
		return {}
	var kit = JSON.parse_string(storage.record_json(int(c.record.snoSkillKit.get("sno", -1))))
	if not (kit is Dictionary):
		return {}
	var out := {"kit": int(c.record.snoSkillKit.sno), "skills": [], "loadout": [], "resource": int(c.record.get("tPrimaryResource", {}).get("eType", -1))}
	# The level a skill opens at: the kit's tree (arNodes) has a node per reward, with
	# dwNodeRequiredPlayerLevel and gbidReward, a row of the balance table SkillTreeRewards;
	# the row of eType 0 naming the power (snoPower) is the skill's unlock. nLevelReq of the
	# kit's entry (0 or 1 on nearly all) is kept where the tree has no such node.
	# Not counted: the points the game asks to be spent in the tree first.
	var opens := {}
	for n in kit.get("arNodes", []):
		if not (n is Dictionary) or not (n.get("gbidReward") is String):
			continue
		var row = JSON.parse_string(storage.balance_row_json(String(n.gbidReward)))
		if row is Dictionary and int(row.get("eType", -1)) == 0 and row.get("snoPower") != null:
			var rp = row.snoPower   # a number, or {sno, name}
			var pw := int(rp.get("sno", -1)) if rp is Dictionary else int(rp)
			var need := int(n.get("dwNodeRequiredPlayerLevel", 0))
			if not opens.has(pw) or need < int(opens[pw]):
				opens[pw] = need
	for e in kit.get("arActiveSkillEntries", []):
		if e is Dictionary and e.get("snoPower") is Dictionary:
			var pw := int(e.snoPower.get("sno", -1))
			(out.skills as Array).append({"power": pw, "name": String(e.snoPower.get("name", "")),
				"level": int(opens.get(pw, int(e.get("nLevelReq", 0)))), "in_tree": opens.has(pw)})
	for e in kit.get("arDefaultSkillLoadout", []):
		if e is Dictionary:
			(out.loadout as Array).append(int(e.get("sno", -1)))
	return out


# A power's number given as text, worked out from the records:
#   a number; "SF_n": the power's own ptScriptFormulas[n].tFormula.formula;
#   `PowerTag.<power>."Script Formula n"`: formula n of the power of that name (group 29; the
#       sorcerer's reach is SystemsTuningGlobals' formula 0 = its formula 1 = 15 m);
#   "Table(t, i)": PowerFormulaTables (1342) ptData[0].tEntries[t].flValue[i] (table 34 is
#       SkillRankBonus: 1 at rank 1, 1.1 at rank 2 ...); "sLevel": the skill's rank (`rank`);
#       In another power's formula it is that power's own rank (`ranks`): a passive ("0.35 * sLevel" of
#       Druid_Passive_Wolf_04, which makes its skills' forms last longer) not learned is of rank 0.
#       OURS: a skill whose rank is not told counts at the rank of the one that asks;
#   + - * /, brackets, comparisons, && || !, "c ? a : b", Min, Max, Floor, Ceil, Abs.
# "Mod.<name>" (an upgrade of the skill tree) is 1 when it is bought of the power whose formula it is, else 0: `mods` has
#   the hashes of the names (arMods[].szName, SkillTreeRewards.szPowerMod; GameText.token_hash).
# Ours: "Affix..." and "AffixIsEquipped(...)" (a legendary affix) and "Talent..." count as 0.
# null for anything that asks for what is not known here (an attribute of the hero in play,
# e.g. "Attacks_Per_Second_Total", or a function of the game's code).
const POWERS := 29
const FORMULA_TABLES := 1342
const NOT_HELD := ["Affix", "Talent"]   # ours: names that count as 0 (above)
var _power_names := {}
# Kept for every Stats alike, as `given` is.
static var ranks := {}          # power SNO -> the rank bought of it (skills.gd power_ranks)
static var mods := {}           # power SNO -> {hash of an upgrade's name: true}, those bought of it (skills.gd power_upgrades)
static var rank_key := 0        # other when the ranks or upgrades bought or the ranks given are other; a use tells the one it was read at


# The ranks the hero has bought, and the upgrades (power SNO -> [hashes]).
func learn(bought: Dictionary, upgrades := {}) -> void:
	ranks = bought.duplicate()
	var by := {}
	for pw in upgrades if Rules.flag("fight.skill_upgrades", true) else {}:
		for h in upgrades[pw]:
			(by.get_or_add(int(pw), {}) as Dictionary)[int(h) & 0xFFFFFFFF] = true
	mods = by
	rank_key = _rank_key()


static func _rank_key() -> int:
	var of := given.keys().filter(func(k): return String(k).begins_with("Skill_Rank_"))
	of.sort()
	# (the class's ways too: who a skill raises and how many; a barbarian's ranks with his weapons are in no skill's numbers)
	var chosen := class_names.keys().filter(func(k): return class_names[k] != 0 and not (String(k).begins_with("Weapon_") or String(k).contains("ItemType")))
	return 0 if of.is_empty() and ranks.is_empty() and mods.is_empty() and chosen.is_empty() else hash([ranks, mods, of.map(func(k): return [k, given[k]]), chosen.map(func(k): return [k, class_names[k]])])


# The rank a power counts at: what is bought of it and what the things worn add by Skill_Rank_Bonus (its parameter: the
# power), Skill_Rank_Skill_Tag_Bonus (a tag of its record) and Skill_Rank_All_Bonus.
# OURS: a skill with neither counts at rank 1 (the starting bar's are not bought).
# HYPOTHESIS: the things' ranks count for what is not bought too; "all skills" and the tags' are not for passives; a bonus
#   of some seconds adds no rank.
func rank_of(power: int, tags := [], passive := false) -> int:
	if not Rules.flag("fight.skill_ranks", true):
		return 0 if passive else 1
	var more := float(given.get(_key("Skill_Rank_Bonus", power), 0.0))
	if not passive:
		more += float(given.get("Skill_Rank_All_Bonus", 0.0))
		for t in tags:
			more += float(given.get(_key("Skill_Rank_Skill_Tag_Bonus", t), 0.0))
	return maxi(0 if passive else 1, int(ranks.get(power, 0)) + floori(more + 0.001))
# A power's record; "__sno" says which it is, for the upgrades its formulas name. null when there is none.
func power_record(sno: int):
	var p = JSON.parse_string(storage.record_json(sno))
	if p is Dictionary:
		p["__sno"] = sno
	return p


func has_upgrade(p: Dictionary, name: String) -> bool:
	return (mods.get(int(p.get("__sno", -1)), {}) as Dictionary).has(GameText.token_hash(name.replace("\"", "")))


const BARE := {"Mod.": 0.0}      # as `known`: the upgrades do not count
var _tables = null
static var _slip: RegEx = RegEx.create_from_string("\\?\\s*:")
func formula_value(p: Dictionary, text: String, depth := 0, rank := 1, known := {}):   # known: names -> numbers
	text = text.strip_edges()
	if text.contains("?"):      # a slip of the records, a mark too many: "(SF_35 ? : SF_37 : 6)" (Druid_Ravens). HYPOTHESIS: the second is meant
		text = _slip.sub(text, "?", true)
	if text.is_valid_float():
		return float(text)
	if depth > 8 or text == "":
		return null
	var toks := _formula_tokens(text)
	if toks.is_empty():
		return null
	var st := {"t": toks, "i": 0, "p": p, "depth": depth, "rank": rank, "bad": false, "known": known}
	var v = _f_ternary(st)
	if not st.bad and _f_is(st, ":"):
		# two slips of the records: "SF_25 : 0 ? SF_1" for "SF_25 ? 0 : SF_1" (Warlock_Command_Legion_Demon: its description
		# has the charges with SF_25, the cooldown without), and a second choice behind a whole one (Barbarian_IronMaelstrom).
		# HYPOTHESIS: the marks are taken as exchanged; what is behind a whole choice does not count.
		var a = _f_binary(st, 0)
		if _f_is(st, "?"):
			var b = _f_ternary(st)
			if int(st.i) == toks.size():
				v = null if v == null else a if float(v) != 0.0 else b
		st.i = toks.size()
	if st.bad or int(st.i) < toks.size():
		return null
	return v


func _formula_tokens(text: String) -> Array:
	var out := []
	var i := 0
	var n := text.length()
	while i < n:
		var c := text[i]
		if c == " " or c == "\t" or c == "\n" or c == "\r":
			i += 1
		elif (c >= "0" and c <= "9") or (c == "." and i + 1 < n and text[i + 1] >= "0" and text[i + 1] <= "9"):
			var j := i
			while j < n and ((text[j] >= "0" and text[j] <= "9") or text[j] == "."):
				j += 1
			out.append(["n", float(text.substr(i, j - i))])
			i = j
		elif (c >= "A" and c <= "Z") or (c >= "a" and c <= "z") or c == "_":
			# a name: letters, digits, _ . # and "quoted parts" (PowerTag.X."Script Formula 0")
			var j := i
			while j < n:
				var d := text[j]
				if (d >= "A" and d <= "Z") or (d >= "a" and d <= "z") or (d >= "0" and d <= "9") or d == "_" or d == "." or d == "#":
					j += 1
				elif d == "\"":
					var e := text.find("\"", j + 1)
					if e < 0:
						return []
					j = e + 1
				else:
					break
			out.append(["id", text.substr(i, j - i)])
			i = j
		else:
			var two := text.substr(i, 2)
			if two in [">=", "<=", "==", "!=", "&&", "||"]:
				out.append(["o", two])
				i += 2
			elif c in ["+", "-", "*", "/", "(", ")", "?", ":", ",", ">", "<", "!"]:
				out.append(["o", c])
				i += 1
			else:
				return []
	return out


func _f_is(st: Dictionary, op: String) -> bool:
	var t: Array = st.t
	if int(st.i) < t.size() and t[st.i][0] == "o" and t[st.i][1] == op:
		st.i += 1
		return true
	return false


func _f_ternary(st: Dictionary):
	var c = _f_binary(st, 0)
	if _f_is(st, "?"):
		var a = _f_ternary(st)
		if not _f_is(st, ":"):
			st.bad = true
			return null
		var b = _f_ternary(st)
		if c == null:
			return null
		return a if float(c) != 0.0 else b
	return c


const _F_NAMES := {"pow": "Pow", "min": "Min", "max": "Max", "floor": "Floor", "ceil": "Ceil", "abs": "Abs", "round": "Round", "table": "Table"}      # the records write them in several ways
const _F_LEVELS := [["||"], ["&&"], [">", "<", ">=", "<=", "==", "!="], ["+", "-"], ["*", "/"]]
func _f_binary(st: Dictionary, level: int):
	if level >= _F_LEVELS.size():
		return _f_unary(st)
	var a = _f_binary(st, level + 1)
	while true:
		var op := ""
		for o in _F_LEVELS[level]:
			if _f_is(st, o):
				op = o
				break
		if op == "":
			return a
		var b = _f_binary(st, level + 1) if level < 3 or not _f_upgrade_next(st) else _f_upgrade(st)
		if a == null or b == null:
			# "0 && x" and "x * 0" are known whatever x is
			if (op == "&&" or op == "*") and ((a != null and float(a) == 0.0) or (b != null and float(b) == 0.0)):
				a = 0.0
			else:
				a = null
			continue
		var x := float(a)
		var y := float(b)
		match op:
			"||": a = 1.0 if (x != 0.0 or y != 0.0) else 0.0
			"&&": a = 1.0 if (x != 0.0 and y != 0.0) else 0.0
			">": a = 1.0 if x > y else 0.0
			"<": a = 1.0 if x < y else 0.0
			">=": a = 1.0 if x >= y else 0.0
			"<=": a = 1.0 if x <= y else 0.0
			"==": a = 1.0 if x == y else 0.0
			"!=": a = 1.0 if x != y else 0.0
			"+": a = x + y
			"-": a = x - y
			"*": a = x * y
			"/": a = (x / y) if y != 0.0 else null
	return a


# "1 + Mod.UpgradeA ? SF_20 : 0" is 1 + (Mod.UpgradeA ? SF_20 : 0): behind + - * / an upgrade's choice is one operand, up to
# the first operand after its ":". HYPOTHESIS, by the upgrades' own descriptions ("deals [SF_20*100|%x|] increased damage"):
# of 44 such places 41 come right so and 6 the other way (28 powers of four classes).
func _f_upgrade_next(st: Dictionary) -> bool:
	var t: Array = st.t
	var i := int(st.i)
	return i + 1 < t.size() and t[i][0] == "id" and String(t[i][1]).begins_with("Mod.") and t[i + 1][0] == "o" and t[i + 1][1] == "?"


func _f_upgrade(st: Dictionary):
	var has = _f_unary(st)
	_f_is(st, "?")
	var a = _f_ternary(st)
	if not _f_is(st, ":"):
		st.bad = true
		return null
	var b = _f_unary(st)
	return a if float(has) != 0.0 else b


const ASKS_CLASS := ["NecroPetPassiveIsActive", "TechniqueSlotIsItemType", "GetItemTypeCountForPower"]      # (class_ways.gd numbers)
func _f_unary(st: Dictionary):
	if _f_is(st, "-"):
		var v = _f_unary(st)
		return -float(v) if v != null else null
	if _f_is(st, "!"):
		var v = _f_unary(st)
		return (1.0 if float(v) == 0.0 else 0.0) if v != null else null
	var t: Array = st.t
	if int(st.i) >= t.size():
		st.bad = true
		return null
	if _f_is(st, "("):
		var v = _f_ternary(st)
		if not _f_is(st, ")"):
			st.bad = true
		return v
	var tok: Array = t[st.i]
	st.i += 1
	if tok[0] == "n":
		return tok[1]
	if tok[0] != "id":
		st.bad = true
		return null
	var name := String(tok[1])
	if class_names.has(name):
		return float(class_names[name])
	# a question about a record: "NecroPetPassiveIsActive(SNO.Power.X)"
	if int(st.i) + 2 < t.size() and t[st.i][0] == "o" and t[st.i][1] == "(" and t[st.i + 1][0] == "id" and String(t[st.i + 1][1]).begins_with("SNO.") and name in ASKS_CLASS:
		var of := "%s(%s)" % [name, String(t[st.i + 1][1]).get_slice(".", 2)]
		st.i += 3
		return float(class_names.get(of, 0.0))
	var args = null
	if _f_is(st, "("):
		args = []
		if not _f_is(st, ")"):
			while true:
				(args as Array).append(_f_ternary(st))
				if _f_is(st, ")"):
					break
				if not _f_is(st, ","):
					st.bad = true
					return null
	if name.begins_with("Mod."):
		return 1.0 if not (st.get("known", {}) as Dictionary).has("Mod.") and has_upgrade(st.p, name.substr(4)) else 0.0
	for h in NOT_HELD:
		if name.begins_with(h):
			return 0.0
	var p: Dictionary = st.p
	if not st.has("attribute") and (st.get("known", {}) as Dictionary).has(name):
		return float(st.known[name])
	if (st.get("known", {}) as Dictionary).has("attributes"):      # _lays_of: such names are bonuses he has not
		if name == "GetCollectiblePowerEquippedSlotIndex":
			return -1.0
		if name in ["ParagonGlyphAffixIsActive", "ParagonNodeIsPurchased"] or (args == null and not name.begins_with("SF_") and not name.begins_with("PowerTag.") and name != "sLevel"):
			return 0.0
	if args == null:
		if st.has("attribute"):   # an attribute's formula (attribute())
			return st.attribute.call(name)
		if name == "sLevel":
			return float(st.rank)
		if name.begins_with("SF_") and name.substr(3).is_valid_int():
			var sf: Array = p.get("ptScriptFormulas", [])
			var k := int(name.substr(3))
			if k >= 0 and k < sf.size() and sf[k] is Dictionary:
				return formula_value(p, String(sf[k].get("tFormula", {}).get("formula", "")), int(st.depth) + 1, int(st.rank), st.get("known", {}))
			return null
		const TAG := "PowerTag."
		const SCRIPT := ".\"Script Formula "
		if name.begins_with(TAG) and name.ends_with("\"") and name.contains(SCRIPT):
			var other_name := name.substr(TAG.length(), name.find(SCRIPT) - TAG.length())
			var k2 := name.substr(name.find(SCRIPT) + SCRIPT.length()).trim_suffix("\"")
			if not k2.is_valid_int():
				return null
			if _power_names.is_empty():
				for e in storage.toc_entries(POWERS):
					_power_names[String(e.name)] = int(e.id)
			var other = power_record(int(_power_names[other_name])) if _power_names.has(other_name) else null
			if other is Dictionary:
				var its: int = rank_of(int(_power_names[other_name]), _tags_of(other), int(other.get("bIsPassive", 0)) != 0)
				if int(other.get("bIsPassive", 0)) == 0 and not ranks.has(int(_power_names[other_name])):
					its = maxi(its, int(st.rank))
				return formula_value(other, "SF_" + k2, int(st.depth) + 1, its, st.known if (st.get("known", {}) as Dictionary).has("attributes") else {})
		return null
	var a: Array = args
	for v in a:
		if v == null:
			return null
	match _F_NAMES.get(name.to_lower(), name):
		"Pow":
			return pow(float(a[0]), float(a[1])) if a.size() == 2 and (float(a[0]) >= 0.0 or float(a[1]) == roundf(float(a[1]))) else null
		"Table":
			if a.size() != 2:
				return null
			if _tables == null:
				_tables = []
				var t2 = JSON.parse_string(storage.record_json(FORMULA_TABLES))
				if t2 is Dictionary and t2.get("ptData") is Array and not (t2.ptData as Array).is_empty():
					_tables = t2.ptData[0].get("tEntries", [])
			var ti := int(a[0])
			if ti < 0 or ti >= (_tables as Array).size():
				return null
			var row: Array = _tables[ti].get("flValue", [])
			return float(row[clampi(int(a[1]), 0, row.size() - 1)]) if not row.is_empty() else null
		"Min":
			return minf(float(a[0]), float(a[1])) if a.size() == 2 else null
		"Max":
			return maxf(float(a[0]), float(a[1])) if a.size() == 2 else null
		"Floor":
			return floorf(float(a[0])) if a.size() == 1 else null
		"Ceil":
			return ceilf(float(a[0])) if a.size() == 1 else null
		"Abs":
			return absf(float(a[0])) if a.size() == 1 else null
		"Round":
			return roundf(float(a[0])) if a.size() == 1 else null
		"RandomInt", "RandomFloat":      # only for one that asks for the middle ("random": combat.gd _cast_value)
			return (float(a[0]) + float(a[1])) * 0.5 if a.size() == 2 and (st.get("known", {}) as Dictionary).has("random") else null
		"GetGlobalBlockDamageReductionPercentCap":
			return most_block
		"TableHealthFromFlat":   # (flat life, level): HYPOTHESIS, the flat life itself
			return float(a[0]) if a.size() == 2 else null
	return 0.0 if (st.get("known", {}) as Dictionary).has("attributes") else null      # another function: a bonus he has not (_bare_value)
