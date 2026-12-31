extends RefCounted
# What the achievements (and what else gives them) have given the account: titles, emblems, products of the shop as owned; things and
# currencies go to the hero at once, a thing that finds no room waits. A part of the save: "rewards". OURS: the server keeps and gives these.
#
#   rewards.give({kind, sno, currency, count})      kind: "title", "emblem", "product", "item", "currency"
#   rewards.has("title", sno) / rewards.of("title") -> [sno, ...]

signal got(kind: String, sno: int)

const KEPT := ["title", "emblem", "product"]

var play = null
var owned := {"title": {}, "emblem": {}, "product": {}}
var waiting: Array = []       # [sno, count] of things without room


func give(w: Dictionary) -> void:
	var kind := String(w.kind)
	if kind in KEPT:
		if not owned[kind].has(int(w.sno)):
			owned[kind][int(w.sno)] = true
			got.emit(kind, int(w.sno))
	elif kind == "currency":
		if play != null and play.inventory != null:
			play.inventory.add_currency(int(w.currency), int(w.count))
	elif kind == "item":
		waiting.append([int(w.sno), int(w.count)])
		hand_over()


## The things that wait go to the bag, as many as it takes.
func hand_over() -> void:
	if play == null or play.inventory == null or play.items == null:
		return
	var left := []
	for w in waiting:
		var level := int(play.inventory.get("level")) if play.inventory.get("level") != null else 1
		var t: Dictionary = play.items.roll(int(w[0]), maxi(1, level), hash([w[0], Time.get_unix_time_from_system()]))
		var put: int = play.inventory.add(t, int(w[1])) if not t.is_empty() else 0
		if put < int(w[1]):
			left.append([w[0], int(w[1]) - put])
	waiting = left


func has(kind: String, sno: int) -> bool:
	return (owned.get(kind, {}) as Dictionary).has(sno)


func of(kind: String) -> Array:
	return (owned.get(kind, {}) as Dictionary).keys()


func to_save() -> Dictionary:
	var out := {"waiting": waiting}
	for k in KEPT:
		out[k] = of(k)
	return out


func from_save(d: Dictionary) -> void:
	for k in KEPT:
		owned[k] = {}
		for s in (d.get(k, []) if d.get(k) is Array else []):
			owned[k][int(s)] = true
	waiting = []
	for w in (d.get("waiting", []) if d.get("waiting") is Array else []):
		if w is Array and w.size() == 2:
			waiting.append([int(w[0]), int(w[1])])
