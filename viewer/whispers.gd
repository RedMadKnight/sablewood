extends "res://viewer/quests_beside.gd"
# The whispers, the tasks of the Tree of Whispers (a child of side_play.gd; docs/11_quests.md QD10): taken, done, counted, rewarded.
#
# From the records:
#   GlobalBountyData.arBountyGroups[].arBounties[]   which there are and when one is on (world_states.gd deals the states);
#   QuestDefinition of each: what is to be done (arQuestPhases), where (snoBountySubzone; snoBountyDungeonSubzone: the cellar or
#       dungeon), its place (vecStartLocation), its kind (gbidBountyDefinition: the hash of a name in the table BountyDefinitions);
#   BountyDefinitionEntry.dwBountyPoints   the Grim Favors it is worth (1, 3 or 5), hIconNormal its mark; one of a kind the table does not
#       have: GlobalData.arBountyMetaProgressValues by eBountyTier, the same 1, 3, 5;
#   GlobalData.dwMaxBountyMetaProgressPoints 14   more favors than that are not kept;
#   the quests "Bounty_Meta_Quest*"   where the favors are given: the tree, its crows, each with the talk "Offer Penance" (event 10);
#   the texts "Collect 10 Grim Favors", "When 10 Grim Favors have been obtained": how many it takes. No field has the number.
# HYPOTHESES: a whisper of slaying counts the foes slain in its land; a cellar is done when its foes have fallen (OWC_Cellar_Generic,
#   1063184, ends so); the favors are all given at once.
# OURS (the game's server does it): a whisper on is taken by coming into its land, and is over when others are dealt; a dungeon is done
#   with the fall of its boss; experience and gold for each (rules whispers.*); the tree lets the hero choose among three caches, and what
#   is in one is drawn by items.gd for the part of the body its name tells (the caches' treasure classes, group 52, are not in the files).
# Not done: whispers that wait for what does not happen here: local events (85), world bosses and legions (86), the Helltide's cinders and
#   messages (20, 36), the motes of the harvest (19) and their altar, the ones hunted down (the message BOUNTY_ASSASSINATE_COMPLETE).

const WorldStates = preload("res://viewer/world_states.gd")
const Offers = preload("res://viewer/quest_offers.gd")
const GameText = preload("res://viewer/game_text.gd")
const Gems = preload("res://viewer/gems.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const Pool = preload("res://viewer/pool.gd")
const KEPT := "1"                 # of the list on the disk
const WORDS := 375854             # the string list Bounties
const GIVING := "Bounty_Meta_Quest"
const GIVEN_WORD := "BountyMetaQuestCompleted"      # the message the quest of the tree waits for (594256 phase 11)
const PLACE_DONE := 87
const SUM := 42
const TALK_BEGINS := 10
const RANK_BOSS := 4
const CACHE := "BountyMeta_Cache_"
# OURS, by the caches' texts ("gear with a focus on helms"): which things. Those named "_Upgraded", "_Ancestral" and so on are the same
# ones for higher worlds: not offered.
const CACHES := {"Helms": {"slot": "helm"}, "ChestArmors": {"slot": "chest"}, "Legs": {"slot": "legs"}, "Boots": {"slot": "boots"}, "Gloves": {"slot": "gloves"},
	"Rings": {"slot": "ring1"}, "Amulets": {"slot": "amulet"}, "1HWeapons": {"slot": "main_hand", "two_handed": false}, "2HWeapons": {"slot": "main_hand", "two_handed": true}, "Chaos": {}}

signal favored(now: int)          # the Grim Favors are another number
signal rewarded(cache: int, things: Array)

var info := {}                    # {tasks: {quest: {...}}, asks: [...], caches: {name: item}, metas: [...], most: 14}; read()
var favors := 0
var given := 0                    # how often the tree was given its favors
var own := Ledger.blank()         # the whispers under way: a book of their own
var _task = null
var _offering := false
var _quiet := 0.0
var _slain_in := -1               # the world of a cellar where a foe has fallen
var _told := {}                   # whispers told of since they were dealt


func _ready() -> void:
	SaveGame.attach("whispers", self)
	if not Rules.flag("whispers.play", true):
		return
	var st = Game.storage.beside() if Game.storage != null and Game.storage.has_method("beside") else null
	if st == null:
		if Game.storage != null and Game.storage.has_method("toc_entries") and ClassDB.class_exists("SwStorage") and Game.storage.get_class() == "SwStorage":
			Game.run_soon(self, func(): return Game.kept_as("whispers", KEPT, func(): return read(Game.storage)), func(d): info = d)
		return
	var got := [{}]
	_task = Pool.add(func(): got[0] = Game.kept_as("whispers", KEPT, func(): return read(st)), "the whispers")
	while not Pool.ended(_task):
		await get_tree().process_frame
	Pool.take(_task)
	info = got[0]
	if info.is_empty():
		print("whispers: none read")
		return
	print("whispers: %d read, %d of them can be done here" % [info.tasks.size(), info.tasks.values().filter(func(t): return t.can).size()])



static func _ref(v) -> int:
	return int(v.sno) if v is Dictionary and v.get("sno") != null else -1


## The gbid of a name: what gbidBountyDefinition holds ("Bounty_Type_Culling": 0x386a7d8f).
static func gbid(name: String) -> String:
	var h := 0
	for c in name.to_lower().to_utf8_buffer():
		h = (h * 33 + c) & 0xffffffff
	return "0x%08x" % h


## Everything of them, from a reader of a thread's own.
static func read(st) -> Dictionary:
	var out := {"tasks": {}, "asks": [], "caches": {}, "metas": [], "most": 0}
	var kinds := {}
	var by_tier := {}
	for e in st.toc_entries(20):
		if String(e.name) == "BountyDefinitions":
			var r = JSON.parse_string(st.record_json(int(e.id)))
			for t in (r.get("ptData", []) if r is Dictionary else []):
				for d in t.get("tEntries", []):
					kinds[gbid(String(d.tHeader.szName))] = d
	var ids := {}
	for e in st.toc_entries(WorldStates.GLOBALS):
		if not (String(e.name) in ["bounties", "globals"]):
			continue
		var r = JSON.parse_string(st.record_json(int(e.id)))
		for c in (r.get("ptContent", []) if r is Dictionary else []):
			if not (c is Dictionary):
				continue
			out.most = maxi(out.most, int(c.get("dwMaxBountyMetaProgressPoints", 0)))
			for v in (c.get("arBountyMetaProgressValues") if c.get("arBountyMetaProgressValues") is Array else []):
				by_tier[int(v.get("eTier", -1))] = int(v.get("nMetaProgressValue", 0))
			for g in (c.get("arBountyGroups") if c.get("arBountyGroups") is Array else []):
				for b in g.get("arBounties", []):
					ids[_ref(b.get("snoQuest"))] = true
	var worlds := {}
	for id in ids:
		var q = JSON.parse_string(st.record_json(id)) if id > 0 else null
		if not (q is Dictionary):
			continue
		var d: Dictionary = kinds.get(str(q.get("gbidBountyDefinition")), {})
		var inside := _ref(q.get("snoBountyDungeonSubzone"))
		if inside > 0 and not worlds.has(inside):
			var z = JSON.parse_string(st.record_json(inside))
			worlds[inside] = _ref(z.get("snoPrimaryWorld")) if z is Dictionary else -1
		var at: Array = q.get("vecStartLocation", [0, 0, 0])
		out.tasks[id] = {"land": _ref(q.get("snoBountySubzone")), "inside": String(q.snoBountyDungeonSubzone.get("name", "")) if inside > 0 else "",
			"world": int(worlds.get(inside, -1)), "cellar": int(q.get("eBountyType", 0)) == 7, "at": [float(at[0]), float(at[1]), float(at[2])], "in": _ref(q.get("snoWorldStartLocation")),
			"points": int(d.get("dwBountyPoints", 0)) if not d.is_empty() else int(by_tier.get(int(q.get("eBountyTier", 0)), 1)),
			"icon": int(d.get("hIconNormal", 0)), "can": can_be_done(q)}
	for e in st.toc_entries(WorldStates.QUESTS):
		if String(e.name).begins_with(GIVING):
			out.metas.append(int(e.id))
			var q = JSON.parse_string(st.record_json(int(e.id)))
			for p in (q.get("arQuestPhases", []) if q is Dictionary else []):
				for cs in p.get("arCallbackSets", []):
					for cb in cs.get("arCallbacks", []):
						var a := Offers._ask(cb)
						if int(a.type) == TALK_BEGINS and int(a.talk) > 0 and not out.asks.any(func(o): return o.marker == a.marker and o.actor == a.actor and o.talk == a.talk):
							out.asks.append(a)
	for e in st.toc_entries(73):
		if String(e.name).begins_with(CACHE) and CACHES.has(String(e.name).trim_prefix(CACHE)):
			out.caches[String(e.name).trim_prefix(CACHE)] = int(e.id)
	return out if not out.tasks.is_empty() else {}      # (none: the read failed, game.gd kept_as does not keep that)


## Whether all that leads from a whisper's first phase to its end is something that happens here and can be told.
static func can_be_done(q: Dictionary) -> bool:
	var phases := {}
	for p in q.get("arQuestPhases", []):
		phases[int(p.dwUID)] = p
	var line := [Chains.start_phase(q)]
	var i := 0
	while i < line.size():
		var p: Dictionary = phases.get(line[i], {})
		i += 1
		if int(p.get("dwFlags", 0)) & Chains.ENDS:
			return true
		for cs in p.get("arCallbackSets", []):
			var cbs: Array = cs.get("arCallbacks", [])
			if (cs.get("ptLink", []) as Array).is_empty() or not cbs.all(func(cb): return _happens(cb, q, p)):
				continue
			for l in cs.ptLink:
				if not (int(l.dwDestinationPhaseUID) in line):
					line.append(int(l.dwDestinationPhaseUID))
	return false


static func _happens(cb: Dictionary, q: Dictionary, p: Dictionary) -> bool:
	var type := Side._type(cb)
	if type == SUM:      # (QD4a: it counts the phase's callbacks with the flag 4)
		return p.get("arCallbackSets", []).any(func(cs): return cs.get("arCallbacks", []).any(func(o):
			return int(o.get("dwFlags", 0)) & 4 and Side._type(o) != SUM and _happens(o, q, p)))
	if type == PLACE_DONE and _ref(q.get("snoBountyDungeonSubzone")) <= 0:
		return false
	return type in [0, 89, 32, 74, 50, PLACE_DONE] and Side._filters(cb.get("tScriptMessageMap", {})).all(func(pf): return Side._kind(pf) in Side.JUDGED or Side._kind(pf) == "Subzone")


# ---- which go on ----

func _book() -> Dictionary:
	return own


func task(id: int) -> Dictionary:
	var t = info.get("tasks", {}).get(id)
	return t if t is Dictionary else {}


## The whispers that are on and can be done here.
func on() -> Array:
	return WorldStates.tasks_on().filter(func(q): return bool(task(int(q)).get("can", false)))


func wants() -> Array:
	if info.is_empty() or not Rules.flag("whispers.play", true):
		return []
	return on().filter(func(q):
		var t := task(q)
		return int(t.world) == int(main.world) if int(t.world) > 0 else int(t.land) > 0 and int(t.land) == int(play._land))


func look() -> void:
	if not _ready_to_go() or info.is_empty() or WorldStates.groups.is_empty():
		return
	var all := on()
	for i in range(own.active.size() - 1, -1, -1):      # others were dealt: it is over, done or not
		if not (int(own.active[i].quest) in all):
			print("whispers: %d is over, others are on" % int(own.active[i].quest))
			own.active.remove_at(i)
	for q in _told.keys():
		if not (q in all):
			_told.erase(q)
	var fresh := wants().filter(func(q): return not _told.has(q))
	super()
	if not fresh.is_empty():
		for q in fresh:
			_told[q] = true
		var names := fresh.map(func(q): return _name_of(q)).filter(func(n): return n != "")
		print("whispers: in this land: %s" % [fresh])
		_say(_word("Bounties"), "\n".join(names))
	_tree_spots()


var _names := {}
func _name_of(id: int) -> String:
	if not _names.has(id):
		if Game.storage == null or not Game.storage.has_method("text"):
			return ""
		_names[id] = GameText.plain(String(Game.storage.text(id, "Name")))
	return _names[id]


func _word(label: String, s1 := "") -> String:
	return GameText.plain(String(Game.storage.text(WORDS, label)).replace("{s1}", s1)) if Game.storage != null and Game.storage.has_method("text") else label


func _say(head: String, text: String) -> void:
	if play.get("progress") != null and is_instance_valid(play.progress) and play.progress.get("notice") != null:
		play.progress.notice.say(head, text)


## For the map (ui_world_map.gd): [{quest, at, icon, name, about}] of those on in the world `world`.
func marks(world: int) -> Array:
	var out := []
	for q in on():
		var t := task(q)
		if int(t["in"]) == world:
			out.append({"quest": q, "at": Vector3(t.at[0], t.at[1], t.at[2]), "icon": int(t.icon), "name": _name_of(q) if _names.has(q) or not Game.busy else "", "about": sides[q].header() if sides.has(q) else ""})
	return out


# ---- a cellar or dungeon done ----

func _on_posted(type: int, params: Dictionary) -> void:
	super(type, params)
	if type == TALK_BEGINS and ready_to_give() and (info.asks as Array).any(func(a): return int(a.talk) == int(params.get("conversation", -1))):
		_offering = true
	if type != 89 or info.is_empty():
		return
	for id in sides:
		var t := task(id)
		if int(t.get("world", -1)) > 0 and int(t.world) == int(main.world):
			_slain_in = int(main.world)
			_quiet = 0.0
			if not t.cellar and int(params.get("rarity", 0)) == RANK_BOSS:
				_place_done.call_deferred(String(t.inside), "its boss has fallen")


func _foes_left() -> int:
	var amb = main.hero.get("ambient") if main.hero != null else null
	if amb == null or not is_instance_valid(amb) or main.hero.get("combat") == null:
		return 1      # (not known: it is not over)
	return amb.actors.filter(func(a): return not a.get("dead", false) and is_instance_valid(a.get("node")) and not a.get("with_hero", false) and a.get("player") == null \
			and not (main.hero.combat.monster(int(a.get("actor", -1))) as Dictionary).is_empty() and float(amb.life_of(a)) > 0.0 and not main._beyond_harm(a)).size()


func _cellar(dt: float) -> void:
	if _slain_in <= 0:
		return
	if _slain_in != int(main.world):
		_slain_in = -1
		return
	_quiet = _quiet + dt if _foes_left() == 0 else 0.0
	if _quiet < Rules.num("whispers.cellar_quiet", 3.0):
		return
	_slain_in = -1
	for id in sides.keys():
		var t := task(id)
		if t.get("cellar", false) and int(t.world) == int(main.world):
			_place_done(String(t.inside), "nobody is left")


func _place_done(name: String, why: String) -> void:
	print("whispers: %s is done: %s (OURS)" % [name, why])
	if _ready_to_go():
		main._post(PLACE_DONE, {"zones": [name]})      # (and by it those beside, the whisper among them)


var _looked := 0.0
func _process(dt: float) -> void:
	super(dt)
	_looked += dt
	if _looked < 0.5 or not _ready_to_go():
		return
	_cellar(_looked)
	_looked = 0.0
	if _offering and not main.talking:
		_offering = false
		_offer()


# ---- done, and the tree ----

func _done(s) -> void:
	var id: int = s.quest_id
	_drop(id)
	for i in range(own.active.size() - 1, -1, -1):
		if int(own.active[i].quest) == id:
			own.active.remove_at(i)
	if play.get("states") != null:
		play.states.finish(id)
	var points := maxi(1, int(task(id).get("points", 1)))
	var was := favors
	favors = mini(favors + points, maxi(int(info.get("most", 0)), needed()))
	var n := _hero_numbers()
	var rw := {"experience": int(ceil(float(n[1]) * Rules.num("whispers.reward_xp_share", 0.02) * points)),
		"gold": int(round(Rules.num("whispers.reward_gold_per_level", 10.0) * n[0] * points)), "items": []}
	print("whispers: %d is silenced: %d favors (%d of %d), %d experience and %d gold (OURS)" % [id, points, favors, needed(), rw.experience, rw.gold])
	main._give(rw, n[0])
	_say(_word("Bounty_Complete"), "%s\n%s %d/%d" % [_name_of(id), _word("TurnIn_MetaBar"), favors, needed()])
	finished.emit(id)
	if favors != was:
		favored.emit(favors)
	if kept_by.beside != null:
		kept_by.beside._tell.call_deferred(id)
	moved.emit(id, -1)


func needed() -> int:
	return maxi(1, Rules.whole("whispers.needed", 10))


func ready_to_give() -> bool:
	return not info.is_empty() and favors >= needed() and Rules.flag("whispers.play", true)


## Beside the whispers' own talks: the favors offered at the tree and to its crows.
func talks_with(r, a: Dictionary) -> Array:
	var out := super(r, a)
	if ready_to_give():
		for k in info.asks:
			if kept_by._is_it(r, a, k) and not out.any(func(o): return int(o.conv) == int(k.talk)):
				out.append({"conv": int(k.talk), "marker": String(k.marker), "quest": true})
	return out


func sets_for(lands: Array) -> Array:
	var out := super(lands)
	for k in (info.asks if ready_to_give() else []):
		var of := int(String(k.marker).get_slice(":", 0))
		if of > 0 and not (of in out) and lands.any(func(z): return String(k.set).begins_with(String(z) + " (")):
			out.append(of)
	return out


func _tree_spots() -> void:
	if not ready_to_give() or main.hero == null or not is_instance_valid(main.hero) or not ("talk_spots" in main.hero):
		return
	for k in info.asks:
		if main.markers.has(k.marker) and not (main.markers[k.marker].position in main.hero.talk_spots):
			main.hero.talk_spots.append(main.markers[k.marker].position)


## The caches the tree lets him choose among: [[name in CACHES, item], ...], the same until he has chosen.
func caches_offered() -> Array:
	var names: Array = (info.get("caches", {}) as Dictionary).keys()
	names.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([given, "the tree"])
	var out := []
	while not names.is_empty() and out.size() < maxi(1, Rules.whole("whispers.caches_offered", 3)):
		var n: String = names.pop_at(rng.randi_range(0, names.size() - 1))
		out.append([n, int(info.caches[n])])
	return out


func _offer() -> void:
	var offer := caches_offered()
	if not ready_to_give() or offer.is_empty():
		return
	var talk = play.get("talk")
	if talk == null or not is_instance_valid(talk):
		take_cache(offer[0])
		return
	talk.choose(_word("TurnIn_Title"), offer.map(func(o): return {"text": _name_of(o[1]), "quest": true}), func(i: int): take_cache(offer[i]))


## The favors are given and the cache is his.
func take_cache(cache: Array) -> void:
	if not ready_to_give():
		return
	favors = 0
	given += 1
	favored.emit(favors)
	var n := _hero_numbers()
	main._give({"experience": 0, "gold": int(round(Rules.num("whispers.cache_gold_per_level", 100.0) * n[0])), "items": []}, n[0])
	print("whispers: the favors are given for the %d. time, the cache %s (%d)" % [given, cache[0], int(cache[1])])
	# the quest that leads to the tree hears of it: the message, and the tree's quest as done
	main._post(36, {"string": GIVEN_WORD})
	for m in info.metas:
		if kept_by.beside != null:
			kept_by.beside._tell(int(m))
	moved.emit(int(cache[1]), -1)
	_fill(cache, n[0], hash([given, cache[1]]))


# What is in it (OURS), drawn on the worker as what the slain leave is.
func _fill(cache: Array, level: int, seed: int) -> void:
	var items = main.items
	var bag = main.inventory
	if items == null or bag == null or not items.has_method("drop"):
		rewarded.emit(int(cache[1]), [])
		return
	var want: Dictionary = (CACHES.get(cache[0], {}) as Dictionary).duplicate()
	want["rarity"] = Rules.whole("whispers.cache_rank", 2)
	var many := maxi(1, Rules.whole("whispers.cache_items", 4))
	var of := int(bag.class_sno)
	Game.run_soon(self, func():
			var got := []
			for i in many:
				var thing: Dictionary = items.drop(level, want, of, hash([seed, i]) & 0x7fffffff)
				if not thing.is_empty():
					got.append(thing)
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			var gem: Dictionary = Gems.draw(items, level, rng)
			if not gem.is_empty():
				got.append(gem)
			return got,
		func(got: Array):
			for thing in got:
				if int(bag.add(thing)) == 0:
					continue
				var loot = play.get("loot")
				var ground = loot.get("ground") if loot != null else null
				if ground == null or not is_instance_valid(ground) or not ground.put(thing, -1, main.hero.position):
					print("whispers: no room for %s" % String(thing.get("name", "?")))
			print("whispers: in the cache: %s" % [got.map(func(t): return String(t.get("name", "?")))])
			_say(_name_of(int(cache[1])), "\n".join(got.map(func(t): return String(t.get("name", "")))))
			rewarded.emit(int(cache[1]), got))


# ---- the save ----

func to_save() -> Dictionary:
	return {"favors": favors, "given": given, "book": own.duplicate(true)}


func from_save(d: Dictionary) -> void:
	favors = maxi(0, int(d.get("favors", 0)))
	given = maxi(0, int(d.get("given", 0)))
	own = Ledger.upgrade(d.book if d.get("book") is Dictionary else {})
