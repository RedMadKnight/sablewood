extends RefCounted
# Who stands in whose way: CollisionSettingsDefinition (group 127, 63 records).
#
#   ActorDefinition.ptCollData[].tCollisionSettings   {snoCollision, tCustomCollFlags, ...}: an actor's own settings
#   PowerDefinition.arCollisionSettings[]             the same while he uses the power: [0] on his way, [1] where he comes to
#   .tCollFlags.uDynamicMyFlags                       what he is
#   .tCollFlags.uDynamicFlagsNoOverlap                what he may not come to stand in
#
# The one who moves (A) is held up by B when A.uDynamicFlagsNoOverlap and B.uDynamicMyFlags have a bit in common. Read from all
# the records, by what they are called and what they hold:
#   0x0001 monsters              0x0008 players                0x0002 pets ("monster_noPets" is monster_default without it)
#   0x0004 missiles              0x0010 things in the way      0x0020 barricades
#   0x0080 what lies on the ground (glyphs, loot: each keeps off its own kind)
#   0x0100 those of another team alone ("monster_blockNonOwnerTeamOnly"; the pets, whom their owner's settings name too)
#   0x0800 what no leap or dash gets over ("Fogwall_Only" has nothing else)
#   0x1000 what an evade does not get through ("EvadeBlocking")
#   0x4000 chests: loot keeps off them, a player does not
# HYPOTHESIS: the bits' meaning (the game's code has their names). unk_a882afd, unk_54403ff and unk_eab2483 of the settings are not
# used: the first is set for pets, swarms and "CollidesWithActorsOfSameDefinition" and would be: also by those of his own record.
const BodyShape = preload("res://viewer/body_shape.gd")
const TEAM := 0x0100
const PLAYER := 0x0008
const PET := 0x0002
const MONSTER := 0x0001

static var _kept := {}                 # settings record -> Vector2i
static var _lock := Mutex.new()


## The flags of settings {snoCollision, tCustomCollFlags}: (what he is, what he may not stand in); null without any.
## The record named goes first: the custom flags beside one are then a plain monster's (1, 0x223b: 429 actors, the heroes among
## them), which a hero is not, or another's.
static func of_settings(storage, c):
	if not (c is Dictionary):
		return null
	var id := int(c.snoCollision.get("sno", -1)) if c.get("snoCollision") is Dictionary else -1
	if id <= 0:
		return _pair(c.get("tCustomCollFlags"))
	_lock.lock()
	var known = _kept.get(id)
	_lock.unlock()
	if known == null:
		var r = JSON.parse_string(storage.record_json(id))
		known = _pair(r.get("tCollFlags") if r is Dictionary else null)
		if known == null:
			return null
		_lock.lock()
		_kept[id] = known
		_lock.unlock()
	return known


static func _pair(f):
	return Vector2i(int(f.get("uDynamicMyFlags", 0)), int(f.get("uDynamicFlagsNoOverlap", 0))) if f is Dictionary else null


## An actor's, from his record (its first collision data: the standing one's); null without any.
static func of_actor(storage, record: Dictionary):
	var all = record.get("ptCollData")
	if BodyShape.none(record):      # (eCollisionShape 0: nobody is held up by it, nor it by anybody)
		return Vector2i.ZERO
	return of_settings(storage, all[0].get("tCollisionSettings")) if all is Array and not (all as Array).is_empty() and all[0] is Dictionary else null


## A power's, for the one who uses it, on his way; null when it leaves him his own. Every power has settings; they hold where
## bPassabilityDuringEnabled is 1 (those of the 9,400 without it are all a plain monster's). NOT USED: [1], where he comes to
## (bPassabilityDestEnabled): he is pushed out of whoever stands there, as on foot.
static func of_power(storage, record: Dictionary):
	var all = record.get("arCollisionSettings")
	if int(record.get("bPassabilityDuringEnabled", 0)) == 0 or not (all is Array) or (all as Array).is_empty():
		return null
	return of_settings(storage, all[0])


## Whether `mover` is held up by `other` (flags, null: not known, then he is). `friends`: both of one team.
static func meets(mover, other, friends := false) -> bool:
	if mover == null or other == null:
		return true
	return (mover as Vector2i).y & (other as Vector2i).x & ~(TEAM if friends else 0) != 0
