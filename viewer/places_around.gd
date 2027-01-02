# Where those who go with the hero stand round him: the places his own record gives them (actor_fields.gd "around", ActorDefinition
# .ptBrainData[0].tAIDisperseData.arTiers[]). Each layer is for one kind of them, by the hash of its name: "npc_follower" 1.8 m off anywhere but
# at his left back, "merc_front" 2.2 m before him, "wolf" 2.5 m behind, a necromancer's "skeletonwarrior" 8 m before him, "skeletoncaster"
# 2.5 m behind, "golem" 2.5 m, "bear", "demonsummon" and so on; the classes differ.
# HYPOTHESIS: who is of which layer: the layer whose name is one word or several next to one another in his actor's own name
#   (..._skeletonWarrior_..., Druid_Wolf_...); the angle is counted from the way the hero faces, to his left.
# OURS: of the places still free he takes the nearest; more of them than places share; one of no layer stands as a follower does;
#   where the hero's record is not read yet or gives no layers, followers.behind m behind him.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const FOLLOWER := "npc_follower"
const MERCENARY := "merc_front"

static var _taken := {}      # layer's hash -> {the how manieth place: the one who has it (weak: his node)}


## The layer of `around` (hash -> tier) for an actor of this name; 0 when it has none for him.
static func layer_of(around: Dictionary, name: String, otherwise := FOLLOWER) -> int:
	var words: Array = MonsterCasts.words(name)
	for many in range(mini(3, words.size()), 0, -1):
		for i in words.size() - many + 1:
			var h := GameText.token_hash("".join(words.slice(i, i + many)))
			if around.has(h):
				return h
	var h := GameText.token_hash(otherwise)
	return h if around.has(h) else 0


## The `nth` place of a tier, seen from the hero (his facing +X).
static func place(tier: Dictionary, nth: int) -> Vector3:
	var n := maxi(1, int(tier.places))
	var gaps := n if float(tier.wide) >= TAU - 0.01 else n - 1      # (all the way round the last is not the first)
	return Vector3(float(tier.far), 0, 0).rotated(Vector3(0, 0, 1), float(tier.from) + (float(tier.wide) * (nth % n) / gaps if gaps > 0 else 0.0))


## Where the actor `a` stands beside `hero`: {"at", "far" (m from him), "slack"}. `facts`: the hero's own (stats.gd facts).
static func of(facts: Dictionary, a: Dictionary, name: String, hero: Node3D, otherwise := FOLLOWER) -> Dictionary:
	var around: Dictionary = facts.get("around", {}) if Rules.flag("followers.record_places", true) else {}
	var layer := layer_of(around, name, otherwise) if not around.is_empty() else 0
	if layer == 0 or not is_instance_valid(a.get("node")):
		return {"at": hero.position - hero.basis.x.normalized() * Rules.num("followers.behind", 2.0), "far": Rules.num("followers.behind", 2.0), "slack": 0.0}
	var tier: Dictionary = around[layer]
	var turn := hero.basis.orthonormalized()
	var had: Dictionary = _taken.get_or_add(layer, {})
	var nth := -1
	for k in had.keys():
		var who = (had[k] as WeakRef).get_ref()
		if who == null or (who as Node).is_queued_for_deletion():
			had.erase(k)
		elif who == a.node:
			nth = k
	if nth < 0 or nth >= int(tier.places) and had.size() < int(tier.places):
		if nth >= 0:
			had.erase(nth)
		var here := (a.node as Node3D).position
		var least := INF
		for i in int(tier.places):
			var d := here.distance_to(hero.position + turn * place(tier, i))
			if not had.has(i) and d < least:
				least = d
				nth = i
		if nth < 0:      # all are taken
			nth = int(tier.places)
			while had.has(nth):
				nth += 1
		had[nth] = weakref(a.node)
	return {"at": hero.position + turn * place(tier, nth), "far": float(tier.far), "slack": float(tier.slack)}


## The `nth` place for one of this name who is yet to come; null when the record has none for him.
static func nth_of(facts: Dictionary, name: String, hero: Node3D, nth: int):
	var around: Dictionary = facts.get("around", {}) if Rules.flag("followers.record_places", true) else {}
	var layer := layer_of(around, name) if not around.is_empty() else 0
	return hero.position + hero.basis.orthonormalized() * place(around[layer], nth) if layer != 0 else null


## Another hero or another world.
static func clear() -> void:
	_taken.clear()
