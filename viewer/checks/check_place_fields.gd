extends SceneTree
# What the records of places, people and quests say beside what each screen reads for itself: place_facts.gd, npc_dyes.gd,
# the steps a person goes on (clip_sound.gd), the loading pictures, groups of one prefab, the things a quest lists, phases told by another's text.
#   godot --headless --path . --script res://viewer/checks/check_place_fields.gd -- <game folder> <definitions.json>
# Without the arguments only the made-up part runs.

var passed := 0
var failed := 0
var Place
var Dyes
var Kind
var Pictures
var Sound
var Stats
var Side
var Offers
var Journal
var Runner


func ok(yes: bool, what: String) -> void:
	passed += 1 if yes else 0
	failed += 0 if yes else 1
	print("%s %s" % ["ok  " if yes else "FAIL", what])


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var need := ["Place", "place_facts", "Dyes", "npc_dyes", "Kind", "game_kind", "Pictures", "loading_pictures", "Sound", "clip_sound", "Stats", "stats",
		"Side", "side_quests", "Offers", "quest_offers", "Journal", "ui_journal", "Runner", "quest_runner"]
	for i in range(0, need.size(), 2):
		set(need[i], load("res://viewer/%s.gd" % need[i + 1]))
	_made_up()
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		_game(args[0], args[1])
	print("check_place_fields: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _made_up() -> void:
	var square := func(a: float, b: float): return [[a, a], [b, a], [b, b], [a, b]]
	var w: Dictionary = Place.of_record({"nMonsterLevelOverride": 60, "arDRLGFloors": [{"sno": 5}, null, {"sno": 6}], "arRegionBoundaries": [
		{"snoTerritory": {"sno": 11}, "arPoints": square.call(0.0, 100.0)}, {"snoTerritory": {"sno": 12}, "arPoints": square.call(10.0, 20.0)},
		{"snoTerritory": null, "arPoints": square.call(0.0, 9.0)}, {"snoTerritory": {"sno": 13}, "arPoints": [[0, 0]]}]})
	ok(w.level == 60 and w.floors == [5, 6] and w.regions.size() == 2, "a world's level, floors and outlines; what names no territory or has no outline is left out")
	ok(Place.territories(w, Vector2(15, 15)) == [12, 11] and Place.territories(w, Vector2(50, 50)) == [11] and Place.territories(w, Vector2(500, 0)).is_empty(), "the smaller of two lands that lie one in the other comes first")
	ok(Place.of_record(null).level == 0, "a world without a record says nothing")
	Place._worlds[7] = {"level": 0, "floors": [5, 7], "regions": []}
	ok(Place.dungeon_of({5: 50}, 7) == 50 and Place.dungeon_of({5: 50}, 5) == 50 and Place.dungeon_of({5: 50}, 8) == -1, "a lower floor is of its first floor's dungeon")
	Stats.world_level = 60
	ok(Stats.monster_level(12) == 60, "a world that has a level of its own gives it to its monsters")
	Stats.world_level = 0
	ok(Stats.monster_level(12) == 12, "any other leaves them at the hero's")

	var person := {"ptNPCData": [{"snoNPCComponentSet": null, "tGeneratedLooks": [{"arComponents": [1, 1, 1, 0], "tColorSet": {"arEquipmentDyes": [{"sno": 3}, null, {"sno": 4}, null], "nSkinColor": 0}}]}]}
	ok(Dyes.of_look(person, 0) == [3, -1, 4, -1] and Dyes.of_look(person, 1) == [] and Dyes.of_look({}, 0) == [] and Dyes.of_look(null, 0) == [], "a look's dyes, one for each type of part")
	ok(Dyes.of_part([3, -1], 0) == 3 and Dyes.of_part([3, -1], 1) == -1 and Dyes.of_part([], 2) == -1, "a part takes its type's")
	Dyes._shades = [[0.0, 0.08, 0.0, 0.3], [0.0, 0.0, 0.0, 1.0]]
	ok(Dyes.skin_of(null, person, 0) == [0, 0.0, 0.08, 0.0, 0.3], "his shade")
	person.ptNPCData[0].tGeneratedLooks[0].tColorSet.nSkinColor = 1
	ok(Dyes.skin_of(null, person, 0) == [], "the plain one is none")
	ok(Dyes.key(3, [0, 0.0]) == "_d3_s0" and Dyes.key(-1, []) == "", "parts of other colours are kept apart")
	Dyes._shades = null

	var quest := {"arQuestPhases": [{"dwUID": 1, "dwAlternateTextPhaseUID": 2}, {"dwUID": 2, "dwAlternateTextPhaseUID": -1}]}
	ok(Journal.tells(quest, {"Phase2Description": "b"}, 1) == "b" and Journal.tells(quest, {"Phase1Description": "a", "Phase2Description": "b"}, 1) == "a" and Journal.tells(quest, {}, 2) == "", "a phase without a text is told by the one it names")
	Offers.all = {1: {"items": [100, 101]}, 2: {"items": [101]}}
	ok(Offers.items_gone(1, {}) == [100] and Offers.items_gone(1, {2: true}) == [100, 101], "a thing that a quest still to come lists stays in the bag")
	Offers.all = {}
	var run = Runner.new()
	var said := {"eEventType": 12, "arEventFilters": [{"pMessageFilter": [{"snoConversation": {"sno": 5}}]}, {"pMessageFilter": [{"dwValue": 3}]}]}
	ok(run._matches(said, {"conversation": 5, "line": 3}) and not run._matches(said, {"conversation": 5, "line": 2}) and not run._matches(said, {"conversation": 6, "line": 3}), "a phase may wait for one line of a talk")
	var kill := {"eEventType": 0, "arEventFilters": [{"pMessageFilter": [{"snoMonsterFamily": {"sno": 7}, "szArchetype": 8, "eOptionalRarity": -1}]}]}
	ok(run._matches(kill, {"family": 7, "archetype": 8, "rarity": 2}) and not run._matches(kill, {"family": 7, "archetype": 9, "rarity": 2}), "a kill may ask for the kind within the family")
	run.free()
	var scoped: Dictionary = Side.scoped({"arQuestPhases": [{"arCallbackSets": [{"arCallbacks": [{"tScriptMessageMap": {"eEventType": 47, "arEventFilters": [
		{"pMessageFilter": [{"__type": "ScriptEventParamPrefabScopedActorGroup", "gbidPrefabScopedActorGroup": "0x1"}]}]}}]}]}]}, 9)
	var map: Dictionary = scoped.arQuestPhases[0].arCallbackSets[0].arCallbacks[0].tScriptMessageMap
	ok(int(map.eEventType) == 45 and String(map.arEventFilters[0].pMessageFilter[0].gbidActorGroup) == "0x1@9", "a group of one prefab is the one in that prefab's set")
	var groups := {}
	Runner._groups_put_out([{"arPrefabScopedActorGroups": ["0x1"]}], groups, 9)
	ok(groups.has("0x1") and groups.has("0x1@9"), "and its spawner answers to it")


func _game(folder: String, defs: String) -> void:
	var st = ClassDB.instantiate("SwStorage")
	st.open(folder)
	st.load_definitions(defs)
	# worlds
	var levels := {}
	var floors := 0
	var outlined := 0
	for e in st.toc_entries(48):
		var w: Dictionary = Place.of_record(JSON.parse_string(st.record_json(int(e.id))))
		if w.level > 0:
			levels[w.level] = int(levels.get(w.level, 0)) + 1
		floors += 1 if w.floors.size() > 1 else 0
		outlined += 1 if not w.regions.is_empty() else 0
	ok(levels.size() == 4 and levels.keys().all(func(l): return l in [30, 40, 60, 70]), "worlds with a level of their own: %s" % levels)
	ok(floors > 30 and outlined >= 1, "%d worlds are of several floors, %d have the lands' outlines" % [floors, outlined])
	var place: Dictionary = Place.of(st, 69068)
	ok(place.regions.size() > 80 and place.level == 0, "the open world has %d of them, and no level" % place.regions.size())
	var bare := 0
	for r in place.regions:
		bare += 1 if Place.named(st, int(r.territory)).name == "" else 0
	ok(bare < 10, "its lands have names (%d have not)" % bare)
	# the middle of an outline's first triangle lies in it
	var pts: PackedVector2Array = place.regions[0].points
	var tri := Geometry2D.triangulate_polygon(pts)
	var at := (pts[tri[0]] + pts[tri[1]] + pts[tri[2]]) / 3.0
	ok(int(place.regions[0].territory) in Place.territories(place, at), "one who stands in %s is there" % Place.named(st, int(place.regions[0].territory)).name)
	ok(not Place.title(st, [], place, at).is_empty(), "... and where no level area has a name the land's stands")
	var coloured := 0
	for e in st.toc_entries(22):
		if String(e.name).contains("Town") or String(e.name).contains("TWN") or String(e.name).contains("Hell"):
			coloured += 1 if Place.named(st, int(e.id)).color != Color.WHITE else 0
	print("     (%d of the towns' and Hell's names are not white)" % coloured)
	# subzones
	var beside := {}
	Kind.read(st, beside)
	ok(beside.pictures.size() > 20 and beside.pictures.values().all(func(l): return l.all(func(i): return int(i) > 0)), "%d worlds have loading pictures of their own" % beside.pictures.size())
	var some: Array = beside.pictures.values()[0]
	ok(Pictures.pick(st, some) in some and Pictures.pick(st) > 0, "one of them is taken, elsewhere one of the lands'")
	ok(beside.territories.size() > 100, "%d level areas have a land by their subzone" % beside.territories.size())
	# people
	var dyed := 0
	var shaded := 0
	var seen := 0
	var sample := {}
	var shod := {}
	for e in st.toc_entries(1):
		if not String(e.name).begins_with("TWN_") or seen >= 400:
			continue
		var a = JSON.parse_string(st.record_json(int(e.id)))
		if Dyes.of_look(a, 0).is_empty():
			continue
		seen += 1
		var dyes: Array = Dyes.of_look(a, 0)
		dyed += 1 if dyes.any(func(d): return d > 0) else 0
		shaded += 1 if not Dyes.skin_of(st, a, 0).is_empty() else 0
		var t: Array = Sound.shod_tables(st, a, a.ptSoundTableData[0] if not (a.get("ptSoundTableData", []) as Array).is_empty() else {})
		if t[0] > 0:
			shod[String(st.sno_info(t[0]).name)] = true
		if sample.is_empty() and int(dyes[1]) > 0 and not Dyes.skin_of(st, a, 0).is_empty():
			sample = {"id": int(e.id), "name": e.name, "dyes": dyes, "skin": Dyes.skin_of(st, a, 0)}
	ok(dyed > seen / 4 and shaded > seen / 4, "of %d townspeople %d wear dyed clothes, %d have a shade of their own" % [seen, dyed, shaded])
	ok(not shod.is_empty(), "steps by what they wear: %s" % [shod.keys()])
	var changed := {}
	for part in st.npc(int(sample.id), 0).parts:
		var plain: PackedByteArray = Dyes.model(st, int(part.appearance), 2, -1)
		var dye: int = Dyes.of_part(sample.dyes, int(part.type))
		if dye > 0 and Dyes.model(st, int(part.appearance), 2, dye) != plain:
			changed["dye"] = true
		if Dyes.model(st, int(part.appearance), 2, -1, sample.skin) != plain:
			changed["skin"] = true
		if Dyes.model(st, int(part.appearance), 2, -1) != plain:
			changed["left"] = true
	ok(changed.has("dye") and changed.has("skin"), "%s: both show on the model (%s)" % [sample.name, changed.keys()])
	ok(not changed.has("left"), "and are off again for the next")
	# quests
	var listed := 0
	var told := 0
	for e in st.toc_entries(31):
		var s: String = st.record_json(int(e.id))
		if s.contains("gbidPrefabScopedActorGroup"):
			var q: Dictionary = Side.scoped(JSON.parse_string(s), 9)
			listed += 1 if not str(q).contains("gbidPrefabScopedActorGroup") and str(q).contains("@9") else 0
		if told < 1 and RegEx.create_from_string("\"dwAlternateTextPhaseUID\": ?[1-9]").search(s) != null:
			var q = JSON.parse_string(s)
			var texts: Dictionary = st.texts(int(e.id))
			for p in q.arQuestPhases:
				if int(p.get("dwAlternateTextPhaseUID", -1)) > 0 and not texts.has("Phase%dDescription" % int(p.dwUID)) and Journal.tells(q, texts, int(p.dwUID)) != "":
					told += 1
	ok(listed > 250, "%d quests ask for groups of one prefab, all of them by their set" % listed)
	ok(told > 0, "a phase is told by another's text")
