# The sounds of what grows: the trees' rush round the hero, and the rustle of a bush he goes through.
# From the game: AppearanceDefinition.tFoliageSettings
#   .snoAmbientSound   (426 appearances) an AmbientSoundDefinition "AmbG_...": its snoBackground goes on, its tRandomSounds come now and
#       then (creaks; ravens by day, owls by night). HYPOTHESIS: one for all the trees of a kind, not one each: the nearest one's. So
#       are the contexts' "grid emitters" named, and every tree with ravens of its own each 6 to 59 s would be a din;
#   .snoSoundDisturbed (474) as somebody goes into it. HYPOTHESIS: within flRadiusRatio of the radius of its bounds (ptGeoSet.wsBounds).
# OURS: sound.foliage (whether), sound.foliage_kinds (how many kinds of trees at once), sound.foliage_speed (m/s: one who stands
#   rustles nothing); only the hero rustles; a tree's rush falls in a line to nothing at its flMaxRange, as area_sound.gd's others.
#   .snoSoundImpact    (450, all one sound) as a blow strikes it. HYPOTHESIS: the hero's blow, at the moment it lands (hit_at), on the
#       nearest plant before him within the blow's reach. OURS: sound.foliage_struck (whether), TRUNK, AHEAD; no blow from afar
#       (fight.ranged_from), no shout; the monsters' blows strike none.
# NOT USED: .flExplosionFactor, .flMaxOffsetFactor, .flDampingRatio, .flFrequency (plants pushed aside: no shader of ours bends them yet);
#   unk_620b5c3 (-1 in all), flMinimumImpactThreshold (how hard a blow must be: in what measure is not told).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const EACH := 0.25        # OURS: how often the nearest are looked for, s
const FAR := 80.0         # OURS: chunks whose plants are all farther than this are not gone through, m
const TRUNK := 0.5        # OURS, m: how thick a plant is to a blow
const AHEAD := 0.5        # OURS: the least cosine between where he looks and the plant he strikes (60 degrees to each side)
const CHANGE := 2.0       # OURS: how long a rush takes to come or go, s

static var _known := {}   # appearance -> settings(), empty for most
static var _lock := Mutex.new()
var _players := []        # of the rushes: [{"kind", "sound", "pl", "gain", "want", "next"}]
var _in := {}             # the bushes he stands in: "chunk:i:n" -> true
var _swing = null         # the hero's blow that was seen last, and whether it has struck
var _struck := true
var _left := 0.0
var _last = null          # where he was at the last look
var played := 0           # for a check


## What an appearance's record says: [ambient, disturbed, radius, its middle, impact], [] for nothing. For the worker.
static func of(storage, appearance: int) -> Array:
	_lock.lock()
	var had = _known.get(appearance)
	_lock.unlock()
	if had != null:
		return had
	var out := settings(storage.record_json(appearance))
	_lock.lock()
	_known[appearance] = out
	_lock.unlock()
	return out


# (the settings alone are parsed: a whole appearance is up to megabytes)
static func settings(text: String) -> Array:
	var i := text.find("\"tFoliageSettings\":{")
	if i < 0:
		return []
	var f = JSON.parse_string(text.substr(i + 19, text.find("}", text.find("\"flMinimumImpactThreshold\"", i)) + 1 - i - 19))
	if not (f is Dictionary):
		return []
	var hum := _sno(f.get("snoAmbientSound"))
	var rustle := _sno(f.get("snoSoundDisturbed"))
	var impact := _sno(f.get("snoSoundImpact"))
	if hum <= 0 and rustle <= 0 and impact <= 0:
		return []
	var j := text.find("\"wsBounds\":{")
	var ball = JSON.parse_string(text.substr(j + 11, text.find("}", j) + 1 - j - 11)) if rustle > 0 and j >= 0 else null
	var c = ball.get("wpCenter") if ball is Dictionary else null
	return [hum, rustle, float(ball.get("wdRadius", 0.0)) * float(f.get("flRadiusRatio", 1.0)) if ball is Dictionary else 0.0,
		Vector3(c[0], c[1], c[2]) if c is Array and (c as Array).size() == 3 else Vector3.ZERO, impact]


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## What grows in a layout: {"hum": {ambient: PackedVector3Array}, "rustle": {sound: [PackedVector3Array, PackedFloat32Array]},
## "struck": {sound: PackedVector3Array}}, in the
## chunk's own frame. `keep` (Game.kept_var) keeps the answer on the disk for those very appearances. For the worker.
static func read(storage, layout: Dictionary, keep := Callable()) -> Dictionary:
	var apps: PackedInt32Array = layout.get("instances", PackedInt32Array())
	var xf: PackedFloat32Array = layout.get("transforms", PackedFloat32Array())
	var kinds := {}
	for a in apps:
		kinds[a] = true
	var ids := kinds.keys()
	ids.sort()
	var make := func() -> Dictionary:
		var said := {}
		for a in ids:
			var s := of(storage, int(a)) if int(a) > 0 else []
			if not s.is_empty():
				said[a] = s
		return said
	var told: Dictionary = keep.call("foliage2_%d_%d" % [ids.size(), hash(ids)], make) if keep.is_valid() else make.call()
	var out := {"hum": {}, "rustle": {}, "struck": {}}
	if told.is_empty():
		return out
	for i in apps.size():
		var s: Array = told.get(apps[i], [])
		if s.is_empty():
			continue
		var at := Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])
		if int(s[0]) > 0:
			if not out.hum.has(s[0]):
				out.hum[s[0]] = PackedVector3Array()
			out.hum[s[0]].append(at)
		if int(s[4]) > 0:
			if not out.struck.has(s[4]):
				out.struck[s[4]] = PackedVector3Array()
			out.struck[s[4]].append(at)
		if int(s[1]) > 0 and float(s[2]) > 0.0:
			if not out.rustle.has(s[1]):
				out.rustle[s[1]] = [PackedVector3Array(), PackedFloat32Array()]
			var turn := Quaternion(xf[i * 10 + 3], xf[i * 10 + 4], xf[i * 10 + 5], xf[i * 10 + 6])
			out.rustle[s[1]][0].append(at + turn * ((s[3] as Vector3) * Vector3(xf[i * 10 + 7], xf[i * 10 + 8], xf[i * 10 + 9])))
			out.rustle[s[1]][1].append(float(s[2]) * absf(xf[i * 10 + 7]))
		out["box"] = (out.box as AABB).expand(at) if out.has("box") else AABB(at, Vector3.ZERO)
	return out


## Each frame, by area_sound.gd: `p` is where the hero is.
func tick(area, dt: float, p: Vector3) -> void:
	_left -= dt
	if _left <= 0.0:
		_look(area, p)
		_left = EACH
	_blow(area, p)
	for e in _players:
		e.gain = move_toward(float(e.gain), float(e.want), dt / CHANGE)
		(e.pl as AudioStreamPlayer).volume_db = linear_to_db(maxf(float(e.gain) * float(area._mute_gain), 0.0001))
		if float(e.want) <= 0.0:
			continue
		var rs: Array = area.ambient_info(int(e.kind)).random
		if (e.next as Array).size() != rs.size():
			e.next = rs.map(func(x): return randf_range(0.0, float(x.period[1])))
		for i in rs.size():
			e.next[i] = float(e.next[i]) - dt
			if float(e.next[i]) <= 0.0:
				e.next[i] = randf_range(float(rs[i].period[0]), float(rs[i].period[1]))
				area._shot(rs[i], e.from, area.is_night(area.Weather.time_of_day()))
	for e in _players.filter(func(q): return float(q.gain) <= 0.0 and float(q.want) <= 0.0):
		(e.pl as AudioStreamPlayer).queue_free()
		_players.erase(e)


# The hero's blow (hero.gd _swing, _use): at the moment it lands.
func _blow(area, p: Vector3) -> void:
	var s = area.hero.get("_swing") if area.hero != null else null
	if not (s is Dictionary) or (s as Dictionary).is_empty():
		return
	if not is_same(s, _swing):
		_swing = s
		_struck = false
	var use = area.hero.get("_use")
	if _struck or not (use is Dictionary) or (use as Dictionary).is_empty() or float(s.get("t", 0.0)) * float(s.get("speed", 1.0)) < maxf(float(use.get("hit_at", 0.0)), 0.0):
		return
	_struck = true
	var reach := float(use.get("reach", 1.0))
	if use.get("harmless", false) or reach >= Rules.num("fight.ranged_from", 3.0) or not Rules.flag("sound.foliage_struck", true):
		return
	var hit := struck_by(area.chunks, p, area.hero.basis.x, reach + float(area.hero.get("radius") if area.hero.get("radius") != null else 0.0) + TRUNK)
	if hit > 0:
		played += 1
		area._shot({"time": 0, "sound": hit, "radius": [0.0, 0.0], "height": [0.0, 0.0]}, Vector3.ZERO, false)


## The sound of the nearest plant a blow from `p` along `way` strikes, 0: none.
static func struck_by(chunks: Array, p: Vector3, way: Vector3, reach: float) -> int:
	var best := reach
	var out := 0
	for c in chunks:
		var f: Dictionary = c.get("foliage", {})
		if (f.get("struck", {}) as Dictionary).is_empty():
			continue
		var l: Vector3 = (c.inv as Transform3D) * p
		if f.has("box") and not (f.box as AABB).grow(reach).has_point(l):
			continue
		var to: Vector3 = (c.inv as Transform3D).basis * way
		for sound in f.struck:
			for at: Vector3 in f.struck[sound]:
				var d := Vector2(at.x - l.x, at.y - l.y)
				if d.length() < best and absf(at.z - l.z) < 2.0 and (d.length() < TRUNK or d.normalized().dot(Vector2(to.x, to.y).normalized()) >= AHEAD):
					best = d.length()
					out = int(sound)
	return out


func _look(area, p: Vector3) -> void:
	var near := {}      # ambient -> [how far, from him to the nearest]
	var stands := {}
	var goes: bool = _last != null and ((_last as Vector3).distance_to(p)) / EACH >= Rules.num("sound.foliage_speed", 0.5)
	_last = p
	if Rules.flag("sound.foliage", true):
		for c in area.chunks:
			var f: Dictionary = c.get("foliage", {})
			if not f.has("box"):
				continue
			var l: Vector3 = (c.inv as Transform3D) * p
			if not (f.box as AABB).grow(FAR).has_point(l):
				continue
			for kind in f.hum:
				for at: Vector3 in f.hum[kind]:
					var d := at.distance_squared_to(l)
					if not near.has(kind) or d < float(near[kind][0]):
						near[kind] = [d, (c.inv as Transform3D).basis.inverse() * (at - l)]
			for sound in f.rustle:
				var ats: PackedVector3Array = f.rustle[sound][0]
				var rs: PackedFloat32Array = f.rustle[sound][1]
				for n in ats.size():
					var to := ats[n] - l      # (to the hero's middle, a metre up)
					if (to + Vector3(0, 0, -1)).length_squared() < rs[n] * rs[n]:
						var key := "%d:%d:%d:%d" % [int(c.scene), int(c.position.x), sound, n]
						stands[key] = true
						if goes and not _in.has(key):
							played += 1
							area._shot({"time": 0, "sound": int(sound), "radius": [0.0, 0.0], "height": [0.0, 0.0]}, Vector3.ZERO, false)
						elif not goes and not _in.has(key):
							stands.erase(key)
	_in = stands
	var order := near.keys()
	order.sort_custom(func(a, b): return float(near[a][0]) < float(near[b][0]))
	var wanted := {}
	for kind in order.slice(0, Rules.whole("sound.foliage_kinds", 2)):
		var info: Dictionary = area.ambient_info(int(kind))
		var sound := int(info.background)
		var reach: float = float(area.sound_info(sound).range) if sound > 0 else 0.0
		var loud := clampf(1.0 - sqrt(float(near[kind][0])) / reach, 0.0, 1.0) if reach > 0.0 else 0.0
		if loud > 0.01:
			wanted[kind] = [sound, loud, near[kind][1]]
	for e in _players:
		e.want = float(wanted[e.kind][1]) if wanted.has(e.kind) else 0.0
		if wanted.has(e.kind):
			e.from = wanted[e.kind][2]
			wanted.erase(e.kind)
	for kind in wanted:
		var stream = area._stream(int(wanted[kind][0]), true)      # (null while it is read)
		if stream == null:
			continue
		var pl := AudioStreamPlayer.new()
		pl.bus = area.world_bus()
		pl.stream = stream
		pl.volume_db = -80.0
		area.add_child(pl)
		pl.play()
		_players.append({"kind": kind, "sound": wanted[kind][0], "pl": pl, "gain": 0.0, "want": wanted[kind][1], "next": [], "from": wanted[kind][2]})
