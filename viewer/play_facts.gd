extends RefCounted
# What a condition (group 51) may ask of the hero and of the world he stands in, as the play has it now: quest_conditions.gd
# judges by it. Only numbers, texts and lists, nothing of the scene, so that the worker may judge by them too. What the play does
# not know yet (achievements not read, no region under the hero) is left out, and the question stays open.
#
# And the conditions of the world that the core (condition.cpp) does not know: it takes every leaf it cannot answer for "no",
# negated or not. Those that do hold by these facts are told to it as held (SwStorage.open_conditions), docs/11 conditions.

const QuestConditions = preload("res://viewer/quest_conditions.gd")
const Chains = preload("res://viewer/quest_chains.gd")
const Renown = preload("res://viewer/renown.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Followers = preload("res://viewer/followers.gd")
const Rules = preload("res://viewer/rules.gd")
const WorldStates = preload("res://viewer/world_states.gd")
const PlaceFacts = preload("res://viewer/place_facts.gd")
const Offers = preload("res://viewer/quest_offers.gd")
const Wardrobe = preload("res://viewer/wardrobe.gd")
const CONDITIONS := 51

# The kinds the core answers itself (condition.cpp); a tree of these alone is its own matter.
const CORE := ["AllLogic", "AnyLogic", "NotLogic", "AtLeastLogic", "Quest", "QuestPartyWide", "QuestCallback", "QuestPartyWideCallback",
	"CampaignCallback", "QuestChain", "PrivateGame", "PublicGame", "GameVariableIsSet", "PlayerVariableIsSet", "Season"]
const OF_QUESTS := ["Quest", "QuestPartyWide", "QuestCallback", "QuestPartyWideCallback", "CampaignCallback", "EventCallback", "QuestChain",
	"PostCampaignComplete"]


## The facts of `play` (prologue.gd) but the quests' progress, which the asker adds.
static func of(play) -> Dictionary:
	var out := {"campaign_done": Chains.campaign_done(play.done_quests), "hardcore": SaveGame.part("hero").get("hardcore") == true, "states": WorldStates.values,
		"modifiers": WorldStates.modifiers}
	var hero = play.view.hero if play.view != null and is_instance_valid(play.view) and play.view.hero != null and is_instance_valid(play.view.hero) else null
	if hero != null and hero.get("level") != null:
		out["level"] = int(hero.level)
		var fight = hero.get("combat")
		if fight != null and fight.get("stats") != null:
			out["level_cap"] = int(fight.stats.level_cap())
	_body_of(play, hero, out)
	var r = play.runner if play.runner != null and is_instance_valid(play.runner) else null
	if r != null:
		out["world"] = int(r.world)
		var place := PlaceFacts.known(int(r.world))
		if place.has("features"):
			out["features"] = place.features
		if r.areas_watched:
			out["areas"] = (r.areas_now as Array).duplicate()
		if r._reputations is Dictionary and not (r._reputations as Dictionary).is_empty():
			out["reputations"] = {}
			for sno in r._reputations:
				out.reputations[int(sno)] = Ledger.reputation_level(r.book, int(sno), r._reputations[sno])
		# (one who is to be out in this phase counts before he stands: the phase began, and he comes)
		var out_now := {}
		if int(r.current) >= 0 and r.quest is Dictionary:
			out_now = Followers.of_phase(r.quest, int(r.current))
		var with = play._followers
		if with != null and is_instance_valid(with):
			for a in with.out:
				if with.out[a].a != null:
					out_now[a] = ""
		out["followers"] = out_now.size()
	var inv = play.inventory
	if inv != null:
		out["potions"] = int(inv.potions)
		out["items"] = items_of(inv)
		if play.items != null and play.items.has_method("class_index"):
			out["class"] = int(play.items.class_index(int(inv.class_sno)))
	var p = play.progress
	if p != null and is_instance_valid(p):
		if not p.achievements.all.is_empty():
			out["achievements"] = p.achievements.all.keys().map(func(k): return int(k))
			out["earned"] = p.achievements.when.keys().map(func(k): return int(k))
			var zone := zone_kept(int(out.get("world", -1)), int(p.facts_now().get("zone", -1)))
			if zone >= 0:
				out["zone"] = zone
			out["dungeon"] = PlaceFacts.dungeon_of(p.achievements.dungeons, int(out.get("world", -1))) > 0
		if not p.renown.regions.is_empty():
			out["tracked"] = p.renown.tracked.keys().map(func(k): return int(k))
			out["caches"] = (p.renown.done.get("caches", {}) as Dictionary).keys()
	return out


# The attributes (ActorAttribute, by their names) the play has of its own: {name: what it is now}. The hero never rides here.
static func _body_of(play, hero, out: Dictionary) -> void:
	var now := {"Mounted": 0.0}
	if hero != null:
		now["Player_In_Town_Level_Area"] = 1.0 if hero.get("in_town") == true else 0.0
		var fight = hero.get("combat")
		if fight != null and fight.has_method("fighting"):
			now["In_Combat"] = 1.0 if fight.fighting() else 0.0
	var side = play.get("side_play")
	if side != null and is_instance_valid(side) and side.whispers != null:
		now["Bounty_Points"] = float(side.whispers.favors)
	var ids = play.items.get("_attribute_ids") if play.items != null else null
	if ids is Dictionary and not (ids as Dictionary).is_empty():
		out["attributes"] = {}
		for name in now:
			if ids.has(name):
				out.attributes[int(ids[name])] = now[name]
	var devices = play.view.devices if play.view != null and is_instance_valid(play.view) and play.view.get("devices") != null else null
	if devices != null and is_instance_valid(devices):
		out["buffs"] = (devices.buffs as Array).map(func(b): return int(b.power))
	out["owns_mount"] = not (Wardrobe.account_part().held.mounts as Array).is_empty()
	var way := _mounts_by()
	if not way.is_empty():
		out["mounts"] = way.any(func(q): return play.done_quests.has(q))


# The quests that give the saddle: those to be taken only by who has no mounts unlocked yet. HYPOTHESIS: by such a one's end they are.
static var _saddle = null
static func _mounts_by() -> Array:
	if _saddle == null and not Offers.all.is_empty():
		_saddle = Offers.all.keys().filter(func(q): return _forbids(Offers.all[q].get("roots", []), "PlayerHasUnlockedMountsSubcondition"))
	return _saddle if _saddle != null else []


static func _forbids(nodes, type: String) -> bool:
	return nodes is Array and nodes.any(func(n): return n is Dictionary and (String(n.get("__type", "")) == type and int(n.get("bNegate", 0)) != 0 or _forbids(n.get("arConditions"), type)))


# Between two level areas, and in one no subzone lists, no zone is told: he is in the one he was in last, as long as he is in that world
# (what asks for it was shown and hidden in turns as he walked).
static var _zone_was := [-1, -1]
static func zone_kept(world: int, zone: int) -> int:
	if zone >= 0 or world != int(_zone_was[0]):
		_zone_was = [world, zone]
	return int(_zone_was[1])


## {item record: how many he carries}
static func items_of(inv) -> Dictionary:
	var out := {}
	for tab in inv.TABS:
		for c in inv.cells(tab):
			if c is Dictionary and int(c.get("sno", 0)) > 0:
				out[int(c.sno)] = int(out.get(int(c.sno), 0)) + maxi(1, int(c.get("count", 1)))
	return out


# ---- the world's conditions ----

static var _asked := {}      # condition -> whether it asks for quests; those with a kind the core does not know
static var _read := false


static func _kinds(n: Dictionary, into: Dictionary) -> void:
	into[String(n.get("__type", "")).trim_suffix("Subcondition")] = true
	for s in (n.get("arConditions") if n.get("arConditions") is Array else []):
		if s is Dictionary:
			_kinds(s, into)


## Worker: the conditions the core cannot tell and quest_conditions.gd may. For at most `ms`; true once all are read.
static func read(st, state: Dictionary, ms: int) -> bool:
	if _read:
		return true
	if state.is_empty():
		state["ids"] = (st.toc_entries(CONDITIONS) as Array).map(func(e): return int(e.id))
		state["at"] = 0
		state["asked"] = {}
	var till := Time.get_ticks_msec() + ms
	while int(state.at) < (state.ids as Array).size():
		if Time.get_ticks_msec() > till:
			return false
		var id: int = state.ids[int(state.at)]
		state.at = int(state.at) + 1
		var text: String = st.record_json(id)
		var rec = JSON.parse_string(text) if text != "" else null
		var root = rec.get("ptRootCondition") if rec is Dictionary else null
		if not (root is Array) or (root as Array).is_empty() or not (root[0] is Dictionary):
			continue
		var kinds := {}
		_kinds(root[0], kinds)
		if kinds.keys().all(func(k): return k in CORE or k in QuestConditions.NEVER) or not kinds.keys().any(func(k): return k in QuestConditions.OF_PLAY):
			continue
		state.asked[id] = {"root": root, "quests": kinds.keys().any(func(k): return k in OF_QUESTS)}
	_asked = state.asked
	_read = true
	return true


## The conditions read that hold by `facts` ("unset" is taken for said: the world asks a variable nobody set).
static func held(facts: Dictionary, among = null) -> PackedInt32Array:
	var f := facts.duplicate()
	f["unset"] = true
	var out := PackedInt32Array()
	for id in (among if among != null else _asked):
		if _asked.has(int(id)) and QuestConditions.judge(_asked[int(id)].root, f) == true:
			out.append(int(id))
	return out


## Of `open`, those that still hold as the quests stand now: the phase's layers are asked at once, the rest is judged anew on the worker.
static func still(open: PackedInt32Array, facts: Dictionary) -> PackedInt32Array:
	var ask := Array(open).filter(func(c): return bool((_asked.get(int(c), {}) as Dictionary).get("quests", false)))
	if ask.is_empty():
		return open
	var yes := held(facts, ask)
	return PackedInt32Array(Array(open).filter(func(c): return not (c in ask) or yes.has(int(c))))
