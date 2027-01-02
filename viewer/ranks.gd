# A monster's rank: what the numbers of ptMonsterData.eOverriddenMonsterRarity, SpawnerGizmoInstanceData.eSpawnMonsterRarity and of the
# places of LevelScaling.flMonsterRarityHPScalar mean. The conditions (group 51) name them, each a MonsterExtRaritySubcondition.eRarity:
#   Monster_is_Normal 0, Monster_is_Elite 1, Monster_is_Unique_Elite 2, ActorIsBoss 4, Monster_is_Super_Elite 5, Monster_is_Champion 6,
#   Monster_is_Minion 7. No record names 3 (one plain life and blow in LevelScaling): it is taken for a plain one.
extends RefCounted

const PLAIN := 0
const ELITE := 1
const UNIQUE := 2
const BOSS := 4
const SUPER_ELITE := 5
const CHAMPION := 6
const MINION := 7

const ELITES := 2569279      # the condition Monster_is_Champion_or_Elite: any of its ranks is "an elite" for the lines and powers that ask
static var _elites: Array = []


## Reads which ranks are elites (stats.gd, once); false when the record was not read.
static func read(storage) -> bool:
	if _elites.is_empty():
		var got := []
		_ranks_in(JSON.parse_string(storage.record_json(ELITES)), got)
		_elites = got
	return not _elites.is_empty()


static func _ranks_in(x, got: Array) -> void:
	if x is Dictionary:
		if x.has("eRarity") and int(x.get("bNegate", 0)) == 0:
			got.append(int(x.eRarity))
		for k in x:
			_ranks_in(x[k], got)
	elif x is Array:
		for v in x:
			_ranks_in(v, got)


## A champion, an elite, a unique or a super elite.
static func is_elite(rank: int) -> bool:
	return rank in _elites if not _elites.is_empty() else rank in [CHAMPION, ELITE, SUPER_ELITE, UNIQUE]


## The same and a boss: HYPOTHESIS, AttributeDescriptions Necro_BloodSurge_ExtraDrainsvsBoss says "Elites" of bosses.
static func counts_as_elite(rank: int) -> bool:
	return rank == BOSS or is_elite(rank)


## How high a rank stands among the others, for choosing the chief of a group and what falls: the numbers themselves are in no order. OURS:
## a minion as a plain one, then champion 1, elite 2 (unique and super elites as well), boss 4.
static func height(rank: int) -> int:
	return {CHAMPION: 1, ELITE: 2, UNIQUE: 2, SUPER_ELITE: 2, BOSS: 4}.get(rank, 0)
