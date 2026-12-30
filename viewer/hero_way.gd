# How the hero's way is found. It asks nothing of the scene, only the storage's walk grid, so a far one is
# looked for on a thread of the pool beside the play (sw_storage.cpp nav_search holds the grid it began with):
# over open ground a search takes up to some 400 ms. With a library that has no nav_search all is asked at once.
extends RefCounted

const POCKET := 200          # ours: a search that went through no more places than this (0.5 m each way) was shut in
# A path that starts where the walker stands: the grid snaps a start to the nearest floor, which
# may be one above or below (a roof over the hero: he would be lifted onto it). START_RISE ours.
const START_RISE := 1.0
const SAME_PLACE := 0.75     # ours: m, a place of the grid no farther off is the one he stands on (it is 0.5 m wide)


static func beside(storage) -> bool:
	return storage != null and storage.has_method("nav_search")


## {path, expanded, reached, error}; `near_by` as nav_path's. `over`: over traversals too (traversal.gd), those of the
## path under "crossings". `most`: no more places gone through than this (0: to the end). A goal that nothing leads to
## sends a search over all the ground that stands, 30 to 400 ms of it; "cut" tells that it ended before that.
static func search(storage, from: Vector3, to: Vector3, near_by := 0.0, over := false, most := 0) -> Dictionary:
	var r := {}
	if most > 0 and beside(storage) and storage.get_method_argument_count("nav_search") >= 5:
		r = storage.nav_search(from, to, near_by, over, most)
	elif beside(storage):
		r = storage.nav_search(from, to, near_by, true) if over else storage.nav_search(from, to, near_by)
	else:
		r["path"] = storage.nav_path(from, to, near_by)
		var last: Array = storage.nav_last()   # [places gone through, whether the target was reached]
		r["expanded"] = last[0]
		r["reached"] = last[1]
		r["error"] = str(storage.get_error())
	var p: PackedVector3Array = r.path
	if p.size() >= 2 and absf(p[0].z - from.z) > START_RISE:
		r.path = PackedVector3Array()
	return r


## The way `q` asks for: {from, targets, near_by, over (search)}, and with `each` the first of the targets that a way leads to
## (the floors under the cursor), else the first target. With `far` one search only (hero.gd _far_place). With `most` a
## search that is cut short (see search) ends it all, and is given back as it is. It holds for all the searches of the
## call together, as `until` does (Time.get_ticks_usec): past it no other is begun, and what is given back is "cut" too.
static func find(storage, q: Dictionary) -> Dictionary:
	var from: Vector3 = q.from
	var over: bool = q.get("over", false)
	var most: int = q.get("most", 0)
	var until: int = q.get("until", 0)
	if q.get("far", false):
		var way := search(storage, from, q.targets[0], q.near_by, over)
		if (way.path as PackedVector3Array).size() < 2 and int(way.expanded) <= POCKET:
			# (in a pocket: from points round him, as below)
			for r: float in [0.5, 1.0, 1.5]:
				for k in 8:
					var one := search(storage, from + Vector3(cos(TAU * k / 8.0) * r, sin(TAU * k / 8.0) * r, 0), q.targets[0], q.near_by, over)
					if (one.path as PackedVector3Array).size() >= 2 and int(one.expanded) > POCKET:
						one["aside"] = r
						return one
		return way
	if q.get("each", false):
		for t: Vector3 in q.targets:
			var r := search(storage, from, t, 0.0, over, most)
			if r.get("cut", false):
				return r
			if (r.path as PackedVector3Array).size() >= 2:
				r["target"] = t
				return r
			most = _left(most, r)
			if _over_time(until):
				return _cut()
	var target: Vector3 = q.targets[0]
	var out := search(storage, from, target, q.near_by, over, most)
	if out.get("cut", false):
		return out
	# he stands on the very place he is sent to: the way is one point long, and no pocket's
	if out.reached and (out.path as PackedVector3Array).size() == 1:
		var here: Vector3 = out.path[0]
		if Vector2(here.x - from.x, here.y - from.y).length() < SAME_PLACE and absf(here.z - from.z) <= START_RISE:
			out["path"] = PackedVector3Array([from, here])
			out["target"] = target
			return out
	if ((out.path as PackedVector3Array).size() < 2 or not out.reached) and (out.reached or int(out.expanded) <= POCKET):
		# the hero may stand in a pocket of the grid (pushed into a prop's edge): try from
		# points round him, up to 1.5 m away (ours)
		var why: String = out.error
		var last := out
		for r: float in [0.5, 1.0, 1.5]:
			var open_ground := false   # a search over open ground found no way: from the next point it would be the same
			var found := {}
			for k in 8:
				if _over_time(until):
					return _cut()
				most = _left(most, last)
				var a := TAU * k / 8.0
				var one := search(storage, from + Vector3(cos(a) * r, sin(a) * r, 0), target, q.near_by, over, most)
				last = one
				if one.get("cut", false):
					return one
				open_ground = not one.reached and int(one.expanded) > POCKET
				if (one.path as PackedVector3Array).size() >= 2 and (one.reached or open_ground):
					found = one
				if not found.is_empty() or open_ground:
					break
			if not found.is_empty():
				out = found
				out["aside"] = r
				out["error"] = why
			if not found.is_empty() or open_ground:
				break
	out["target"] = target
	return out


static func _cut() -> Dictionary:
	return {"path": PackedVector3Array(), "expanded": 0, "reached": false, "cut": true, "error": ""}

# What is left of `most` after the search `r` (0 stays "no end").
static func _left(most: int, r: Dictionary) -> int:
	return maxi(1, most - int(r.expanded)) if most > 0 else 0


static func _over_time(until: int) -> bool:
	return until > 0 and Time.get_ticks_usec() > until


## The way `path`, found from where the hero stood, taken up from where he has come to meanwhile: straight to the
## farthest of its first points that he can go straight to, else by a short search to its beginning. Empty when
## neither goes. `past`: how many metres along it are looked at; `most`: as search's.
static func join(storage, at: Vector3, path: PackedVector3Array, past: float, most := 0) -> PackedVector3Array:
	var last := 0
	var along := 0.0
	while last + 1 < path.size() and along < past:
		last += 1
		along += path[last].distance_to(path[last - 1])
	for i in range(last, -1, -1):
		var s: PackedVector3Array = storage.nav_straight(at, path[i])
		var end := s[-1] if not s.is_empty() else Vector3.INF
		if Vector2(end.x - path[i].x, end.y - path[i].y).length() < 0.1 and absf(end.z - path[i].z) < 0.25:
			s.append_array(path.slice(i + 1))
			return s
	var to_it: PackedVector3Array = search(storage, at, path[0], 0.0, false, most).path
	if to_it.size() >= 2:
		to_it.append_array(path.slice(1))
	return to_it
