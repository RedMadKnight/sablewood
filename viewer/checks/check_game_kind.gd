extends "res://viewer/checks/check_quest_events.gd"
## Check of game_kind.gd: where the game is a private and where a public one, over the whole campaign, and what that shows and shuts.
##   godot --headless --path . --script res://viewer/checks/check_game_kind.gd -- <the game's folder> <definitions.json>
## "--table" among them prints each land whose layers ask, with what it is before, during and after the quests that play there.
const Chains = preload("res://viewer/quest_chains.gd")
var Kind
var Rules
var st
var play          # prologue.gd, out of the tree: its own _land_now and _progress are asked
var names := {}   # subzone -> name


func _run() -> void:
	await process_frame
	Kind = load("res://viewer/game_kind.gd")
	Rules = load("res://viewer/rules.gd")
	Conditions = load("res://viewer/quest_conditions.gd")
	for r in ["quests.public_game", "quests.strongholds_won"]:
		Rules.for_now(r, true)
	var parts := [_made_up, _borders]
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		st = ClassDB.instantiate("SwStorage")
		st.open(args[0])
		st.load_definitions(args[1])
		root.get_node("Game").storage = st
		play = load("res://viewer/prologue.gd").new()
		parts.append_array([_campaign, _told, _kichuk])
	for part in parts:
		await part.call()
	ok(ended == parts.size(), "all parts ran to their end (%d of %d)" % [ended, parts.size()])
	print("game kind: %d passed, %d failed" % [passed, failed])
	if play != null:
		play.free()
	quit(1 if failed > 0 else 0)


# Two acts after a prologue, either first, and a stronghold.
func _made_up() -> void:
	var c := func(type: int, steps: Array, after: Array, zone: int, shuts: Array, frees: Array) -> Dictionary:
		return {"type": type, "steps": steps, "after": after, "zone": zone, "shuts": shuts, "frees": frees, "name": ""}
	Chains._chains = {1: c.call(1, [10], [], 100, [100, 200, 300, 400], [100]), 2: c.call(1, [20, 21], [1], 200, [400], [200, 400]),
		3: c.call(1, [30], [1], 300, [400], [300, 400]), 4: c.call(1, [50], [2, 3], 200, [], []), 9: c.call(2, [90], [], 900, [], [900])}
	Chains._before = {}
	ok(not Kind.public(100, [], 10) and Kind.public(100, [10], 20), "a land is private until the chain is done that lets it go")
	ok(not Kind.public(200, [10, 20], 21) and Kind.public(200, [10, 20, 21], 30), "half a chain does not let it go")
	ok(not Kind.public(400, [10, 20, 21], 30) and not Kind.public(400, [10, 30], 20) and Kind.public(400, [10, 20, 21, 30], -1), "a land two acts hold waits for both")
	ok(not Kind.public(200, [10, 20, 21, 30], 50) and Kind.public(200, [10, 20, 21, 30, 50]), "a chain that plays there later has it private for itself")
	ok(not Kind.public(555, [10, 20, 21, 30, 50]) and not Kind.public(-1, [10]), "a land no chain names stays private")
	ok(Kind.public(900, []), "a stronghold counts as won")
	Rules.for_now("quests.strongholds_won", false)
	ok(not Kind.public(900, []) and Kind.public(900, Kind.strongholds_of([90.0, 10])), "without that rule once its quest is done")
	Rules.for_now("quests.strongholds_won", true)
	Rules.for_now("quests.public_game", false)
	ok(not Kind.public(100, [10], 20), "the rule switched off: private everywhere")
	Rules.for_now("quests.public_game", true)
	for public in [false, true]:
		var f := {"progress": {"public": true} if public else {}}
		ok(Conditions.judge([leaf("PublicGame")], f) == public and Conditions.judge([leaf("PrivateGame")], f) == not public
			and Conditions.judge([leaf("PublicGame", {}, 1)], f) == not public, "the conditions judged by the script: %s" % ("public" if public else "private"))
	Kind.zones = {Kind.ALWAYS: [100]}
	ok(not Kind.public(100, [10], 20), "one that is always private is so after its chain too")
	Kind.zones = {}
	Chains._chains = {}
	Chains._before = {}
	ended += 1


func _borders() -> void:
	Kind.zones = {Kind.ALWAYS: [], 1: [100], 2: [100, 200], 3: [200], 4: [200, 300]}
	var at := -1
	var went := []
	for areas in [[1], [2], [], [2], [3], [2], [4], [2], [1]]:
		at = Kind.zone_of(areas, at)
		went.append(at)
	ok(went == [100, 100, 100, 100, 200, 200, 200, 200, 100], "at a border he is where he came from: %s" % [went])
	ok(Kind.zone_of([77], 200) == 200, "in a land it makes no difference for nothing turns")
	ok(Kind.zone_of([], -1, 300) == 300 and Kind.zone_of([2], -1, 200) == 200, "before he stands: where his quest starts")
	ok(Kind.zone_of([2], -1, -1, func(z): return z == 100) == 200, "put down at a border: in the land that is private")
	ended += 1


func _need(c: int, kinds: Dictionary) -> Array:
	if c <= 0:
		return []
	if not kinds.has(c):
		var t: String = st.record_json(c)
		kinds[c] = [t.contains("\"PrivateGameSubcondition\""), t.contains("\"PublicGameSubcondition\"")]
	return kinds[c]


# The campaign from end to end, its acts in several orders: what the quest under way names stands while it is played.
func _campaign() -> void:
	var chains: Dictionary = Chains.read(st)
	Kind.zones = Kind.read(st)
	var layers := {}      # subzone -> [[set, its condition, asks for a private game, for a public one]]
	var kinds := {}
	var lists := {}       # set -> [subzone]
	for e in st.toc_entries(Kind.SUBZONES):
		names[int(e.id)] = String(e.name)
		var z = JSON.parse_string(st.record_json(int(e.id)))
		for w in (z.get("arWorldMarkerSets") if z is Dictionary and z.get("arWorldMarkerSets") is Array else []):
			var ms: int = Chains._sno(w.get("snoMarkerSet"))
			if ms <= 0:
				continue
			var r = JSON.parse_string(st.record_json(ms))
			var c: int = Chains._sno(r.get("snoCampaignEnableCondition")) if r is Dictionary else -1
			var need := _need(c, kinds)
			if need.is_empty() or not need[0] and not need[1]:
				continue
			layers.get_or_add(int(e.id), []).append([ms, c, need[0], need[1]])
			lists.get_or_add(ms, []).append(int(e.id))
	var camp := chains.keys().filter(func(c): return int(chains[c].type) == Chains.CAMPAIGN and not (chains[c].steps as Array).is_empty())
	var asked := {}       # quest -> the layers it names
	var every := []
	for c in camp:
		for q in chains[c].steps:
			every.append(int(q))
			var t: String = st.record_json(int(q))
			asked[int(q)] = lists.keys().filter(func(ms): return t.contains("\"sno\":%d," % ms) or t.contains("\"sno\": %d," % ms))
	ok(Kind.zones.keys().filter(func(a): return a > 0).all(func(a): return Kind.zones[a].all(func(z): return layers.has(z) or chains.values().any(func(c): return z == c.zone or z in c.frees or z in c.shuts) or z in Kind.zones[Kind.ALWAYS])),
		"only lands it makes a difference for are told (%d areas)" % Kind.zones.size())
	ok(layers.keys().all(func(z): return Kind.zones.values().any(func(v): return v is Array and z in v) or JSON.parse_string(st.record_json(z)).get("arLevelAreas", []).is_empty()), "and all of them are")
	ok(asked.values().any(func(a): return not a.is_empty()), "the quests name layers that ask (%d do)" % asked.values().filter(func(a): return not a.is_empty()).size())
	var own := []
	var lost := []
	var looked := 0
	var seen := {}        # subzone -> {"before": {}, "while": {}, "after": {}}
	for turn in 6:
		var rnd := RandomNumberGenerator.new()
		rnd.seed = turn
		var done := []
		while true:
			var is_over := func(c) -> bool: return not chains.has(c) or (chains[c].steps as Array).all(func(q): return q in done)
			var open := camp.filter(func(c): return not is_over.call(c) and (chains[c].after as Array).all(is_over))
			if open.is_empty():
				break
			var c: int = open[rnd.randi() % open.size()]
			var q: int = (chains[c].steps as Array).filter(func(s): return not (s in done))[0]
			if Kind.public(int(chains[c].zone), done, q):
				own.append(names.get(int(chains[c].zone)))
			for ms in asked[q]:
				for z in lists[ms]:
					var l: Array = (layers[z] as Array).filter(func(x): return x[0] == ms)[0]
					looked += 1
					if l[2] and not l[3] and Kind.public(z, done, q):
						lost.append([q, z, ms])
			if turn == 0:
				for z in layers:
					var here: bool = z == int(chains[c].zone) or asked[q].any(func(ms): return z in lists[ms])
					var s: Dictionary = seen.get_or_add(z, {"before": {}, "while": {}, "after": {}, "met": false, "since": {}})
					var p := "public" if Kind.public(z, done, q) else "private"
					if here:
						s["while"][p] = true
						s.since = {}
						s.met = true
					else:
						(s.since if s.met else s.before)[p] = true
			done.append(q)
		if turn == 0:
			for z in seen:
				seen[z].after = ["public" if Kind.public(z, done) else "private"]
	ok(own.is_empty(), "no chain is played in a land that is public already: %s" % [own.slice(0, 4)])
	ok(lost.is_empty() and looked > 100, "no quest loses a layer of a private game (%d looked at): %s" % [looked, lost.slice(0, 4)])
	var let := {}
	for c in chains:
		for z in chains[c].frees:
			let[z] = true
	var left: Array = let.keys().filter(func(z): return not Kind.public(z, every) and not (z in Kind.zones[Kind.ALWAYS]))
	ok(not Kind.zones[Kind.ALWAYS].is_empty() and Kind.zones[Kind.ALWAYS].all(func(z): return not Kind.public(z, every)), "those always private are not (%d)" % Kind.zones[Kind.ALWAYS].size())
	ok(let.size() > 50 and left.is_empty(), "the campaign done, each of the %d lands a chain lets go is public: %s" % [let.size(), left.map(func(z): return names.get(z))])
	var by_name: Array = layers.keys()
	by_name.sort_custom(func(a, b): return names[a] < names[b])
	print("  lands whose layers ask: %d, no chain lets go of %s" % [by_name.size(), by_name.filter(func(z): return not let.has(z)).map(func(z): return names[z])])
	if "--table" in OS.get_cmdline_user_args():
		for z in by_name:
			var s: Dictionary = seen[z]
			print("  %-32s before %s | while %s | after them %s | at the end %s" % [names[z], s.before.keys(), s["while"].keys(), s.since.keys(), s.after])
	ended += 1


# The quests before `q` in the campaign's order.
func _before(q: int) -> Array:
	var done := []
	var at := 447639
	var chains: Dictionary = Chains.read(st)
	for c in chains:
		if (chains[c].after as Array).is_empty() and int(chains[c].type) == Chains.CAMPAIGN and not (chains[c].steps as Array).is_empty():
			at = int(chains[c].steps[0])
	while at > 0 and at != q:
		done.append(at)
		at = Chains.next(chains, done, at)
	return done


# What prologue.gd tells the core: of both conditions by its own progress, now and asked ahead.
func _told() -> void:
	const PRIVATE := 520300
	const PUBLIC := 516117
	play.quest = 1478625
	play.done_quests = _before(1478625)
	ok(play.done_quests.size() > 100, "%d quests come before the epilogue" % play.done_quests.size())
	var zone: int = names.keys().filter(func(z): return names[z] == "Step_Basin")[0]
	var area: int = Kind.zones.keys().filter(func(a): return a > 0 and Kind.zones[a] == [zone])[0]
	for public in [true, false]:
		if public:
			ok(play._land_now(69068, [area]) and not play._land_now(69068, [area]), "the game turns as he comes into the land, and once")
		else:
			ok(play._land_now(1, []), "another world: private again")
		var d: Dictionary = play._progress(0)
		st.set_quest_progress(d)
		var ahead: Dictionary = st.conditions_with(PackedInt32Array([PRIVATE, PUBLIC]), d)
		ok(st.condition_holds(PUBLIC) == public and st.condition_holds(PRIVATE) == not public and ahead[PUBLIC] == public and ahead[PRIVATE] == not public,
			"the core holds the game for a %s one, asked ahead too" % ("public" if public else "private"))
	ended += 1


# Kichuk's layers as the hero finds them, and the road through it.
func _kichuk() -> void:
	const FROM := Vector3(39, 511, 33)
	const TO := Vector3(-92, 467, 40)
	var Gates = load("res://viewer/world_gates.gd")
	var Way = load("res://viewer/hero_way.gd")
	var maps := {}
	for e in st.toc_entries(44):
		if String(e.name).begins_with("mmap_"):
			maps[String(e.name).trim_prefix("mmap_")] = int(e.id)
	var near: Array = st.world_layout(69068).get("chunks", []).filter(func(c): return Rect2(c.position.x, c.position.y, 96, 96).grow(30).intersects(Rect2(FROM.x, FROM.y, 0, 0).expand(Vector2(TO.x, TO.y))))
	for c in near:
		var im: Dictionary = st.texture_image(int(maps.get(String(st.sno_info(int(c.scene)).get("name", "")), -1)), 0)
		if im.is_empty():
			continue
		var m := PackedByteArray()
		m.resize(im.width * im.height)
		for i in m.size():
			m[i] = im.rgba[i * 4]
		c.merge({"mask": m, "mask_w": im.width, "mask_h": im.height, "mask_size": 96.0, "mask_size_y": 96.0, "mask_open": 77})
	Gates.join_masks(near, 4.0)
	var zone: int = names.keys().filter(func(z): return names[z] == "Naha_CMP_Kichuk")[0]
	var town: int = Kind.zones.keys().filter(func(a): return a > 0 and Kind.zones[a] == [zone])[0]
	var z = JSON.parse_string(st.record_json(zone))
	var sets: Array = z.arWorldMarkerSets.map(func(w): return Chains._sno(w.snoMarkerSet))
	# (the last one: the rule is off, and its quest has been played to its end)
	var steps: Array = Chains._chains.values().filter(func(c): return int(c.type) == Kind.STRONGHOLD and int(c.zone) == zone)[0].steps
	for how in ["shut until then", "open by the rule", "shut again", "open once its quest is done"]:
		var won: bool = how.begins_with("open")
		Rules.for_now("quests.strongholds_won", how == "open by the rule")
		play.done_quests = _before(1478625) + (steps if how.ends_with("done") else [])
		play._land_now(69068, [town])
		st.set_quest_progress(play._progress(0))
		if how == "shut until then":
			st.nav_build(near, PackedInt32Array(sets))
		else:
			ok(st.nav_stale(), "the walk grid is told that it is out of date")
			st.nav_build(near, PackedInt32Array(sets))
		var a = st.nav_floor(FROM, 6)
		var b = st.nav_floor(TO, 8)
		ok(a != null and b != null, "both ends stand on a floor")
		if a == null or b == null:
			continue
		var w: Dictionary = Way.search(st, a, b, 0.0, true, 400000)
		ok(bool(w.reached) == won, "the road through Kichuk is %s with all its layers (%d steps)" % [how, w.path.size()])
	ended += 1
