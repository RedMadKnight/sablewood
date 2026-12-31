# The camera in a fight with a boss: it stands farther off and what it looks at lies between the hero and the boss.
# All numbers are the boss's own, ptMonsterData's (docs/10_actors.md, "The camera at a boss"): from flBossCameraActivationRadius on
# till flBossCameraDectivationRadius, over flBossCameraZoomIntroTime / OutroTime s to the distance of snoBossObserver.
# OURS: that it is for those of boss rank and world bosses alone (every monster's record holds the default numbers), and only
# once the boss fights; the share of the way to him grows from BiasFromPlayerMin at BiasDistanceMin to Max at BiasDistanceMax and
# is taken of no more than that distance; flBossCameraSmoothing is the s in which it comes near its place by 1 - 1/e.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Staging = preload("res://viewer/talk_staging.gd")

var off := Vector3.ZERO      # what is added to the place the camera looks at, scene space
var by := 1.0                # what its distance is multiplied by
var _boss := {}              # the entry of him it is for
var _way := 0.0              # 0 the play camera's distance, 1 the boss's
var _far := 1.0              # the boss's, of the play camera's
var _out := 3.0              # s back
var _smooth := 0.5
var _rate := 5.0             # m a second


## The boss camera's part of a monster's record `m` (ptMonsterData), {} when it has none. `read`: a record's number -> the record.
static func of(m: Dictionary, boss_rank: int, read: Callable) -> Dictionary:
	if int(m.get("eOverriddenMonsterRarity", -1)) != boss_rank and int(m.get("bIsWorldBoss", 0)) == 0 or not m.has("flBossCameraActivationRadius"):
		return {}
	var out := {}
	for k in ["ActivationRadius", "DectivationRadius", "BiasFromPlayerMin", "BiasFromPlayerMax", "BiasDistanceMin", "BiasDistanceMax", "Smoothing", "MaxMoveRatePerSecond", "ZoomIntroTime", "ZoomOutroTime"]:
		out[k] = float(m.get("flBossCamera" + k, 0.0))
	var o = m.get("snoBossObserver")
	out["length"] = Staging.length_of(read.call(int(o.sno))) if o is Dictionary and int(o.get("sno", 0)) > 0 else 0.0
	return out


static func _fights(a: Dictionary) -> bool:
	return not a.get("dead", false) and is_instance_valid(a.get("node")) and a.has("fight") and not (String(a.fight.get("state", "idle")) in ["idle", "home"])


## One frame. `at`: the hero; `actors`: those of the world; `monster`: an actor -> what combat.gd knows of him; `length`: how far
## off the play camera stands.
func step(dt: float, at: Vector3, actors: Array, monster: Callable, length: float) -> void:
	var on := Rules.flag("play.boss_camera", true)
	if not _boss.is_empty():
		if not on or not _fights(_boss.a) or (_boss.a.node as Node3D).position.distance_to(at) > float(_boss.c.DectivationRadius):
			_out = float(_boss.c.ZoomOutroTime)
			_boss = {}
	if _boss.is_empty() and on:
		for a in actors:
			if not a.has("fight") or not _fights(a):
				continue
			var c: Dictionary = (monster.call(int(a.get("actor", -1))) as Dictionary).get("camera", {})
			if not c.is_empty() and (a.node as Node3D).position.distance_to(at) <= float(c.ActivationRadius):
				_boss = {"a": a, "c": c}
				if float(c.length) > 0.0 and length > 0.0:
					_far = float(c.length) / length
				elif _way <= 0.0:
					_far = 1.0
				print("boss camera: at %d, %.1f m for %.1f" % [int(a.actor), length * _far, length])
				break
	var aim := Vector3.ZERO
	var c: Dictionary = _boss.get("c", {})
	var long := _out
	if not c.is_empty():
		long = float(c.ZoomIntroTime)
		var to: Vector3 = (_boss.a.node as Node3D).position - at
		to.z = 0.0
		var share := lerpf(c.BiasFromPlayerMin, c.BiasFromPlayerMax, clampf(inverse_lerp(c.BiasDistanceMin, c.BiasDistanceMax, to.length()), 0.0, 1.0)) if float(c.BiasDistanceMax) > float(c.BiasDistanceMin) else float(c.BiasFromPlayerMax)
		aim = to.limit_length(c.BiasDistanceMax) * share
		_smooth = float(c.Smoothing)
		_rate = float(c.MaxMoveRatePerSecond)
	_way = move_toward(_way, 0.0 if c.is_empty() else 1.0, dt / long if long > 0.0 else 1.0)
	by = lerpf(1.0, _far, smoothstep(0.0, 1.0, _way))
	var go := (aim - off) * (1.0 - exp(-dt / _smooth) if _smooth > 0.0 else 1.0)
	off += go.limit_length(_rate * dt) if _rate > 0.0 else go
	if c.is_empty() and off.length() < 0.001:
		off = Vector3.ZERO


## The play camera was set anew (another world): nothing of it is owed any more.
func let_go() -> void:
	off = Vector3.ZERO
	by = 1.0
	_boss = {}
	_way = 0.0
