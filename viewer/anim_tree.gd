# How an actor's clips go over into one another, by its animation tree: ActorDefinition.snoAnimTree -> AnimTreeDefinition (group 67, 90
# records, which 6,228 actors name; docs/08 M8b). We have no tree: one clip plays at a time (AnimationPlayer). What is taken from it is how
# long each change takes (clip_anim.gd blend), and which of the gaits' clips belongs to which speed.
#   ptLeaf: the clips, by snoPowerAnimKey, or the place of whatever plays in a layer (eAnimLayer);
#   ptNode: what mixes them: ptChildren[].dwChildIndex, bit 31 set: a leaf, else a node (dwRootNode the topmost). eNodeType 2, 8, 0 and 7
#     choose by eBlendParam (0: the speed ahead in m/s, 21: the turn in degrees, 5: whether it stands), 1 and 3 lay one over another.
# Layers, by the clips the prototypes name in them: 0 a power's (skeleton_boss: an attack), 2 standing, 10 death (skeleton_boss_reac_death).
# HYPOTHESIS: 8 what it does when struck. HYPOTHESIS: a change between two leaves takes the tBlendIn of the node where their ways part; going
#   back from a layer takes the tBlendOut of the node the layer lies in.
# NOT USED: eBlendCurve (the engine's own fade is even), the turns' clips, the mixes of two speeds (ours plays one clip and hurries
#   it: ambient.gd tempo_of), sync groups, eBoneWeightSet, conditions, flPlaySpeed (not 1 on 14 leaves of 2,172), ActorDefinition.tAnimTreeOverride.
extends RefCounted

const LEAF := 0x80000000
const DEEP := 16
const KEYS := {"idle": "AnimKey_Neutral", "walk": "AnimKey_Walk", "run": "AnimKey_Run", "sprint": "AnimKey_Sprint"}
const POWER := 0                 # eAnimLayer
const STRUCK := 8
const AHEAD := 0                 # eBlendParam: the speed ahead


## {"blend": {"idle>walk": seconds ...}, "back": {"power": seconds, "struck": seconds}, "gaits": {"walk": m/s ...}}; {} where there is none.
## Reads records: for the worker.
static func of_actor(storage, actor: int) -> Dictionary:
	var a = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	var link = a.get("snoAnimTree") if a is Dictionary else null
	return of(JSON.parse_string(storage.record_json(int(link.sno)))) if link is Dictionary and int(link.get("sno", -1)) > 0 else {}


static func of(r) -> Dictionary:
	if not (r is Dictionary) or not (r.get("ptNode") is Array) or (r.ptNode as Array).is_empty():
		return {}
	var ways := {}      # key or "layer<n>" -> [[node, child] ... from the top], the first found
	_walk(r, int(r.get("dwRootNode", 0)), [], ways)
	var out := {"blend": {}, "back": {}, "gaits": {}}
	for a in KEYS:
		for b in KEYS:
			if a != b:
				var node := _part(r, ways.get(KEYS[a], []), ways.get(KEYS[b], []))
				if not node.is_empty():
					out.blend["%s>%s" % [a, b]] = float((node.tBlendIn as Dictionary).get("flBlendTime", 0.0))
	for l in [["power", POWER], ["struck", STRUCK]]:
		var node := _part(r, ways.get(KEYS.idle, []), ways.get("layer%d" % l[1], []))
		if not node.is_empty():
			out.back[l[0]] = float((node.tBlendOut as Dictionary).get("flBlendTime", 0.0))
	for n in r.ptNode:
		if int(n.eBlendParam) != AHEAD:
			continue
		for c in n.ptChildren:
			var i := int(c.dwChildIndex)
			if i < LEAF or i - LEAF >= (r.ptLeaf as Array).size():
				continue
			for g in ["walk", "run", "sprint"]:
				if _key(r.ptLeaf[i - LEAF]) == KEYS[g] and not out.gaits.has(g):
					out.gaits[g] = float((c.tBlendCase as Dictionary).get("flFloatLiteral", 0.0))
	return out


static func _key(leaf: Dictionary) -> String:
	var k = leaf.get("snoPowerAnimKey")
	return String(k.get("name", "")) if k is Dictionary else "layer%d" % int(leaf.get("eAnimLayer", -1))


static func _walk(r: Dictionary, at: int, way: Array, ways: Dictionary) -> void:
	if at >= LEAF:
		if at - LEAF < (r.ptLeaf as Array).size():
			var k := _key(r.ptLeaf[at - LEAF])
			if not ways.has(k):
				ways[k] = way
		return
	if at < 0 or at >= (r.ptNode as Array).size() or way.size() >= DEEP:
		return
	var i := 0
	for c in r.ptNode[at].ptChildren:
		_walk(r, int(c.dwChildIndex), way + [[at, i]], ways)
		i += 1


# The node where two ways part; {} when there is none.
static func _part(r: Dictionary, a: Array, b: Array) -> Dictionary:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return r.ptNode[a[i][0]] if a[i][0] == b[i][0] else {}
	return {}


## Seconds from the clip `now` to `next` (the names our players have them by); below 0 where the tree says nothing of it.
static func seconds(tree: Dictionary, now: String, next: String) -> float:
	if tree.is_empty() or not KEYS.has(next):
		return -1.0
	if KEYS.has(now):
		return float(tree.blend.get("%s>%s" % [now, next], -1.0))
	if now.begins_with("attack") or now.begins_with("merc_"):
		return float(tree.back.get("power", -1.0))
	return float(tree.back.get("struck", -1.0)) if now in ["hit", "stunned"] else -1.0
