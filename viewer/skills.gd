extends RefCounted
## A hero's learned skills: the nodes bought in the class's skill tree and the powers on the
## bar, and the functions that spend skill points and put skills on the bar. The game does this
## on its server; here it is done locally, by the tree's records.
##
## The tree is the class's skill kit (PlayerClassDefinition.snoSkillKit, SkillKitDefinition):
##   arNodes[]      dwID (the node's id here), dwNodeRequiredPlayerLevel, eRootNodeType (0: a node
##                  with a reward; 1 and 2: nodes without one, the tree's hubs), nExclusiveGroupId,
##                  gbidReward (a row of the balance table SkillTreeRewards: eType 0 unlocks the
##                  power snoPower, eType 1 is an upgrade szPowerMod of it, dwMaxTalentRanks the
##                  ranks it takes), arConnections[].nIndexNode
##   arConnections  nIndexNodeA, nIndexNodeB: the tree's links
## read once by read_tree() (on the worker) and given with set_tree().
##
## What the records say and is kept: a node asks for the hero's level, takes at most its row's
## ranks, and of the nodes of one exclusive group one alone is held.
## OURS (the server decides; each is a rule of rules.gd or marked below):
##   - the points a hero has: skills.points_per_level for each level from skills.points_from_level;
##   - a node can be bought when a link joins it to a bought node or to an open hub; a hub (a node
##     without a reward) is open at its level when it is of eRootNodeType 1 or joined to what is
##     open or bought;
##   - a rank is given back while every other bought node stays joined (skills.refund_free: the
##     game takes gold for it, the price is not in the records read);
##   - a skill goes on the bar when its unlock node is bought (skills.bar_needs_learned).

const Rules := preload("res://viewer/rules.gd")

signal changed   # a node bought or given back, the bar changed, the level changed

# -- the tree (records) -----------------------------------------------------------------------
var kit := 0          # the skill kit's SNO
var nodes: Array = [] # index -> {id, index, level, root, group, links: [index], reward: {}}
var _by_id := {}      # node id (dwID) -> index
var granted_powers: Array = []   # the kit's arDefaultSkillLoadout: held without a point spent

# -- what the hero holds (in play) -------------------------------------------------------------
var ranks := {}       # node id (dwID) -> the rank bought, in the order bought
var slots := {}       # the bar: slot -> power SNO
var last_bought := 0  # the node a rank was bought of last (0: none), for taking it back
var boons := {}       # a druid's: spirit (its reputation's SNO) -> [the boons chosen of it, power SNOs]
var bond := 0         # the spirit he is bonded with (0: none): one boon more of it
signal boons_changed
var ways := {}        # what else his class lets him choose (class_ways.gd groups): the group's key -> [the options' ids], the last chosen last
var sets: Array = []  # the kept sets, as saved: [{name, tree: [{node, rank}], bar: [{slot, power}]}]

## The hero's level (set by who owns the hero, at each level gained).
var level := 1:
	set(v):
		if v != level:
			level = v
			changed.emit()


# -- reading the tree --------------------------------------------------------------------------

## The tree of a skill kit, for set_tree(). Reads records: call it on the worker.
## {kit, nodes: [{id, index, level, root, group, links, reward}]}; reward is {} on a hub, else
## {name, type (0 unlock, 1 upgrade), power, mod, max_rank}. {} when the kit is not read.
static func read_tree(storage, kit_sno: int) -> Dictionary:
	if storage == null or kit_sno <= 0:
		return {}
	var rec = JSON.parse_string(storage.record_json(kit_sno))
	if not (rec is Dictionary) or not (rec.get("arNodes") is Array):
		return {}
	var out_nodes: Array = []
	var raw: Array = rec.arNodes
	for i in raw.size():
		var n = raw[i]
		var e := {"id": 0, "index": i, "level": 0, "root": 0, "group": -1, "links": [], "reward": {}}
		if n is Dictionary:
			e.id = int(n.get("dwID", 0))
			e.level = int(n.get("dwNodeRequiredPlayerLevel", 0))
			e.root = int(n.get("eRootNodeType", 0))
			e.group = int(n.get("nExclusiveGroupId", -1))
			for c in n.get("arConnections", []):
				if c is Dictionary:
					_link(e.links, int(c.get("nIndexNode", -1)), raw.size(), i)
			if n.get("gbidReward") is String:
				var row = JSON.parse_string(storage.balance_row_json(String(n.gbidReward)))
				if row is Dictionary:
					var rp = row.get("snoPower")   # a number, or {sno, name}
					var head = row.get("tHeader")
					e.reward = {"name": String(head.get("szName", "")) if head is Dictionary else "",
						"type": int(row.get("eType", -1)),
						"power": (int(rp.get("sno", -1)) if rp is Dictionary else (int(rp) if rp != null else -1)),
						"mod": int(row.get("szPowerMod", 0)),
						"max_rank": maxi(1, int(row.get("dwMaxTalentRanks", 1)))}
		out_nodes.append(e)
	# the kit's own list of links, both ways
	for c in rec.get("arConnections", []):
		if not (c is Dictionary):
			continue
		var a := int(c.get("nIndexNodeA", -1))
		var b := int(c.get("nIndexNodeB", -1))
		if a >= 0 and a < out_nodes.size() and b >= 0 and b < out_nodes.size():
			_link(out_nodes[a].links, b, out_nodes.size(), a)
			_link(out_nodes[b].links, a, out_nodes.size(), b)
	# a node's own links, made two-way
	for e in out_nodes:
		for j in e.links:
			_link(out_nodes[int(j)].links, int(e.index), out_nodes.size(), int(j))
	# the powers a new hero has without a point spent (arDefaultSkillLoadout)
	var given: Array = []
	for e in rec.get("arDefaultSkillLoadout", []):
		if e is Dictionary and int(e.get("sno", -1)) > 0:
			given.append(int(e.sno))
	return {"kit": kit_sno, "nodes": out_nodes, "loadout": given}


static func _link(links: Array, to: int, count: int, own: int) -> void:
	if to >= 0 and to < count and to != own and not links.has(to):
		links.append(to)


## Takes the tree read by read_tree(). Bought nodes the tree does not have are dropped.
func set_tree(tree: Dictionary) -> void:
	kit = int(tree.get("kit", 0))
	nodes = tree.get("nodes", [])
	granted_powers = tree.get("loadout", [])
	_by_id = {}
	for e in nodes:
		_by_id[int(e.id)] = int(e.index)
	if not nodes.is_empty():
		for id in ranks.keys():
			if not _by_id.has(int(id)) or int(ranks[id]) <= 0:
				ranks.erase(id)
	changed.emit()


## Whether the tree is read.
func ready() -> bool:
	return not nodes.is_empty()


## The tree's node of that id: {id, index, level, root, group, links, reward}, {} when none.
func node(node_id: int) -> Dictionary:
	return nodes[int(_by_id[node_id])] if _by_id.has(node_id) else {}


# -- points ------------------------------------------------------------------------------------

## The skill points the hero has had so far. OURS: skills.points_per_level for each level from
## skills.points_from_level on, plus skills.points_bonus (the game's server counts them; quests
## and renown add to them there).
func points_total() -> int:
	var from := Rules.whole("skills.points_from_level", 2)
	return maxi(0, level - from + 1) * Rules.whole("skills.points_per_level", 1) + Rules.whole("skills.points_bonus", 0) \
		+ (int(more_points.call()) if more_points.is_valid() else 0)


var more_points := Callable()     # () -> int: the points his renown gave (player_progress.gd)


## The points spent: the ranks of all bought nodes.
func points_spent() -> int:
	var n := 0
	for id in ranks:
		n += int(ranks[id])
	return n


func points_left() -> int:
	return points_total() - points_spent()


# -- the tree's nodes: bought ranks ------------------------------------------------------------

## The rank bought of a node (0: not bought).
func rank_of(node_id: int) -> int:
	return int(ranks.get(node_id, 0))


## The most ranks a node takes (its reward row's dwMaxTalentRanks; 0 for a hub or no node).
func max_rank(node_id: int) -> int:
	var e := node(node_id)
	return int((e.get("reward", {}) as Dictionary).get("max_rank", 0)) if not e.is_empty() else 0


func _set_rank(node_id: int, rank: int) -> void:
	if rank <= 0:
		ranks.erase(node_id)
	else:
		ranks[node_id] = rank


## The nodes bought: node id -> rank (a copy), in the order bought.
func bought() -> Dictionary:
	return ranks.duplicate()


# The indices of the nodes that are open: the hubs open at this level and the bought nodes,
# joined from the hubs of eRootNodeType 1. `without`: a node id taken as not bought.
func _open(without := -1) -> Dictionary:
	var bought := {}
	for id in ranks:
		if int(id) != without and int(ranks[id]) > 0 and _by_id.has(int(id)):
			bought[int(_by_id[int(id)])] = true
	var seen := {}
	var todo: Array = []
	for e in nodes:
		if int(e.root) == 1 and level >= int(e.level):
			seen[int(e.index)] = true
			todo.append(int(e.index))
	while not todo.is_empty():
		var i := int(todo.pop_back())
		for j in nodes[i].links:
			if seen.has(int(j)):
				continue
			var e: Dictionary = nodes[int(j)]
			var hub: bool = (e.reward as Dictionary).is_empty()
			if (hub and level >= int(e.level)) or bought.has(int(j)):
				seen[int(j)] = true
				todo.append(int(j))
	return seen


## Why a rank of the node cannot be bought, "" when it can:
##   "tree" (the tree is not read), "unknown" (no such node), "hub" (a node without a reward),
##   "level" (the hero is below the node's level), "max" (all its ranks are bought),
##   "points" (no point left), "group" (another node of its exclusive group is bought),
##   "link" (no link joins it to a bought node or an open hub).
func can_buy(node_id: int) -> String:
	if nodes.is_empty():
		return "tree"
	var e := node(node_id)
	if e.is_empty():
		return "unknown"
	if (e.reward as Dictionary).is_empty():
		return "hub"
	if level < int(e.level):
		return "level"
	var have := rank_of(node_id)
	if have >= int(e.reward.max_rank):
		return "max"
	if points_left() <= 0:
		return "points"
	if have == 0:
		if exclusive_with(node_id) != 0:
			return "group"
		var open := _open()
		var joined := false
		for j in e.links:
			if open.has(int(j)):
				joined = true
				break
		if not joined:
			return "link"
	return ""


## The bought node of the same exclusive group (nExclusiveGroupId), 0 when none.
func exclusive_with(node_id: int) -> int:
	var e := node(node_id)
	if e.is_empty() or int(e.group) < 0:
		return 0
	for id in ranks:
		var other := node(int(id))
		if not other.is_empty() and int(other.id) != node_id and int(other.group) == int(e.group) and int(ranks[id]) > 0:
			return int(other.id)
	return 0


## Buys one rank of the node for one point. With `swap_out` the bought node of its exclusive
## group is given back first. True when bought.
func buy(node_id: int, swap_out := false) -> bool:
	var other := exclusive_with(node_id)
	var others_rank := rank_of(other) if other != 0 else 0
	if swap_out and other != 0 and rank_of(node_id) == 0:
		_set_rank(other, 0)
	if can_buy(node_id) != "":
		if swap_out and other != 0 and others_rank > 0:
			_set_rank(other, others_rank)   # nothing changed
		return false
	_set_rank(node_id, rank_of(node_id) + 1)
	last_bought = node_id
	changed.emit()
	return true


## One change of the tree: {node, change (ranks: more, or less when below 0), swap (the bought
## node of its exclusive group given back for it, 0 or absent: none)}. All of it or nothing:
## true when done.
func apply(op: Dictionary) -> bool:
	var node_id := int(op.get("node", 0))
	var change := int(op.get("change", 0))
	var swap := int(op.get("swap", 0)) if op.get("swap") != null else 0
	if change == 0 or (swap != 0 and (change < 0 or exclusive_with(node_id) != swap)):
		return false
	var before := [ranks.duplicate(), slots.duplicate(), last_bought]
	for i in absi(change):
		if not (buy(node_id, swap != 0) if change > 0 else refund(node_id)):
			ranks = before[0]
			slots = before[1]
			last_bought = before[2]
			changed.emit()
			return false
	return true


## Why a rank of the node cannot be given back, "" when it can: "none" (not bought), "link"
## (its last rank holds other bought nodes to the tree), "price" (when skills.refund_free is
## off: the game's price is not known here).
func can_refund(node_id: int) -> String:
	var have := rank_of(node_id)
	if have <= 0:
		return "none"
	if not Rules.flag("skills.refund_free", true):
		return "price"
	if have == 1 and not nodes.is_empty():
		var open := _open(node_id)
		for other in ranks:
			var id := int(other)
			if id == node_id or not _by_id.has(id):
				continue
			if not open.has(int(_by_id[id])):
				return "link"
	return ""


## Gives one rank of the node back (the point returns). True when done.
func refund(node_id: int) -> bool:
	if can_refund(node_id) != "":
		return false
	_set_rank(node_id, rank_of(node_id) - 1)
	var e := node(node_id)
	if not e.is_empty() and int((e.reward as Dictionary).get("type", -1)) == 0:
		_drop_unlearned([int(e.reward.power)])
	changed.emit()
	return true


## Gives every bought rank back (and clears the bar of what is no longer learned).
func refund_all() -> void:
	var had := learned_powers()
	ranks = {}
	_drop_unlearned(had)
	changed.emit()


# -- what is learned ---------------------------------------------------------------------------

## The rank of a power: the rank bought of its unlock node (reward type 0), 0 when not learned.
func power_rank(power: int) -> int:
	for id in ranks:
		var e := node(int(id))
		if not e.is_empty() and int((e.reward as Dictionary).get("type", -1)) == 0 and int(e.reward.power) == power:
			return int(ranks[id])
	return 0


## Every power's rank, as power_rank() tells it: power SNO -> rank, for the fight (combat.gd learned).
func power_ranks() -> Dictionary:
	var out := {}
	for pw in learned_powers():
		out[int(pw)] = power_rank(int(pw))
	return out


## The powers learned (their unlock nodes bought), in the order bought.
func learned_powers() -> Array:
	var out: Array = []
	for id in ranks:
		var e := node(int(id))
		if not e.is_empty() and int((e.reward as Dictionary).get("type", -1)) == 0 and int(ranks[id]) > 0 and not out.has(int(e.reward.power)):
			out.append(int(e.reward.power))
	return out


## The upgrades bought of a power: the szPowerMod hashes of its bought nodes of type 1.
func power_mods(power: int) -> Array:
	var out: Array = []
	for id in ranks:
		var e := node(int(id))
		if not e.is_empty() and int((e.reward as Dictionary).get("type", -1)) == 1 and int(e.reward.power) == power and int(ranks[id]) > 0:
			out.append(int(e.reward.mod))
	return out


## Every power's upgrades, as power_mods() tells them: power SNO -> [hashes], for the fight (combat.gd learned).
func power_upgrades() -> Dictionary:
	var out := {}
	for id in ranks:
		var e := node(int(id))
		if not e.is_empty() and int((e.reward as Dictionary).get("type", -1)) == 1 and int(ranks[id]) > 0:
			(out.get_or_add(int(e.reward.power), []) as Array).append(int(e.reward.mod))
	return out


## The unlock node's id of a power in the tree (0 when the tree has none).
func node_of_power(power: int) -> int:
	for e in nodes:
		if int((e.reward as Dictionary).get("type", -1)) == 0 and int(e.reward.power) == power:
			return int(e.id)
	return 0


# -- the bar ----------------------------------------------------------------------------------

## Why the power cannot go to the bar's slot, "" when it can: "slot" (no such slot: the bar has
## fight.bar_skills of them), "learned" (its unlock node is not bought; only when the tree has
## the power and skills.bar_needs_learned is on).
func can_assign(power: int, slot: int, force := false) -> String:
	if slot < 0 or slot >= Rules.whole("fight.bar_skills", 4):
		return "slot"
	if power > 0 and not force and Rules.flag("skills.bar_needs_learned", true) and node_of_power(power) != 0 \
			and power_rank(power) <= 0 and not granted_powers.has(power):
		return "learned"
	return ""


## Puts a power on a slot of the bar (a power already on another slot moves; 0 or less empties
## the slot). True when done. `force`: also a power not learned (a new hero's first bar, filled
## by the play scene with the class's set).
func assign(power: int, slot: int, force := false) -> bool:
	if power <= 0:
		return clear_slot(slot)
	if can_assign(power, slot, force) != "":
		return false
	for sl in slots.keys():
		if int(slots[sl]) == power:
			slots.erase(sl)
	slots[slot] = power
	changed.emit()
	return true


func clear_slot(slot: int) -> bool:
	if slots.has(slot):
		slots.erase(slot)
		changed.emit()
		return true
	return false


## The power on a slot of the bar (0: empty).
func skill_at(slot: int) -> int:
	return int(slots.get(slot, 0))


## The bar: the powers by slot, fight.bar_skills long, 0 for an empty slot.
func bar() -> Array:
	var out: Array = []
	for i in Rules.whole("fight.bar_skills", 4):
		out.append(skill_at(i))
	return out


# `powers` whose unlock was given back leave the bar (not the kit's granted ones)
func _drop_unlearned(powers: Array) -> void:
	if not Rules.flag("skills.bar_needs_learned", true):
		return
	for sl in slots.keys():
		var pw := int(slots[sl])
		if powers.has(pw) and power_rank(pw) <= 0 and not granted_powers.has(pw):
			slots.erase(sl)


# -- the save part -----------------------------------------------------------------------------
# The hero's part "skills" (opisy/zapis_gry.md 2.4; the names are ours):
#   tree          [{node, rank}] the nodes bought, in the order bought. `node` is the tree record's
#                 arNodes[].dwID. HYPOTHESIS: the id stays the same between the game's versions
#   last_bought   the node a rank was bought of last (0: none)
#   bar           [{slot, power}] the bar's filled slots, by slot; `power` is the power's record
#   points_spent  the ranks bought, all together (written for who reads the file; counted from
#                 `tree` when read)
#   sets          the kept sets: [{name, tree, bar}], `tree` and `bar` as above

static func _whole(v, otherwise := 0) -> int:
	return int(v) if v is int or v is float else otherwise


static func _tree_list(r: Dictionary) -> Array:
	var out: Array = []
	for id in r:
		out.append({"node": int(id), "rank": int(r[id])})
	return out


static func _bar_list(b: Dictionary) -> Array:
	var at := b.keys()
	at.sort()
	var out: Array = []
	for sl in at:
		out.append({"slot": int(sl), "power": int(b[sl])})
	return out


# node id -> rank of a saved `tree`, whole numbers (JSON gives fractions), in its order
static func _read_tree(v) -> Dictionary:
	var out := {}
	for e in v if v is Array else []:
		if e is Dictionary and _whole(e.get("node")) != 0 and _whole(e.get("rank")) > 0:
			out[_whole(e.get("node"))] = _whole(e.get("rank"))
	return out


# slot -> power of a saved `bar`, whole numbers; a power stands on one slot
static func _read_bar(v) -> Dictionary:
	var out := {}
	for e in v if v is Array else []:
		if e is Dictionary and _whole(e.get("slot"), -1) >= 0 and _whole(e.get("power")) > 0 and not out.values().has(_whole(e.get("power"))):
			out[_whole(e.get("slot"), -1)] = _whole(e.get("power"))
	return out


## All the boons chosen (class_ways.gd picked).
func boon_powers() -> Array:
	var out := []
	for s in boons:
		out.append_array(boons[s])
	return out


func boons_of(spirit: int) -> Array:
	return boons.get(spirit, [])


## A boon is chosen, or given up when it was. OURS: with no room for it the first chosen of that spirit gives way.
func pick_boon(spirit: int, power: int) -> void:
	var of: Array = boons.get_or_add(spirit, [])
	if power in of:
		of.erase(power)
	else:
		of.append(power)
	_trim_boons()


## The spirit he is bonded with: another one, or none when it is the same again.
func pick_bond(spirit: int) -> void:
	bond = 0 if bond == spirit else spirit
	_trim_boons()


## An option of a group of `places` is chosen, or given up when it was. OURS: with no room for it the first chosen gives way.
func pick_way(key: String, id: int, places := 1) -> void:
	var of: Array = (ways.get(key, []) as Array).duplicate()
	if id in of:
		of.erase(id)
	else:
		of.append(id)
	while of.size() > places:
		of.pop_front()
	ways[key] = of
	if of.is_empty():
		ways.erase(key)
	boons_changed.emit()


func _way_list() -> Array:
	var out := []
	for k in ways:
		for id in ways[k]:
			out.append({"way": String(k), "id": int(id)})
	return out


func _read_ways(d: Dictionary) -> void:
	ways = {}
	for e in d.get("ways") if d.get("ways") is Array else []:
		if e is Dictionary and e.get("way") is String and _whole(e.get("id")) > 0 and not _whole(e.id) in ways.get(e.way, []):
			(ways.get_or_add(String(e.way), []) as Array).append(_whole(e.id))


func _trim_boons() -> void:
	for s in boons.keys():
		while (boons[s] as Array).size() > (2 if int(s) == bond else 1):
			(boons[s] as Array).pop_front()
		if (boons[s] as Array).is_empty():
			boons.erase(s)
	boons_changed.emit()


func _boon_list() -> Array:
	var out := []
	for s in boons:
		for p in boons[s]:
			out.append({"spirit": int(s), "power": int(p)})
	return out


func _read_boons(d: Dictionary) -> void:
	boons = {}
	bond = _whole(d.get("bond"))
	for e in d.get("boons") if d.get("boons") is Array else []:
		if e is Dictionary and _whole(e.get("spirit")) > 0 and _whole(e.get("power")) > 0:
			(boons.get_or_add(_whole(e.spirit), []) as Array).append(_whole(e.power))
	_trim_boons()


## The part. Nothing ({}: the file keeps what it has) while the tree is not read and nothing is
## held: a save in that time would write an empty bar over the hero's.
func to_save() -> Dictionary:
	if not ready() and ranks.is_empty() and slots.is_empty() and sets.is_empty() and boons.is_empty() and bond == 0 and ways.is_empty():
		return {}
	return {"tree": _tree_list(ranks), "last_bought": last_bought if rank_of(last_bought) > 0 else 0,
		"bar": _bar_list(slots), "points_spent": points_spent(), "sets": sets.duplicate(true), "boons": _boon_list(), "bond": bond, "ways": _way_list()}


## Takes the part: a missing field is a new hero's. With the tree read, a node it does not have
## is dropped and a rank past the node's is cut (set_tree() does the first when the tree comes later).
func from_save(d: Dictionary) -> void:
	ranks = _read_tree(d.get("tree"))
	if ready():
		for id in ranks.keys():
			if not _by_id.has(int(id)):
				ranks.erase(id)
			elif max_rank(int(id)) > 0:
				ranks[id] = mini(int(ranks[id]), max_rank(int(id)))
	slots = _read_bar(d.get("bar"))
	last_bought = _whole(d.get("last_bought"))
	if rank_of(last_bought) <= 0:
		last_bought = 0
	_read_ways(d)
	_read_boons(d)
	sets = []
	for e in d.get("sets") if d.get("sets") is Array else []:
		if e is Dictionary:
			sets.append({"name": String(e.get("name", "")) if e.get("name") is String else "",
				"tree": _tree_list(_read_tree(e.get("tree"))), "bar": _bar_list(_read_bar(e.get("bar")))})
	changed.emit()
