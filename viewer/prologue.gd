# S9 G1-G3 (docs/00, docs/10 M17): the campaign from its first scene. The quest record gives the
# start (world, marker, position) and the first phase's objective (a marker to reach); the start
# marker's set names the subzone, whose world layers place the quest's people and props. The scene
# viewer shows the world round both points (game view, the hero in play), the world layers on top.
#
# The player steers the hero from the start, as in the game (the objective shows where to go).
# With --auto the hero walks every phase's target by itself (for checks).
#
#   --quest=<QuestDefinition>  (default: 449536, QST_Frac_Prologue_Taiga_00)
#   --actor=<ActorDefinition>  the hero (default: the scene viewer's, barbarianM)
#   --bot                      a bot plays the quests on foot, one after another (quest_bot.gd), with DevTools' godmode
#   --bot-mortal               ... unless this is given, to try the fights themselves
#   --auto                     the hero walks every phase's target by itself (for checks)
#   --female                   the hero's lines in their female form
#   --igc=<EffectGroupDefinition>  an in-game cutscene played before the quest (igc_player.gd, 10 M18);
#                              default for the first quest: the game's opening IGC_POP_Main, 0 for none
#   --igc-shot=<s>,<png>       for checks: a picture of the window at that cutscene time, then quit
#   --igc-axis=-x|x|y|z|-z  for checks: the camera hardpoint's forward axis (default x, its Z up: measured, 10 M18)
#   --shot=<png> --play-time=<s>  for checks: a picture after that long in play (the scene viewer's)
extends Control

signal world_shown   # the world stands and the opening begins (the menu lifts its loading screen)

const FIRST_QUEST := 449536
const InventoryLook = preload("res://viewer/inventory_look.gd")
const AreaSoundRead = preload("res://viewer/area_sound.gd")   # its static read of a sound's file
const HeroRise = preload("res://viewer/hero_rise.gd")   # the hero rises and draws his weapons after a cutscene
const Chains = preload("res://viewer/quest_chains.gd")   # which quest follows which (G9)
const GameKind = preload("res://viewer/game_kind.gd")     # a private or a public game
# The game's opening cutscene (the rider in the snow, the narrator): IGC_POP_Main. It ends at the
# locator pop_origin, which is the first quest's start. Playing it before that quest is ours: the
# files do not say what starts it (10 M18).
const OPENING_IGC := 1039727
const EVENT_REACH_MARKER := 52   # quest callback event: the player reaches a marker (10 M17)
const ROUTE_REACH := 50.0        # ours: metres of world loaded to each side of the way start - objective (at 70 the prologue took 9 chunks and four minutes to load; at 50, 4 chunks)
const MARGIN := 70.0             # metres of world loaded round the start and the objective
# Subzone layers left out: an expansion's variant of the area, a portal event, a vista test
# (our choice: the base campaign's layers only).
const SKIP_LAYERS := ["X1_", "Uber", "VistaTest"]
const ClassWays = preload("res://viewer/class_ways.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const QuestRunner = preload("res://viewer/quest_runner.gd")
const TriggerShape = preload("res://viewer/trigger_shape.gd")   # how far a trigger reaches
const IgcPlayer = preload("res://viewer/igc_player.gd")
const Weather = preload("res://viewer/weather.gd")
const StatsScript = preload("res://viewer/stats.gd")
const Hud = preload("res://viewer/hud.gd")
const TalkUi = preload("res://viewer/talk_ui.gd")
const SignPanel = preload("res://viewer/sign_panel.gd")
const Population = preload("res://viewer/population.gd")
var population = null            # population.gd: the monsters of the open world and the dungeons
var sign_panel = null            # sign_panel.gd: the text of a sign the hero reads
var talk = null                  # talk_ui.gd, or null: lines fall back to the plain subtitle
const UiDialog = preload("res://viewer/ui_dialog.gd")
const LOADING_DIALOG := 394611   # LoadingScreen_Default: its tip over our picture (as in menu.gd)
const LOADING_HIDDEN := ["Loading_StaticImageContainer", "Vignette", "Actor_HoradricSymbol", "Loading_Progress"]
var hud = null                   # the game's objective tracker and minimap (hud.gd); the label when it fails
# The hero's things (items.gd, inventory.gd), their screen (ui_inventory.gd: its own keys open and
# close it), the persons of service (vendors.gd) and their screen (ui_vendor.gd).
const ItemsScript = preload("res://viewer/items.gd")
const Paragon = preload("res://viewer/paragon.gd")
const InventoryScript = preload("res://viewer/inventory.gd")
const UiInventory = preload("res://viewer/ui_inventory.gd")
const Vendors = preload("res://viewer/vendors.gd")
const Rules = preload("res://viewer/rules.gd")
const UiVendor = preload("res://viewer/ui_vendor.gd")
const UiStash = preload("res://viewer/ui_stash.gd")
const ItemSound = preload("res://viewer/item_sound.gd")
var items = null
var inventory = null
var bag = null
var _hero_numbers := Callable()   # counts the hero's numbers anew (level, things worn, paragon nodes)
var fight_look := ""             # --fight-look=<folder>[,<monster>]: checks/fight_look.gd
var fight_low_life := 1.0        # --hero-life=<n>: the life that run leaves the hero after his first kill
var loot = null   # loot.gd: what kills leave
var ground = null # ground_loot.gd: what of it lies on the ground
var skill_tip = null   # ui_skill_tip.gd: a skill's tooltip, in the tree and on the bar
var skills = null   # skills.gd: the skills learned and the bar, the save part "skills"
var vendors = null
var shop = null
var progress = null   # player_progress.gd
var mercenaries = null   # mercenary_play.gd
var _vendors_ready := false      # the shops' reading ahead is done (vendors.warm, vendors.prime)
var _shops_wanted := false       # a person of service came near once: that reading may begin
var _crafters_wanted := false    # a craftsman came near once: his part (recipes, panels) may be read too
var _crafters_ready := false
var _shops_near := false         # one is near now (_look_for_service)
var _shops_look := 0.0           # s until the next look
var _shops_from := 0             # for the log: when the reading began (ms)
var shop_open := ""              # --shop-open=<actor sno>[:<service kind>]: for pictures, that person's window opened at the start, wherever the hero is
var _shop_open_asked := false
var _shop_open_wait := 60        # frames of play before it opens
var service_check := false       # --service-check: for checks, the persons of service used as a player would once the quest is done; then the run quits
var talk_shots := ""             # --talk-shots=<folder>: for checks, pictures of the talks with people during the quest and once it is done (checks/talk_pictures.gd); the chain goes on after them
var dress_check := ""            # --dress-check=<png prefix>[,<s before>[,<s between>]]: for checks, armour put on the hero in play and taken off, with pictures (inventory_look.gd check_in_play)
var shop_shot := ""              # --shop-shot=<png>: for checks, the shop of the nearest vendor once the quest is done; then the run quits
const WeatherSky = preload("res://viewer/weather_sky.gd")
const WEATHER_EVERY := 20.0      # ours: seconds between readings of the level area's weather at the time of day

var quest := FIRST_QUEST
var actor := -1
var status: Label
var objective: Label
var view = null                  # the scene viewer (scenes.tscn)
var plan := {}                   # what the quest record gave
var auto := false
var bot = null                   # quest_bot.gd, with --bot
var female := false
var runner = null
const Talks = preload("res://viewer/talks.gd")
var talks = null   # the persons' own talks, read once
var subtitle: Label
var igc := -1
var igc_axis := "x"
var igc_player = null
var igc_plan := ""             # --igc-plan=<json>: for checks, pictures at several times and variants (igc_player.gd)
var igc_shot := ""             # --igc-shot=<s>,<png>: for checks, a picture at that cutscene time
var done_quests := []          # G9: quests of the chain finished in this run (state 3 for conditions)
var area_mid := Vector3.ZERO     # the loaded world's centre and radius (scene space)
var area_r := 0.0
var stage: Control = null      # the IGC's stage world (10 M18)
# The game in play is kept on disk (save_game.gd; nothing is kept when the run has no save in play:
# a check started with --quest). This scene gives the "campaign" part (to_save, at the file's end)
# and hands the others' objects over as they are made.
const SaveGame = preload("res://viewer/save_game.gd")
const Loot = preload("res://viewer/loot.gd")
const GroundLoot = preload("res://viewer/ground_loot.gd")
const SkillsScript = preload("res://viewer/skills.gd")
const SkillTip = preload("res://viewer/ui_skill_tip.gd")
var played_igcs := []          # the cutscenes played (effect group SNOs): a continued game does not play them again
var world_from := Vector3.INF  # the part of the world that stands: round the way between these two
var world_layers := []   # the marker sets of the world that stands
var world_to := Vector3.INF
var _resume := {}              # the saved "campaign" part, until the world is built from it
var _left := false             # the game was saved at the window's closing


func _ready() -> void:
	Gates.keep_by(Game)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	status = Label.new()
	status.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	status.text = "Wczytywanie..."
	add_child(status)
	for a in OS.get_cmdline_user_args() + Game.extra_args:
		if a.begins_with("--quest="):
			quest = int(a.trim_prefix("--quest="))
		elif a.begins_with("--actor="):
			actor = int(a.trim_prefix("--actor="))
		elif a == "--auto":
			auto = true
		elif a == "--female":
			female = true
		elif a == "--bot" or a.begins_with("--bot-"):
			# for checks: a player that goes through the quests by himself (quest_bot.gd)
			if bot == null:
				bot = load("res://viewer/quest_bot.gd").new()
				bot.play = self
				add_child(bot)
			if a.begins_with("--bot-shots="):
				bot.shots = a.trim_prefix("--bot-shots=")
			elif a.begins_with("--bot-points="):
				bot.points = a.trim_prefix("--bot-points=")
			elif a.begins_with("--bot-speed="):
				Engine.time_scale = clampf(float(a.trim_prefix("--bot-speed=")), 0.1, 4.0)
			elif a.begins_with("--bot-films="):
				bot.films = float(a.trim_prefix("--bot-films="))
			elif a == "--bot-mortal":
				bot.mortal = true
			elif a.begins_with("--bot-takes="):
				bot.takes = Array(a.trim_prefix("--bot-takes=").split(",", false)).map(func(q): return int(q))
			elif a.begins_with("--bot-quests="):
				bot.leave_after = int(a.trim_prefix("--bot-quests="))
		elif a.begins_with("--igc="):
			igc = int(a.trim_prefix("--igc="))
		elif a.begins_with("--igc-plan="):
			igc_plan = a.trim_prefix("--igc-plan=")
		elif a.begins_with("--igc-shot="):
			igc_shot = a.trim_prefix("--igc-shot=")
		elif a == "--walk-view":
			_walk_view_asked = true
		elif a.begins_with("--shots-every="):
			# for checks: a picture of the window every N seconds into a folder (shot_0000.png, ...)
			var v := a.trim_prefix("--shots-every=").split(",", true, 1)
			if v.size() == 2:
				_shots_every(float(v[0]), v[1])
		elif a.begins_with("--shop-open="):
			shop_open = a.trim_prefix("--shop-open=")
			_shop_open_asked = true
		elif a == "--service-check":
			service_check = true
		elif a.begins_with("--fight-look="):
			# for checks: a fight to look at, with pictures (checks/fight_look.gd)
			fight_look = a.trim_prefix("--fight-look=")
		elif a.begins_with("--hero-life="):
			fight_low_life = float(a.trim_prefix("--hero-life="))
		elif a.begins_with("--shop-shot="):
			shop_shot = a.trim_prefix("--shop-shot=")
		elif a.begins_with("--dress-check="):
			dress_check = a.trim_prefix("--dress-check=")
		elif a.begins_with("--talk-shots="):
			talk_shots = a.trim_prefix("--talk-shots=")
		elif a.begins_with("--igc-axis="):
			igc_axis = a.trim_prefix("--igc-axis=")
		elif a.begins_with("--dungeon-seed="):
			dungeon_seed = int(a.trim_prefix("--dungeon-seed="))
		elif a.begins_with("--quit-after="):
			# for checks: the frames that took too long so far (Game.watch_stalls), then quit
			var quit_s := float(a.trim_prefix("--quit-after="))
			var quit_state := {"asked": false, "left": false}
			get_tree().create_timer(quit_s).timeout.connect(func():
				quit_state.asked = true
				Game.watch_stalls(false)
				Game.orphans_report()
				get_tree().quit())
			# A run that does not end by itself holds the one Godot slot of every other check: a guard
			# on its own thread (wall clock, so a stalled main thread or a hanging exit cannot stop it)
			# says which of the two it was and ends the process.
			var grace := Rules.num("checks.quit_guard_seconds", 30.0)
			var guard := Thread.new()
			var tree := get_tree()
			guard.start(func():
				# (the tree timer counts game time, which falls behind the wall clock in stalls: the guard asks for the quit
				# itself, on the main thread, before it falls back to ending the process)
				# (slept in short steps: the thread ends as soon as the scene has left, so the engine
				# never tears down while it still sleeps)
				var until := Time.get_ticks_msec() + int((quit_s + 3.0) * 1000.0)
				while Time.get_ticks_msec() < until:
					if quit_state.left:
						return
					OS.delay_msec(100)
				if not quit_state.asked:
					print("quit guard: the quit timer did not fire; quit asked by the guard")
					quit_state.asked = true
					tree.call_deferred("quit")
				until = Time.get_ticks_msec() + int(maxf(grace - 3.0, 1.0) * 1000.0)
				while Time.get_ticks_msec() < until:
					if quit_state.left:
						return
					OS.delay_msec(100)
				print("quit guard: the run did not end %d s after --quit-after (%s); process ended" % [
					int(grace), "quit was asked, the exit hung" if quit_state.asked else "the quit timer never fired"])
				OS.kill(OS.get_process_id()))
			tree_exiting.connect(func():
				quit_state.left = true
				guard.wait_to_finish())
	_t_ready = Time.get_ticks_msec()
	if Game.native_missing():
		status.text = "The native module is not built: run setup.ps1 (or build native/ with CMake)."
		return
	# --save-dir=<folder>: for checks without the menu, a game saved there is continued, else begun
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save-dir="):
			SaveGame.dir = a.trim_prefix("--save-dir=")
			var have: Array = SaveGame.slots()
			var slot: String = String(have[0]) if not have.is_empty() else SaveGame.create({"actor": actor})
			print("prologue: save check: %s %s, parts %s" % ["continues" if not have.is_empty() else "begins", slot, str(SaveGame.load(slot).get("parts", {}).keys())])
	SaveGame.attach("world_states", states)
	SaveGame.attach("campaign", self)   # a continued game: its quest, the quests done, the cutscenes played
	Game.opened.connect(_on_opened)
	if Game.is_open:
		_on_opened(true, "")
	elif Game.game_dir != "":
		Game.open(Game.game_dir)
	else:
		status.text = "No game folder (--game= or SW_GAME_DIR)."


var _t_ready := 0
func _on_opened(ok: bool, message: String) -> void:
	if not ok:
		status.text = message
		return
	print("prologue: the game's files opened, %d ms since the scene began, %.1f s since the program did" % [Time.get_ticks_msec() - _t_ready, Time.get_ticks_msec() / 1000.0])
	if not Game.has_definitions:
		status.text = "The prologue needs the definitions table (--defs= or SW_DEFS)."
		return
	_show_loading(true)   # the game's loading picture over the plain status while the world builds
	# with the plan, on the worker: the records the character's panel is built from (ui_inventory.gd)
	var sheets_mark := "%s|%s" % [Game.cache_dir().get_file(), Game.locale]   # the game's build and the texts' language
	var sheets_noted: String = Game.cache_dir().path_join("ui_sheets_used.json")   # asked here: the worker does not touch the tree
	# the hero's actor when it is known already (scenes.gd sets view.play_actor in its own job):
	# with it the items module also reads his class's starting things ahead (0: the lists alone)
	# saved in another world of a fixed layout than the quest's own: the plan as it stands there
	var saved_in := int(_resume.get("world", -1)) if int(_resume.get("quest", -1)) == int(quest) else -1
	var ahead_actor: int = int(view.play_actor) if view != null and int(view.play_actor) > 0 else actor
	var work := func():
		var at := [Time.get_ticks_usec()]
		var told := []
		var step := func(what: String):
			told.append("%s %d" % [what, (Time.get_ticks_usec() - at[0]) / 1000])
			at[0] = Time.get_ticks_usec()
		UiInventory.read_records(Game.storage)
		step.call("the character panel's records")
		UiDialog.read_ahead(Game.storage, [Hud.TRACKER, Hud.MINIMAP, Hud.ACTIONBAR, UiInventory.DIALOG, TalkUi.PANEL, UiVendor.DIALOG], {Hud.ACTIONBAR: [Hud.ACTIONBAR_LAYOUT]}, sheets_noted, sheets_mark, [Hud.KEY_NAMES, UiInventory.NO_TITLE[0]])
		step.call("dialogs")
		ItemsScript.read_ahead(Game.storage, InventoryScript.class_of_actor(Game.storage, ahead_actor) if ahead_actor > 0 else 0)
		step.call("things")
		var read = _read_plan(quest, saved_in)
		step.call("the quest")
		# the level area's name: its first text read is 0.25 s of the HUD's step (the storage
		# keeps the record's texts once read)
		if read is Dictionary and int(read.get("level_area", -1)) > 0:
			Game.storage.text(int(read.level_area), "Name")
		step.call("the area's name")
		if read is Dictionary and not read.has("error"):
			_weather_learn(int(read.get("level_area", -1)), int(read.get("world", -1)), int(read.quest))
		step.call("the weather")
		print("prologue: read before the world, ms: %s" % ", ".join(told))
		return read
	var waited := Time.get_ticks_msec()
	var for_whom: String = Game._job_from
	while not Game.run(work, _start):
		await get_tree().process_frame   # as soon as the worker is free (looked at each 0.5 s, some of it was lost)
	if Time.get_ticks_msec() - waited > 30:
		print("prologue: waited %d ms for the worker's job of %s" % [Time.get_ticks_msec() - waited, for_whom])


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") else -1


static func _marker_sets_in(v, out: Array = []) -> Array:
	if v is Dictionary:
		if v.has("snoMarkerSet") and _sno(v.snoMarkerSet) > 0 and not (_sno(v.snoMarkerSet) in out):
			out.append(_sno(v.snoMarkerSet))
		for x in v.values():
			_marker_sets_in(x, out)
	elif v is Array:
		for x in v:
			_marker_sets_in(x, out)
	return out


# Worker: the marker sets quest `id` names and those of the next quests of its chain (rule quests.layers_ahead).
static func _named_sets(id: int) -> Array:
	var out := []
	for q in _quests_ahead(id):
		var rec = JSON.parse_string(Game.storage.record_json(int(q)))
		_marker_sets_in(rec, out)
		var more: Dictionary = Game.kept_as("awaited_layers_%d" % int(q), "1", func(): return {"sets": Gates.layers_awaited(Game.storage, [rec])})
		for ms in more.sets:
			if not (ms in out):
				out.append(ms)
	return out


# Marker sets of no layer ("<subzone> (<layer>)") that callbacks name in another world than `world` and none in it: a dungeon's,
# put down there (Gates.place_sets). A callback that names no world (2560394 phase 255: Lorath at the marks of the morlu's
# dungeon 2404968, beside the hero's, which names it) says nothing of it. As a layer of this world they lay at their own numbers, near 0, 0, and led the hero of
# 574680, phase 44, out of the palace.
static func _sets_elsewhere(q: Dictionary, world: int) -> Array:
	var here := {}
	for ph in q.get("arQuestPhases", []):
		for cs in ph.get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var w := _sno(cb.get("snoWorld"))
				if w <= 0:
					continue
				var sets := []
				_marker_sets_in(cb, sets)
				for ms in sets:
					here[ms] = bool(here.get(ms, false)) or w == world
	return here.keys().filter(func(ms): return not here[ms] and not String(Game.storage.sno_info(ms).get("name", "")).contains(" ("))


# Worker: the quest and the next ones of its chain.
static func _quests_ahead(id: int) -> Array:
	var ids := [id]
	var chains := Chains.read(Game.storage)
	for c in chains:
		var i: int = (chains[c].steps as Array).find(id)
		if i >= 0:
			ids.append_array((chains[c].steps as Array).slice(i + 1, i + 1 + Rules.whole("quests.layers_ahead", 6)))
			break
	return ids


# Worker: the ways between worlds (Gates.global_ways), worked out once for a build of the game: 2.7 s.
static func _ways_known() -> Dictionary:
	return Game.kept_as("global_ways", "1", func(): return Gates.global_ways(Game.storage))


# Worker: the quest's start and first objective, and the subzone's world layers. `in_world`: the plan as it stands in
# another world of a fixed layout the quest has led to (593914: the Sightless Eye), come to through the entrance `entrance`.
static var _groups_of_quest := {}      # quest -> {group: [marker sets]}

# The subzones' layers of world `world` that hold an actor group quest `q` waits for in it, where none of `have` does.
static func _group_layers(q: Dictionary, world: int, have: PackedInt32Array) -> Array:
	var out := []
	if world <= 0 or not Rules.flag("quests.group_layers", true) or not Game.storage.has_method("layers_naming"):
		return out
	var id := hash(q.get("arQuestPhases", []))
	if not _groups_of_quest.has(id):
		var ask := {}
		for ph in q.get("arQuestPhases", []):
			for cs in ph.get("arCallbackSets", []):
				for cb in cs.get("arCallbacks", []):
					for f in cb.get("tScriptMessageMap", {}).get("arEventFilters", []):
						for pf in f.get("pMessageFilter", []):
							if pf is Dictionary and pf.get("gbidActorGroup") is String:
								ask[String(pf.gbidActorGroup).hex_to_int()] = maxi(_sno(cb.get("snoWorld")), int(ask.get(String(pf.gbidActorGroup).hex_to_int(), -1)))
		var found: Dictionary = Game.storage.layers_naming(PackedInt64Array(ask.keys())) if not ask.is_empty() else {}
		var of := {}
		for g in found:
			of[g] = [ask.get(int(g), -1), Array(found[g])]
		_groups_of_quest[id] = of
	for g in _groups_of_quest[id]:
		var its: Array = _groups_of_quest[id][g]
		if int(its[0]) > 0 and int(its[0]) != world or (its[1] as Array).any(func(ms): return ms in have):
			continue
		for ms in its[1]:
			var name := String(Game.storage.sno_info(int(ms)).get("name", ""))
			if not (int(ms) in out) and not SKIP_LAYERS.any(func(s): return name.contains(s)) and _zone_world(name.substr(0, maxi(name.find(" ("), 0))) == world:
				out.append(int(ms))
	return out


static var _zone_worlds := {}      # a subzone's name -> the world it lies in first
static func _zone_world(zone: String) -> int:
	if _zone_worlds.is_empty():
		for x in Game.storage.toc_entries(80):
			_zone_worlds[String(x.name)] = -int(x.id)
	var w := int(_zone_worlds.get(zone, 0))
	if w < 0:
		var z = JSON.parse_string(Game.storage.record_json(-w))
		w = maxi(0, _sno(z.get("snoPrimaryWorld"))) if z is Dictionary else 0
		_zone_worlds[zone] = w
	return w


static func _read_plan(id: int, in_world := -1, entrance := 0) -> Dictionary:
	if GameKind.zones.is_empty():
		var both: Dictionary = Game.kept_as("subzones_of_areas", "3", func():
			var beside := {}
			return {"zones": GameKind.read(Game.storage, beside), "places": beside})
		GameKind.places = both.places
		GameKind.zones = both.zones
	var q = JSON.parse_string(Game.storage.record_json(id))
	if not (q is Dictionary) or q.get("__type", "") != "QuestDefinition":
		return {"error": "SNO %d is not a quest (%s)" % [id, Game.storage.get_error()]}
	var p := {"quest": id, "record": q, "world": _sno(q.get("snoWorldStartLocation")), "level_area": _sno(q.get("snoLevelArea"))}
	var v: Array = q.get("vecStartLocation", [0, 0, 0])
	var h: Dictionary = q.get("tMarkerHandleStartLocation", {})
	# (one that names no world is played in the one it was taken in: 1082338, Kyovashad). None of the 384 side quests names a start:
	# begun without having been taken (from the browser) it is at the place its makers tried it from, snoWorldDevStartLocation,
	# vecDevStartLocation, tMarkerHandleDevStartLocation: by the one it is taken of (HYPOTHESIS)
	var tried := _sno(q.get("snoWorldDevStartLocation"))
	if int(p.world) <= 0:
		p.world = in_world if in_world > 0 else tried
		if tried > 0 and int(p.world) == tried and q.get("vecDevStartLocation") is Array:
			v = q.vecDevStartLocation
			if _sno(h.get("snoMarkerSet")) <= 0 and q.get("tMarkerHandleDevStartLocation") is Dictionary:
				h = q.tMarkerHandleDevStartLocation
	p.start = Vector3(v[0], v[1], v[2])
	p.start_set = _sno(h.get("snoMarkerSet"))
	p.start_id = int(h.get("nID", -1))
	var ahead := Gates.worlds_ahead(q, p.world)
	var ways := _ways_known() if int(p.world) > 0 and not ahead.is_empty() else {}
	var home := int(p.world)
	var to := {}
	if in_world in ahead and not (Game.storage.world_layout(in_world).get("chunks", []) as Array).is_empty():
		to = Gates.arrival(ways, home, in_world, entrance, func(c): return Game.storage.condition_holds(c))
	var away := not to.is_empty()
	# the first phase's first "reach a marker" callback: its marker handle
	p.goal_set = -1
	p.goal_id = -1
	var phases: Array = q.get("arQuestPhases", [])
	if not phases.is_empty():
		p.phase = Chains.start_phase(q)
		var opens: Dictionary = phases.filter(func(ph): return int(ph.get("dwUID", -2)) == p.phase)[0]
		for cs in opens.get("arCallbackSets", []):
			for cb in cs.get("arCallbacks", []):
				var mm: Dictionary = cb.get("tScriptMessageMap", {})
				if int(mm.get("eEventType", -1)) != EVENT_REACH_MARKER or p.goal_set > 0:
					continue
				for f in mm.get("arEventFilters", []):
					for pf in f.get("pMessageFilter", []):
						if pf is Dictionary and pf.has("tMarkerHandle"):
							p.goal_set = _sno(pf.tMarkerHandle.get("snoMarkerSet"))
							p.goal_id = int(pf.tMarkerHandle.get("nID", -1))
	# the subzone: the start marker set is named "<subzone> (<layer>)"
	var set_name := ""
	var e: Dictionary = Game.storage.sno_info(p.start_set)
	set_name = String(e.get("name", ""))
	var zone_name := set_name.substr(0, set_name.find(" (")) if set_name.find(" (") > 0 else set_name
	p.subzone = -1
	for x in Game.storage.toc_entries(80):
		if String(x.name) == zone_name:
			p.subzone = int(x.id)
			break
	var zones := [p.subzone] if p.subzone > 0 else []
	if away:
		p.world = in_world
		p.goal_set = -1
		p.goal_id = -1
		p.start = to.position
		p.level_area = int(to.level_area)
		# the subzones of that world (WorldDefinition.snoSubzoneDefault, ptSceneChunks[].tSceneSpec.arSubzones)
		var there = JSON.parse_string(Game.storage.record_json(in_world))
		var its := [_sno(there.get("snoSubzoneDefault"))] if there is Dictionary else []
		for sd in (there.get("ptServerData", []) if there is Dictionary else []):
			for c in sd.get("ptSceneChunks", []):
				for s in (c.tSceneSpec.get("arSubzones", []) if c is Dictionary and c.get("tSceneSpec") is Dictionary else []):
					its.append(_sno(s.get("snoSubzone")))
		for x in its:
			if x > 0 and not (x in zones):
				zones.append(x)
	var layers := PackedInt32Array()
	var names := []
	var listed := {}            # the sets the subzones list for this world
	var other_worlds := {}      # sets the subzones list for other worlds only: not put down in this one
	for zone in zones:
		var z = JSON.parse_string(Game.storage.record_json(zone))
		if z is Dictionary:
			for w in z.get("arWorldMarkerSets", []):
				if _sno(w.get("snoWorld")) != p.world:
					other_worlds[_sno(w.get("snoMarkerSet"))] = true
					continue
				var nm := String(w.snoMarkerSet.get("name", "")) if w.get("snoMarkerSet") is Dictionary else ""
				if SKIP_LAYERS.any(func(s): return nm.contains(s)):
					continue
				layers.append(_sno(w.get("snoMarkerSet")))
				names.append(nm)
				listed[_sno(w.get("snoMarkerSet"))] = true
	# and every marker set the quest itself names (its people's layers, e.g. "(Frac_Prologue_Village_A)",
	# are not among the subzone's)
	var elsewhere := _sets_elsewhere(q, p.world)
	# (and the sets that hold its ways into other worlds, which no subzone lists)
	for ms in _marker_sets_in(q) + Gates.way_sets(ways, q, p.world):
		if ms in elsewhere or other_worlds.has(ms):
			continue
		# (a scene's own layer comes with its scene; put down here too it lay at the scene's own numbers, near 0, 0)
		if not (ms in layers) and Gates.tile_scenes(Game.storage, [ms]).is_empty():
			layers.append(ms)
			names.append(String(Game.storage.sno_info(ms).get("name", "")))
	# and those of this world's subzones that hold a group its phases wait for, though no subzone lists them: the spawners of
	# the demons at Caldeum's gate, 0x737d564f, stand in 736023, "Kehj_Caldeum (Prava_Intro)" (quest 590023, phase 30)
	for ms in _group_layers(q, p.world, layers):
		if not other_worlds.has(ms):
			layers.append(ms)
			names.append(String(Game.storage.sno_info(ms).get("name", "")))
	# and those the chain's next quests name in this subzone (the chapel's door, quest 652901): the next quest goes on in
	# the loaded world, so they stand in it already, hidden by their own condition (snoCampaignEnableCondition) until
	# then; one without a condition is left to its quest. OURS (rule quests.layers_ahead): how many quests ahead.
	var chains := Chains.read(Game.storage)
	for c in chains:
		var i: int = (chains[c].steps as Array).find(id)
		if i < 0:
			continue
		for nq in (chains[c].steps as Array).slice(i + 1, i + 1 + Rules.whole("quests.layers_ahead", 6)):
			for ms in _marker_sets_in(JSON.parse_string(Game.storage.record_json(int(nq)))):
				var nm := String(Game.storage.sno_info(ms).get("name", ""))
				if ms in layers or other_worlds.has(ms) or not nm.begins_with(zone_name + " ("):
					continue
				var lr = JSON.parse_string(Game.storage.record_json(ms))
				if lr is Dictionary and _sno(lr.get("snoCampaignEnableCondition")) > 0:
					layers.append(ms)
					names.append(nm)
		break
	# A set the quest names that another of these holds as a prefab stands there, turned and moved by its marker: put down by
	# itself too it lay at its own numbers, near 0, 0 (847855, the holdout by the cairns that 547619 holds: half its ghosts
	# came out 2 km away, and the quest's mark led there).
	# Their markers are told to the quest from where they stand.
	var held_read: Dictionary = Game.kept_as("held_sets_%d" % id, "2:%s:%s" % [str(layers).md5_text(), str(p.world)], func():
		var known := {}
		var all_held := {}
		var marks := {}
		for ms in layers:
			var its: Array = Gates.held_sets(Game.storage, ms, known)
			for one in its:
				all_held[one] = true
			var named := its.filter(func(one): return one in layers and not listed.has(one))
			if named.is_empty():
				continue
			var d := Gates.blank()
			Gates.collect(Game.storage, ms, Transform3D.IDENTITY, d)
			for k in d.markers:
				if int(String(k).get_slice(":", 0)) in named and not marks.has(k):
					marks[k] = d.markers[k]
		return {"held": all_held.keys(), "marks": marks})
	var held: Array = held_read.held
	for i in range(layers.size() - 1, -1, -1):
		if layers[i] in held and not listed.has(layers[i]):
			print("prologue: set %d %s stands in another as a prefab: not put down by itself" % [layers[i], names[i]])
			layers.remove_at(i)
			names.remove_at(i)
	p["held_sets"] = held.filter(func(one): return not listed.has(one))
	p.layers = layers
	# every layer marker by "set:id" (quests name markers so)
	var mk := {}
	var all: Dictionary = Game.storage.marker_sets_layout(layers)
	if "--diag-world" in OS.get_cmdline_user_args():
		var acts: PackedInt32Array = all.get("instance_actors", PackedInt32Array())
		var apps: PackedInt32Array = all.get("instances", PackedInt32Array())
		var conds: PackedInt32Array = all.get("instance_conditions", PackedInt32Array())
		var xf: PackedFloat32Array = all.get("transforms", PackedFloat32Array())
		var seen := {}
		for i in apps.size():
			var pos := Vector3(xf[i * 10], xf[i * 10 + 1], xf[i * 10 + 2])
			if Vector2(pos.x - p.start.x, pos.y - p.start.y).length() > 120.0:
				continue
			var nm := String(Game.storage.sno_info(apps[i]).get("name", ""))
			var an := String(Game.storage.sno_info(acts[i]).get("name", "")) if i < acts.size() and acts[i] > 0 else ""
			var c := conds[i] if i < conds.size() else 0
			if an == "" and c <= 0:
				continue
			print("diag: inst %s actor %s cond %d holds %s at %s" % [nm, an, c, str(Game.storage.condition_holds(c)) if c > 0 else "-", pos])
		for m in all.get("markers", []):
			var pos: Vector3 = m.position
			if Vector2(pos.x - p.start.x, pos.y - p.start.y).length() > 120.0:
				continue
			var nm := String(Game.storage.sno_info(int(m.sno)).get("name", ""))
			var key := "%s:%d:%d" % [nm, int(m.group), int(m.type)]
			seen[key] = int(seen.get(key, 0)) + 1
		for ms in layers:
			var lr = JSON.parse_string(Game.storage.record_json(ms))
			var lc := _sno(lr.get("snoCampaignEnableCondition")) if lr is Dictionary else -1
			print("diag: layer %d %s condition %d %s" % [ms, String(Game.storage.sno_info(ms).get("name", "")), lc,
				"holds " + str(Game.storage.condition_holds(lc)) if lc > 0 else "none"])
		for k in seen:
			print("diag: marker %s x%d" % [k, seen[k]])
	for m in all.get("markers", []):
		var key := "%d:%d" % [int(m.layer), int(m.id)]
		if not mk.has(key):
			mk[key] = TriggerShape.put({"position": m.position, "sno": int(m.sno), "name": String(Game.storage.sno_info(int(m.sno)).get("name", ""))},
				TriggerShape.of_layout(m), m.rotation)
	mk.merge(held_read.marks)
	mk.merge(Gates.scene_markers(Game.storage, int(p.world), q))
	p.markers = mk
	p["needs"] = _quest_needs(q, mk, PackedInt32Array(layers))
	# the conditions of its callbacks, and those that hide the ones it waits for (quest_conditions.gd)
	QuestConditions.read(Game.storage, q)
	p.hiding = QuestConditions.hiding(Game.storage, q, mk)
	# the quest's texts (its string list, in the chosen language): name, objective, description
	p.texts = Game.storage.texts(id)
	p.layer_names = names
	# the objective's position: its marker in its set
	p.goal = Vector3.INF
	if p.goal_set > 0:
		var gl: Dictionary = Game.storage.marker_sets_layout(PackedInt32Array([p.goal_set]))
		for m in gl.get("markers", []):
			if int(m.id) == p.goal_id:
				p.goal = m.position
				p.goal_name = String(Game.storage.sno_info(int(m.sno)).get("name", ""))
				break
	p["inner_ends"] = Gates.inner_ends(_ways_known(), int(p.world)) if int(p.world) > 0 else {}
	return p


func _start(p: Dictionary) -> void:
	plan = p
	print("prologue: the quest's plan read, %d ms since the scene began" % (Time.get_ticks_msec() - _t_ready))
	if p.has("error"):
		status.text = p.error
		return
	# a continued game saved in a world of tiles (a dungeon): that world again, built from its seed
	if _resume_tiles(p):
		return
	# a continued game: the part of the world that stood when it was saved, the hero where he was
	var place := _saved_place(p)
	if not _place_next.is_empty():   # back from a world of tiles: where the hero left this one
		place = _place_next
		_place_next = {}
	# a game begun at a quest whose first phase names no marker to reach (it waits for a world
	# entered, a kill, a talk): the world round the quest's own start (vecStartLocation)
	if p.goal == Vector3.INF and place.is_empty() and int(p.world) > 0 and (p.record as Dictionary).has("vecStartLocation") and p.start != Vector3.ZERO:
		p.goal = p.start
		p["goal_name"] = "the quest's start"
	if p.goal == Vector3.INF and place.is_empty():
		status.text = "Quest %d: no objective marker found (set %d, id %d)" % [quest, p.goal_set, p.goal_id]
		return
	# the world that stood may be an earlier quest's (this one went on in it): its layers too
	var with_saved := PackedInt32Array(p.layers)
	for x in (place.get("layers", []) as Array):
		if not (int(x) in with_saved) and not (int(x) in p.get("held_sets", [])):
			with_saved.append(int(x))
	p.layers = with_saved
	var ws: Vector3 = place.get("from", p.start)
	var wg: Vector3 = place.get("to", p.goal)
	var at: Vector3 = place.get("at", p.start)
	world_from = ws
	world_to = wg
	world_layers = Array(p.layers)
	var mid: Vector3 = (ws + wg) * 0.5
	var r: float = Vector2(ws.x - wg.x, ws.y - wg.y).length() * 0.5 + MARGIN
	area_mid = mid
	area_r = r
	print("prologue: quest %d, world %d, start %s (set %d id %d), objective %s (set %d id %d, %s), subzone %d, %d layers" % [
		quest, p.world, p.start, p.start_set, p.start_id, p.goal, p.goal_set, p.goal_id, p.get("goal_name", "?"), p.subzone, p.layers.size()])
	# the world within ROUTE_REACH of the way from the start to the objective (scenes.gd _load_world)
	var args := PackedStringArray(["--world=%d" % p.world, "--around=%f,%f" % [mid.x, mid.y], "--radius=%f" % ROUTE_REACH,
		"--route=%f,%f,%f,%f" % [ws.x, ws.y, wg.x, wg.y],
		"--play=%f,%f,%f" % [at.x, at.y, at.z], "--layers=" + ",".join(Array(p.layers).map(func(x): return str(x))),
		"--game-view", "--no-effects", "--level-area=%d" % int(p.get("level_area", -1))])
	if actor > 0:
		args.append("--actor=%d" % actor)
	# G8: markers' visibility conditions see the game's start: only this quest, in progress at its
	# first phase (Lorath at the gates, the monk after the barn, herbs for later tutorials stay hidden)
	_land = -1
	_land_now(int(p.world), [int(p.get("level_area", -1))], int(p.get("subzone", -1)))
	Game.storage.set_quest_progress(_progress(int(p.get("phase", -1))))
	if "--diag-world" in OS.get_cmdline_user_args():
		for ms in p.layers:
			var lr = JSON.parse_string(Game.storage.record_json(ms))
			var lc := _sno(lr.get("snoCampaignEnableCondition")) if lr is Dictionary else -1
			print("diag: at the start layer %s %s" % [String(Game.storage.sno_info(ms).get("name", "")), "on" if Game.storage.condition_holds(lc) else "off"])
	Game.extra_args = args
	view = load("res://viewer/scenes.tscn").instantiate()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	var needs: Dictionary = p.get("needs", {})
	view.quest_actors = needs.get("actors", {})
	view.quest_places = needs.get("places", [])
	add_child(view)
	move_child(status, -1)
	view.world_shown.connect(_opening, CONNECT_ONE_SHOT)


# Worker: whom the quest needs to stand at the world's start (scenes.gd _later_actors), in all its phases: the actors its
# record names (its followers too), the places of the markers it names, and those of the markers of the actor groups its
# callbacks name (ptServerData's arActorGroups, or a spawner's), read in the layers that hold such a group.
const ACTOR_GROUP := 1
static func _quest_needs(q: Dictionary, marks: Dictionary, layers: PackedInt32Array) -> Dictionary:
	var out := {"actors": {}, "places": [], "groups": 0}
	_named_in(q, marks, out)
	var in_set := {}       # set -> the groups looked for in it
	var of: Dictionary = _groups_of_quest.get(hash(q.get("arQuestPhases", [])), {})
	for g in of:
		for ms in of[g][1]:
			if int(ms) in layers:
				in_set.get_or_add(int(ms), []).append(int(g))
	for ms in in_set:
		var rec = JSON.parse_string(Game.storage.record_json(ms))
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			var its := {}
			_groups_in(m, its)
			var place = marks.get("%d:%d" % [ms, int(m.get("nID", -1))], {}).get("position")
			if place is Vector3 and its.keys().any(func(g): return g is String and (g as String).is_valid_hex_number(true) and (g as String).hex_to_int() in in_set[ms]):
				out.places.append(Vector2(place.x, place.y))
				out.groups += 1
	return out


static func _groups_in(v, into: Dictionary) -> void:
	if v is Dictionary:
		for g in (v.get("arActorGroups") if v.get("arActorGroups") is Array else []):
			into[str(g)] = true
		for x in v.values():
			_groups_in(x, into)
	elif v is Array:
		for x in v:
			_groups_in(x, into)


static func _named_in(v, marks: Dictionary, out: Dictionary) -> void:
	if v is Dictionary:
		if v.get("snoMarkerSet") is Dictionary and v.has("nID"):
			var place = marks.get("%d:%d" % [_sno(v.snoMarkerSet), int(v.nID)], {}).get("position")
			if place is Vector3:
				out.places.append(Vector2(place.x, place.y))
		if _sno(v.get("snoActor")) > 0:
			out.actors[_sno(v.snoActor)] = true
		if int(v.get("group", -1)) == ACTOR_GROUP and _sno(v) > 0:   # a name with its kind (arSnonameTokens)
			out.actors[_sno(v)] = true
		for x in v.values():
			_named_in(x, marks, out)
	elif v is Array:
		for x in v:
			_named_in(x, marks, out)


# For checks: a line of the log a step of the building after "the world stands" (_opening,
# _setup_things), with the step's time.
var _step_at := 0
func _step(what: String) -> void:
	print("prologue: build step: %s %d ms" % [what, Time.get_ticks_msec() - _step_at])
	_step_at = Time.get_ticks_msec()


# Who goes with the hero in any phase of the quest is read under the loading picture: asked for when the world was shown, he
# waited behind the panels' and the pictures' reading, and Yorin came 21 s after the hero, who stood at the gate by then.
func _followers_ahead() -> void:
	if not Rules.flag("followers.on", true) or quest <= 0:
		return
	while Game.busy:
		Game.wanted = true
		await Game.first_turn      # (taken at once: a frame later another job had it, and the picture stayed 17 to 30 s)
	if view == null or not is_instance_valid(view):
		return
	var q = JSON.parse_string(Game.storage.record_json(quest))
	var who := {}
	for f in (q.arFollowers if q is Dictionary and q.get("arFollowers") is Array else []):
		if f is Dictionary and _sno(f.get("snoActor")) > 0:
			who[_sno(f.snoActor)] = true
	if not who.is_empty():
		await view.warm_now(who.keys())


# The scripted opening and the quest: its phases in order (quest_runner.gd), the objective at the
# top left, conversations as subtitles at the bottom.
func _opening() -> void:
	print("prologue: the world stands, %d ms since the scene began, %.1f s since the program did" % [Time.get_ticks_msec() - _t_ready, Time.get_ticks_msec() / 1000.0])
	Game.watch_stalls(true)
	status.visible = false
	var stood := Time.get_ticks_msec()
	_step_at = stood
	var hero = view.hero
	if hero == null:
		_show_loading(false)
		world_shown.emit()
		status.text = "No floor at the start: the hero is not placed."
		status.visible = true
		return
	if population == null or not is_instance_valid(population):
		population = Population.new()
		add_child(population)
		population.zone_entered.connect(_zone_layers)
		SaveGame.attach("population", population)   # its groups that were killed
	population.tiles = func(): return tiles.get("chunks", [])
	population.begin(view, func(): return runner.areas_now if runner != null and is_instance_valid(runner) else [],
		func(): return view.hero == null or not bool(view.hero.get("controlled")))
	var hr: float = view.ambient.body_radius(Game.storage, int(view.play_actor)) if view.ambient != null else -1.0
	if hr > 0.0:
		hero.radius = hr   # the hero actor's own body (barbarianM: 0.38 m)
		hero.coll = view.ambient.body_flags(Game.storage, int(view.play_actor))
	SaveGame.attach("body", hero)   # level, life, facing (the place was the world's start, above)
	if view.ambient != null:
		view.ambient.save_world = int(plan.get("world", -1))
		SaveGame.attach("objects", view.ambient)   # doors opened, actors felled
	_devices_begin()
	_step("hero's body and save parts")
	objective = _label(20)
	objective.position = Vector2(24, 24)
	var hud_from := Time.get_ticks_msec()
	hud = Hud.new()
	add_child(hud)
	if hud.setup(view):
		var hud_set := Time.get_ticks_msec()
		objective.visible = false
		_titled = []
		hud.set_area(_area_name())
		var hud_area := Time.get_ticks_msec()
		hud.save_world = int(plan.get("world", -1))
		# the late sheets of pictures give way to the sounds waiting to be read (hud.gd _read_later)
		hud.sounds_waiting = func() -> bool:
			var cs = view.get("clip_sound") if view != null and is_instance_valid(view) else null
			return cs != null and is_instance_valid(cs) and cs.has_method("warming") and bool(cs.warming())
		SaveGame.attach("map", hud)   # the minimap's uncovered area
		print("prologue: the hud's step: setup %d ms, the area's name %d ms, the map from the save %d ms" % [hud_set - hud_from, hud_area - hud_set, Time.get_ticks_msec() - hud_area])
	else:
		hud.queue_free()
		hud = null
	_step("hud")
	subtitle = _label(22)
	# its own layer over a cutscene's (5: its fades and black bars), so a line stays readable
	var sub_layer := CanvasLayer.new()
	sub_layer.layer = 6
	add_child(sub_layer)
	subtitle.reparent(sub_layer)
	subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	subtitle.position.y -= 90
	# a long line is broken, not wider than the picture
	subtitle.grow_vertical = Control.GROW_DIRECTION_BEGIN
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size.x = get_viewport().get_visible_rect().size.x * 0.8
	# the game's ways of showing a line (talk_ui.gd); the plain subtitle stays for cutscenes
	# a world loaded anew: the former world's talk screen goes (it stood under the new one, its
	# log's lines under the new log's), and its log goes on in the new one
	var log_before := []
	if talk != null and is_instance_valid(talk):
		log_before = talk.log_texts()
		talk.queue_free()
	talk = null
	if hud != null:
		talk = TalkUi.new()
		sub_layer.add_child(talk)
		if not talk.setup(view, hud.ui):
			talk.queue_free()
			talk = null
		else:
			talk.restore_log(log_before)
	_step("talk screen")
	_setup_things()
	# the tutorials and what else is kept of the player's progress (player_progress.gd)
	progress = load("res://viewer/player_progress.gd").new()
	add_child(progress)
	progress.setup(self)
	if mercenaries == null or not is_instance_valid(mercenaries):
		mercenaries = load("res://viewer/mercenary_play.gd").new()
		add_child(mercenaries)
		mercenaries.setup(self)
	# The loading picture stays over the bar's, the talks' and the panels' building (seconds in one
	# frame) and goes two frames after it: a frame that follows a long one is told the whole of
	# that time, and the menu's fade of its own loading screen (world_shown) would be over in it.
	_step("the rest of the things' setup")
	var built := Time.get_ticks_msec()
	await get_tree().process_frame
	await _weather_stands()
	if view == null or not is_instance_valid(view) or view.hero == null or not is_instance_valid(view.hero):
		return
	_step("the weather")
	await _followers_ahead()      # (not earlier: the screens of the world before are gone only now)
	await get_tree().process_frame
	if view == null or not is_instance_valid(view) or view.hero == null or not is_instance_valid(view.hero):
		return
	_step("those who go with the hero")
	# The quest first: it says whether a cutscene comes before the play (_igc_pending). Then the
	# loading picture stays until the cutscene's first frame (_start_igc takes it down): the world
	# with the hero standing in it was seen for seconds before the cutscene that wakes him.
	var ts := Time.get_ticks_usec()   # the steps that make the play's first frame long are told from here on
	_run_quest(true)
	ts = Game.slow("prologue: the quest begun", ts)
	_loading_held = _igc_pending   # (started from the menu the picture is the menu's: it fades on world_shown, told later too)
	if _loading_held:
		# told now: the menu's own loading screen fades on it, unseen under this picture (told at
		# the cutscene's start, it faded over the cutscene's first second)
		world_shown.emit()
		print("prologue: the loading picture stays for the cutscene (%d ms of building after the world stood)" % (built - stood))
	else:
		_show_loading(false)   # the world stands and its screens are built; the picture goes
		world_shown.emit()
		if hud != null:
			hud.loading_gone()   # the late sheets of pictures are read in the background from now (hud.gd)
		Game.drop_old_models()
		print("prologue: the loading picture goes %d ms after the world stood (%d ms of building, the frame before it %d ms), %.1f s since the program began: the hero may go" % [Time.get_ticks_msec() - stood, built - stood, int(get_process_delta_time() * 1000.0), Time.get_ticks_msec() / 1000.0])
	get_tree().process_frame.connect(func(): print("prologue: the world's first frame took %d ms" % int(get_process_delta_time() * 1000.0)), CONNECT_ONE_SHOT)
	ts = Game.slow("prologue: the loading picture let go", ts)
	_weather_tick()
	Game.slow("prologue: the weather", ts)
	if fight_look != "":
		var look = load("res://viewer/checks/fight_look.gd").new()
		var fl := fight_look.split(",", false)
		look.folder = fl[0]
		look.monster_sno = int(fl[1]) if fl.size() > 1 else -1
		look.low_life = fight_low_life
		look.view = view
		add_child(look)
	_autosave.call_deferred("entering a world")


# The hero's bag with his class's starting things (inventory.fill_starting: items.starting_items)
# and the screens over the play: the character panel and the shop. The class is the one the
# hero's actor belongs to (Inventory.class_of_actor).
func _setup_things() -> void:
	var hero = view.hero
	var ui = hud.ui if hud != null else null
	items = ItemsScript.new(Game.storage, ui)
	items.warm_up()   # its one-off reads under the loading screen, not at the first thing shown
	_step("items")
	var class_sno: int = InventoryScript.class_of_actor(Game.storage, int(view.play_actor))
	inventory = InventoryScript.new(Game.storage, items, class_sno, int(hero.level))
	inventory.hero_id = SaveGame.current   # the hero's slot in the save
	if SaveGame.current != "":
		inventory.purse()   # asked for before the bag is read: the currencies are the account's, not the bag's
	if not SaveGame.attach("bag", inventory):   # a continued game's things, else a new hero's
		inventory.fill_starting(0)
	SaveGame.attach_account("purse", inventory.purse())   # ours: one purse for all the account's heroes
	# The hero's body follows what he wears (inventory_look.gd: the armour's parts, the weapon in
	# the hand): now, and at every change. The character panel copies that body (bag.set_model).
	var dress := func(_slot := "", _thing := {}):
		if view.hero != null and view.hero.get("model") != null:
			InventoryLook.follow(Game.storage, int(view.play_actor), inventory, view.hero.model, Game.run, func():   # read on the one worker
				if view == null or not is_instance_valid(view) or view.hero == null:      # (he has left the world meanwhile)
					return
				view.take_in_hand(view.hero.model.get_meta("in_hands", [0, 0]))
				if bag != null and bag.is_open():
					bag.set_model(view.hero.model))
	inventory.slot_changed.connect(dress)
	dress.call()
	# The hero's numbers the things show: the level (inventory.gd: what may be worn) and the
	# weapon's damage in the items' texts ("Owner.Weapon_Damage_Min_Total", "..._Delta_Total":
	# items.gd `owner`), now and at every level gained (combat.gd `levelled`). Ours: that damage
	# is stats.gd weapon_damage, our stand-in, spread by the game's flDefaultDamageVariance.
	# The skills learned (skills.gd: the nodes bought and the bar): the class's tree is read on
	# the worker when it is free.
	_step("inventory")
	skills = SkillsScript.new()
	skills.level = int(hero.level)
	var had_skills: bool = SaveGame.attach("skills", skills)
	var tree_job := [Callable()]
	var tree_asked := [false]   # the job is with the worker (asked once)
	tree_job[0] = func(is_busy: bool):
		if is_busy:
			return
		if skills.ready() or tree_asked[0]:
			if Game.busy_changed.is_connected(tree_job[0]):
				Game.busy_changed.disconnect(tree_job[0])
			return
		tree_asked[0] = Game.run(func():
				var rec = JSON.parse_string(Game.storage.record_json(class_sno))
				var kit_ref = rec.get("snoSkillKit") if rec is Dictionary else null
				return SkillsScript.read_tree(Game.storage, int(kit_ref.get("sno", -1)) if kit_ref is Dictionary else -1),
			func(tree):
				if tree is Dictionary and not (tree as Dictionary).is_empty():
					skills.set_tree(tree)
					print("play: skill tree of kit %d, %d nodes; %d points, %d spent" % [skills.kit, skills.nodes.size(), skills.points_total(), skills.points_spent()])
					# The bar in play is the one the skills hold (skills.gd bar()). A game without
					# the part (a new hero, an older file) takes the set the scene filled the bar
					# with, so the save has it (ours: skills.assign forced, the powers of that set
					# are not all bought in the tree).
					if not had_skills and skills.slots.is_empty() and view != null:
						var first: Array = view.bar_powers()
						for slot in first.size():
							if int(first[slot]) > 0:
								skills.assign(int(first[slot]), slot, true)
					skills.changed.connect(func():
						if view != null:
							if view.combat != null:
								view.combat.learned(skills.power_ranks(), skills.power_upgrades())
							view.set_bar(skills.bar()))
					if view != null:
						if view.combat != null:
							view.combat.learned(skills.power_ranks(), skills.power_upgrades())
						view.set_bar(skills.bar())
				if Game.busy_changed.is_connected(tree_job[0]):
					Game.busy_changed.disconnect(tree_job[0]))
	Game.busy_changed.connect(tree_job[0])
	tree_job[0].call(Game.busy)
	var fight = view.combat
	if fight != null:
		_hero_numbers = func(_level := 0):
			inventory.level = int(hero.level)
			# who reads a tooltip (items.gd: the required-level line turns red above his level)
			items.owner_level = int(hero.level)
			items.owner_class = class_sno
			items.owner_female = female or _actor_name(int(view.play_actor)).ends_with("F")
			skills.level = int(hero.level)   # the skill points of his level (skills.gd)
			ClassWays.picked = skills.boon_powers()
			ClassWays.ways = skills.ways
			ClassWays.hands = []      # the weapons he wears, by their kind (a barbarian's count)
			for thing in inventory.equipped.values():
				if thing is Dictionary and items.has_method("weapon_hit") and items.weapon_hit(thing) != Vector2.ZERO:
					ClassWays.hands.append(int(thing.get("type", 0)))
			# the weapon held (items.gd weapon_hit), for stats.gd weapon_damage
			fight.stats.weapon_hit = items.weapon_hit(inventory.weapon()) if items.has_method("weapon_hit") else Vector2.ZERO
			var w: float = fight.stats.weapon_damage(int(hero.level))
			var v: float = fight.stats.damage_variance
			# the hero's numbers a text asks for as "Owner.<attribute>" (items.gd owner_numbers):
			# the weapon held and the lines of the things worn; bare-handed, the fight's stand-in
			var owner_of := func(given: Dictionary) -> Dictionary:
				return items.owner_numbers(inventory.worn_things() + [given], inventory.weapon(), Vector2(w * (1.0 - v), w * (1.0 + v)),
					inventory.core_owns())   # his own core numbers: OURS (inventory.core_*), not the game's
			var given := {}
			if bag != null:
				# what the paragon nodes give, twice: a rare node's second part asks for core numbers
				# the nodes themselves add to (paragon.gd worn)
				bag.paragon.paragon_level = int(hero.paragon_level)
				given = bag.paragon.worn({})
				bag.paragon.totals = owner_of.call(given)
				given = bag.paragon.worn()
			items.owner = owner_of.call(given)
			inventory.extra = [given] if not given.is_empty() else []
			# what the things worn and the nodes give in the fight (stats.gd wear), and the hero's life with it
			inventory.fight = fight.stats   # the panel's numbers are the fight's
			fight.stats.wear(inventory.worn_things() + inventory.extra, inventory.core_owns(), class_sno, int(hero.level), int(inventory.weapon().get("type", 0)))
			fight.stats.hold(inventory.weapon(), inventory.equipped.values())
			fight.runes.wear(inventory.rune_words(), fight)   # the words of his runes (rune_words.gd)
			fight.worn_changed()
			if bag != null:
				bag.set_stats({"hitpoints": float(hero.life_max)})
		_hero_numbers.call()
		fight.levelled.connect(_hero_numbers)
		fight.paragon_levelled.connect(_hero_numbers)
		skills.boons_changed.connect(func():
			if _hero_numbers.is_valid():
				_hero_numbers.call())
		inventory.slot_changed.connect(func(_slot, _inst):
			if _hero_numbers.is_valid():
				_hero_numbers.call())
		inventory.socketed.connect(func(_thing, _gem, _put):
			if _hero_numbers.is_valid():
				_hero_numbers.call())
	_step("skills and the fight's links")
	vendors = Vendors.new(Game.storage, items)
	vendors.cache_path = Game.cache_dir().path_join("vendor_item_types.json")   # read a part per frame in _process
	# the chest, the craftsmen and the unlocked looks are the account's (save_game.gd: the
	# account's file), the buy-back row and what is left in the shops the hero's
	for field in vendors.ACCOUNT_FIELDS:
		if field != "looks_known":
			SaveGame.attach_account(field, vendors.account_field(field))
	# the looks, pets and mounts the account has are kept in one place, the wardrobe's (its
	# account_part()); the vendors' list of unlocked looks is filled from it and adds to it
	var wardrobe_script = load("res://viewer/wardrobe.gd")
	var known = wardrobe_script.account_part()
	if not SaveGame.attach_account("looks_known", known):
		known.from_save({})   # the list is one for the program: empty for an account that has none
	vendors.unlocked_transmogs = (known.held.looks as Array).duplicate()
	vendors.transmog_unlocked_now.connect(func(item): wardrobe_script.unlock_look(int(item)))
	SaveGame.attach("shops", vendors)
	# what a kill leaves (loot.gd: our stand-in for the server's draw): gold to the purse, a
	# thing to the bag
	if view.combat != null:
		loot = Loot.new(vendors, inventory, class_sno)
		loot.items = items
		items.drop_class = class_sno
		# the list of all items, for items.drop(): read on the worker the moment it is free
		# (the storage is one for both threads)
		# (items.index_job: a slice a job, so other jobs get the worker between two of them)
		var index_job := [Callable()]
		index_job[0] = func(is_busy: bool):
			if is_busy:
				return
			if items.index_ready():
				if Game.busy_changed.is_connected(index_job[0]):
					Game.busy_changed.disconnect(index_job[0])
				return
			Game.run(func(): return items.index_job(), func(whole):
				if bool(whole):
					print("play: the list of all items is read (loot's things)")
					if Game.busy_changed.is_connected(index_job[0]):
						Game.busy_changed.disconnect(index_job[0]))
		Game.busy_changed.connect(index_job[0])
		index_job[0].call(Game.busy)
		view.combat.killed.connect(func(a): loot.on_killed(a, int(hero.level)))
		# the potion key (hero.gd potion_asked): a healing charge of the bag is drunk
		hero.potion_asked.connect(func():
			view.combat.potion_tier = int(vendors.potion_tier)   # the alchemist's upgrades (vendors.gd)
			if not view.combat.drink(inventory) and int(inventory.potions) <= 0 and float(hero.life) > 0.0:
				_say_refusal("potion"))
		hero.refused.connect(_say_refusal)
		# the potions' numbers by tier (combat.gd potion_uses), read on the worker when it is free
		# The potion of each tier is items.gd potions() (index = nPotionTier); it needs the list
		# of all items, so the job runs once that is read.
		var potion_job := [Callable()]
		potion_job[0] = func(is_busy: bool):
			if is_busy or not items.index_ready() or view == null or not is_instance_valid(view) or view.combat == null:
				return   # (a change of world is under way: the new one's fight is asked then)
			if not view.combat.potion_uses.is_empty():
				if Game.busy_changed.is_connected(potion_job[0]):
					Game.busy_changed.disconnect(potion_job[0])
				return
			Game.run(func():
					var uses := {}
					var tiers: Array = items.potions()
					for t in tiers.size():
						uses[t] = view.combat.potion_use_of(items.potion(t))
					return uses,
				func(uses):
					if uses is Dictionary and not (uses as Dictionary).is_empty() and view != null and view.combat != null:
						view.combat.potion_uses = uses
						print("play: potions by tier %s" % [uses])
						if Game.busy_changed.is_connected(potion_job[0]):
							Game.busy_changed.disconnect(potion_job[0]))
		Game.busy_changed.connect(potion_job[0])
		potion_job[0].call(Game.busy)
		# the hero's death (combat.gd _hero_falls): what he wears loses durability (vendors.gd wear)
		view.combat.hero_revived.connect(func():      # he may rise on a way out: it is not taken till he has walked off it
			_way_out_armed = false
			_came_in = Vector3.INF)
		view.combat.hero_died.connect(func():
			print("play: the hero died, %d worn things lose durability" % int(vendors.wear(inventory)))
			SaveGame.note_death(int(plan.get("world", -1)), view.hero.position if view.hero != null else Vector3.ZERO))
	if view.ambient != null:
		view.ambient.vendors = vendors
	_step("vendors and loot")
	print("prologue: class %d, %d starting things worn" % [class_sno, inventory.equipped.size()])
	if ui == null:
		return
	hud.vendors = vendors
	var woman: bool = female or _actor_name(int(view.play_actor)).ends_with("F")
	var layer := CanvasLayer.new()
	layer.layer = 4   # under a cutscene's layer (5)
	add_child(layer)
	bag = UiInventory.new()
	layer.add_child(bag)
	if not bag.setup(Game.storage, ui, items, inventory, {"female": woman, "name": String(SaveGame.part("hero").get("name", ""))}):
		bag.queue_free()
		bag = null
	else:
		if hero.get("model") != null:
			bag.set_model(hero.model)   # the hero's model in the character panel
		bag.set_stats({"hitpoints": float(hero.life_max)})
		if skills != null and bag.has_method("set_skills"):
			bag.set_skills(skills)   # the Abilities page spends and gives back points through skills.gd
		bag.paragon.paragon_level = int(hero.paragon_level)   # its points
		SaveGame.attach("paragon", bag.paragon)   # its boards; a save without them: the start alone
		if _hero_numbers.is_valid():
			bag.paragon.changed.connect(func():
				if _hero_numbers.is_valid():
					_hero_numbers.call())
			_hero_numbers.call()
		_read_boards(bag.paragon, class_sno)
	# the things' own sounds (item_sound.gd): put on, picked up, dropped, used, bought, sold, made
	_step("character panel")
	skill_tip = SkillTip.new()
	layer.add_child(skill_tip)
	skill_tip.setup(self)
	var item_sound := ItemSound.new()
	add_child(item_sound)
	item_sound.clip_sound_of = func(): return view.get("clip_sound") if view != null else null
	item_sound.fight_of = func(): return view.get("combat") if view != null else null
	item_sound.setup(Game.storage, inventory, bag, null, loot)
	if loot != null:
		ground = GroundLoot.new()
		add_child(ground)
		ground.inventory = inventory
		ground.item_sound = item_sound
		ground.alone = bot != null
		loot.ground = ground
		ground.taken.connect(func(what): loot.given_items += int(not what.has("currency")); loot.dropped.emit(int(what.actor), int(what.gold), what.item))
	inventory.socketed.connect(func(_thing, gem, put): item_sound.act(gem, "socket" if put else "unsocket"))
	if dress_check != "":
		InventoryLook.check_in_play(self, Game.storage, int(view.play_actor), inventory, items, Game.run, bag, dress_check)
	_step("item sounds")
	shop = UiVendor.new()
	layer.add_child(shop)
	if not shop.setup(Game.storage, ui, items, inventory, vendors, {"level": int(hero.level), "class_sno": class_sno, "female": woman}):
		shop.queue_free()
		shop = null
		return
	# the shop stands with the bag beside it (things are sold by dragging them over)
	_step("shop window")
	shop.opened.connect(func(_who):
		if bag != null:
			bag.open())
	if bag != null:
		bag.hand_over = func(tab: int, index: int) -> bool:
			if not shop.is_open() or not Rules.flag("vendors.click_sells", true):
				return false
			shop.sell_cell(tab, index)
			return true
	shop.closed.connect(func(_who):
		if bag != null:
			bag.close())
	# a tab that takes the hero's gear turns the open bag to it
	shop.bag_tab_wanted.connect(func(tab):
		if bag != null and bag.is_open() and int(bag.tab) != int(tab):
			bag.show_tab(int(tab)))
	item_sound.add_shop(shop)
	# the jeweller changes a worn thing's gems himself, without the bag's signal
	shop.did.connect(func(what, _thing):
		if what in ["socket", "unsocket", "worked"] and _hero_numbers.is_valid():
			_hero_numbers.call())
	# a healer restores that part of the hero's life (vendors.heal)
	shop.healed.connect(func(res):
		if is_instance_valid(view.hero) and float(view.hero.life_max) > 0.0:
			view.hero.life = maxf(float(view.hero.life), float(view.hero.life_max) * float(res.get("life", 0.0)))
		print("prologue: healed: %s" % str(res)))
	# the person's words at an event of the shop (VendorDefinition.arEventConversations)
	shop.said.connect(func(conv, who):
		if runner != null and is_instance_valid(runner) and not runner.talking and int(conv) > 0:
			runner._talk(int(conv), "", maxi(0, _speaker_of(int(who)))))


# For checks (--shop-shot): the shop of the nearest person who sells, and a picture of the window.
func _shop_picture() -> void:
	if shop == null or view.ambient == null:
		print("prologue: shop picture: no shop screen")
		return
	var best := {}
	for a in view.ambient.actors:
		if is_instance_valid(a.node) and vendors.category(int(a.get("actor", -1))) == "vendor":
			if best.is_empty() or (a.node as Node3D).position.distance_to(view.hero.position) < (best.node as Node3D).position.distance_to(view.hero.position):
				best = a
	if best.is_empty():
		print("prologue: shop picture: no vendor among the %d actors" % view.ambient.actors.size())
		return
	print("prologue: shop picture: actor %d at %.1f m" % [int(best.actor), (best.node as Node3D).position.distance_to(view.hero.position)])
	if not shop.open(int(best.actor)):
		print("prologue: shop picture: the shop did not open")
		return
	for i in 40:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(shop_shot)
	print("prologue: shop picture saved: %s" % shop_shot)
	shop.close()


# For pictures (--shop-open=<actor sno>[:<service kind>][,<actor sno>...]): the window of any person of service by
# its actor record, opened once the play stands and the shops' reading ahead is done, without
# walking to the person (a blacksmith's tabs: --shop-open=1221314:repair). So that the tabs have
# something to show, the hero gets gold, a few drawn things in the bag and worn things worn down
# by two deaths: for the picture only, nothing of it is a rule. With --shop-shot the window's
# picture is saved and the run quits. A person the records keep closed for the hero (the
# jeweller before level 20) opens all the same here.
func _shop_at_start() -> void:
	if shop_open == "" or shop == null or not _vendors_ready or not _crafters_ready or _loading != null or UiStash.to_adopt():
		return
	_shop_open_wait -= 1
	if _shop_open_wait > 0:
		return
	# the check gives gold, things and wear: only a check's own save folder (--save-dir) takes them,
	# never the player's hero and account
	if SaveGame.dir == SaveGame.DEFAULT_DIR and SaveGame.current != "":
		print("prologue: --shop-open is left out: it changes the save, and this is the player's own (give --save-dir)")
		shop_open = ""
		return
	var asked := shop_open.split(",", false)
	shop_open = ""
	inventory.add_currency(0, 100000)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for kinds in [["weapon"], ["armor"], ["jewelry"], ["weapon"], ["armor"]]:
		var inst: Dictionary = vendors.draw(kinds, int(view.hero.level), int(inventory.class_sno), rng)
		if not inst.is_empty():
			inventory.add(inst, 1)
	vendors.wear(inventory)
	vendors.wear(inventory)
	inventory.add_currency(3, 500)   # the gambler's counter (eCurrency 3)
	# gems of the first steps, for the jeweller's taking apart
	for gem_name in ["Gem_Amethyst_01", "Gem_Amethyst_02", "Gem_Ruby_02", "Gem_Ruby_03", "Gem_Skull_04"]:
		var gem_sno: int = vendors._item_named(gem_name)
		if gem_sno > 0:
			var stone: Dictionary = items.roll(gem_sno, int(view.hero.level), 0)
			if not stone.is_empty():
				var put: int = inventory.add(stone, 2)
				print("prologue: shop at start: %s x2 put in the bag (%s): step %d, gives %s" % [gem_name, str(put), int(vendors.gem_step(stone)), str(vendors.gem_salvage_yield(stone))])
	# a thing with more lines, for the occultist's entries. items.roll draws
	# arAffixCountPerQuality lines less the rules "items.temper_slots_*": a magic thing 1, a
	# rare 2, a legendary 3. A legendary is an item record of its own (eMagicType 1; the
	# shops' draw leaves them out), so the first of them the hero may use that rolls 3 lines
	vendors._read_pools()
	var class_bit: int = 1 << int(items.class_index(int(inventory.class_sno))) if int(inventory.class_sno) > 0 else 0
	var tried := 0
	for cand_sno in vendors._item_facts:
		var cf: Array = vendors._item_facts[cand_sno]
		if cf.size() < 7 or int(cf[1]) != 1 or (int(cf[0]) & int(items.ITEM_FLAGS_NOT_FOUND)) != 0 or (class_bit != 0 and (int(cf[2]) & class_bit) == 0):
			continue
		tried += 1
		if tried > 40:
			break
		var rich: Dictionary = items.roll(int(cand_sno), int(view.hero.level), 7, int(items.QUALITY_LEGENDARY))
		if rich.is_empty() or vendors.enchant_choices(rich).size() < 3:
			continue
		inventory.add(rich, 1)
		print("prologue: shop at start: a legendary \"%s\" (item %d, quality %d) put in the bag at try %d: %d lines may be changed" % [String(rich.get("name", "")), int(cand_sno), int(rich.get("quality", -1)), tried, vendors.enchant_choices(rich).size()])
		break
	if tried > 0:
		print("prologue: shop at start: legendary items tried for three lines: %d" % tried)
	# a sigil, for the occultist's taking apart
	var sigil_sno: int = vendors._item_named("DungeonSigil_FracturedPeaks")
	for sigil_seed in ([0, 1] if sigil_sno > 0 else []):
		var sigil: Dictionary = items.roll(sigil_sno, int(view.hero.level), int(sigil_seed))
		if not sigil.is_empty():
			var put_s: int = inventory.add(sigil, 1)
			print("prologue: shop at start: a sigil \"%s\" put in the bag (%s), tab %d, quality %d, gives %s" % [String(sigil.get("name", "")), str(put_s), int(inventory.tab_of(sigil)), int(sigil.get("quality", 0)), str(vendors.salvage_yield(sigil))])
	if vendors.stash_count(0) == 0:
		# something for the chest's picture: three tabs, drawn things of several kinds in the first
		while vendors.stash_tabs.size() < 3:
			vendors.stash_tabs.append({"name": "", "cells": []})
		var cells: Array = vendors.stash_cells(0)
		for i in 14:
			var kept: Dictionary = vendors.draw([["weapon"], ["armor"], ["jewelry"]][i % 3], int(view.hero.level) + i * 3, int(inventory.class_sno), rng)
			if not kept.is_empty() and i < cells.size():
				cells[i] = kept
	# several persons, one after another ("a:kind,b:kind"): each one's picture gets the actor's
	# number before ".png"
	for one in asked:
		var parts := one.split(":")
		var actor := int(parts[0])
		var kind := String(parts[1]) if parts.size() > 1 else ""
		# "a:kind:level": the window as a hero of that level sees it (a craftsman closed by level)
		if not shop.hero.has("level_own"):
			shop.hero["level_own"] = shop._level()
		shop.hero["level"] = int(parts[2]) if parts.size() > 2 else int(shop.hero.level_own)
		if shop.is_open():
			shop.close()
		var ok: bool = shop.open(actor, -1, kind, true)
		print("prologue: shop at start: actor %d (%s, %s), tab \"%s\": %s, %d rows" % [actor, String(Game.storage.sno_info(actor).get("name", "?")), vendors.kind(actor), kind, "open" if ok else "did not open", shop._rows.get_child_count() if ok else 0])
		if kind == "clicks":
			# a craftsman's tabs pressed one after another with the mouse's own events, a picture
			# of each, then the frame's cross
			for i in 30:
				await get_tree().process_frame
			for e in shop._service_buttons.duplicate():
				var tab_button: Button = e.button
				if not is_instance_valid(tab_button) or tab_button.disabled:
					continue
				# "a:clicks:level:kind": only the tabs of that kind, for a short run
				if parts.size() > 3 and String(e.service.get("kind", "")) != String(parts[3]):
					continue
				await _shop_click(tab_button)
				var now := String(shop._service.get("kind", ""))
				print("prologue: shop at start: a press on the tab \"%s\" (%s): the tab shown is \"%s\", %d rows, %d buttons" % [String(e.service.get("name", "")), String(e.service.get("kind", "")), now, shop._rows.get_child_count(), shop._tab_buttons.size()])
				if shop_shot != "":
					# a craftsman may have several tabs of one kind: the tab's place is in the name
					get_viewport().get_texture().get_image().save_png("%s_%d_%d_%s.png" % [shop_shot.trim_suffix(".png"), actor, shop._service_buttons.find(e), now])
				if now == "craft":                               # why a tab of recipes may stand empty
					var hid := 0
					var off := 0
					var high := 0
					var all_rc: Array = vendors.recipes(shop._service)
					for rc in all_rc:
						hid += 1 if bool(rc.get("hidden", false)) else 0
						off += 1 if not bool(rc.get("active", true)) else 0
						high += 1 if int(rc.get("required_level", 0)) > int(shop._level()) else 0
					print("prologue: shop at start: the tab's %d recipes: %d hidden, %d not active, %d over the hero's level %d" % [all_rc.size(), hid, off, high, int(shop._level())])
					# the list under the mouse's wheel: how far it goes and whether its last row is reached
					var sc: ScrollContainer = shop._scroll
					var bar := sc.get_v_scroll_bar()
					var far := int(bar.max_value - bar.page)
					print("prologue: shop at start: the list %.0f wide, its bar %.0f (shown: %s), a row %.0f" % [sc.size.x, bar.size.x, str(bar.visible), (shop._rows.get_child(0) as Control).size.x if shop._rows.get_child_count() > 0 else 0.0])
					var over: Vector2 = sc.get_global_transform_with_canvas() * (sc.size * 0.5)
					var mv := InputEventMouseMotion.new()
					mv.position = over
					mv.global_position = over
					Input.parse_input_event(mv)
					await get_tree().process_frame
					var was := sc.scroll_vertical
					for turn in 40:
						for down in [true, false]:
							var wheel := InputEventMouseButton.new()
							wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
							wheel.pressed = down
							wheel.position = over
							wheel.global_position = over
							Input.parse_input_event(wheel)
						await get_tree().process_frame
					print("prologue: shop at start: the wheel over the list (%d px high, rows %d px): from %d to %d of %d, the bar %s" % [int(sc.size.y), int(shop._rows.size.y), was, sc.scroll_vertical, far, "shown" if bar.visible else "not shown"])
					if sc.scroll_vertical == was and int(shop._rows.size.y) > int(sc.size.y):
						# why a list longer than its box does not move
						var kids: Array = []
						for ch in sc.get_children(true):
							kids.append("%s %s min %s" % [ch.get_class(), ch.name, str((ch as Control).get_combined_minimum_size()) if ch is Control else ""])
						sc.notification(Container.NOTIFICATION_SORT_CHILDREN)
						await get_tree().process_frame
						print("prologue: shop at start: the list sorted by hand: the bar's max %.0f page %.0f, the box %s, in the tree's sight %s" % [bar.max_value, bar.page, str(sc.size), str(sc.is_visible_in_tree())])
						sc.scroll_vertical = 100
						await get_tree().process_frame
						print("prologue: shop at start: the list stands: the bar's max %.0f page %.0f, mode %d, set to 100 by hand -> %d; children: %s" % [bar.max_value, bar.page, sc.vertical_scroll_mode, sc.scroll_vertical, ", ".join(kids)])
					if shop_shot != "" and sc.scroll_vertical != was:
						get_viewport().get_texture().get_image().save_png("%s_%d_%d_%s_scrolled.png" % [shop_shot.trim_suffix(".png"), actor, shop._service_buttons.find(e), now])
					await _shop_wheel("%d_%d_%s" % [actor, shop._service_buttons.find(e), now])
					await _shop_bar_sounds(sc, "%d_%s" % [actor, now])
					if bar.visible:
						# the bar's handle dragged by the mouse: from its top part 60 down
						sc.scroll_vertical = 0
						await get_tree().process_frame
						var track_box := bar.get_theme_stylebox("scroll")
						var cuts := "no picture"
						if track_box is StyleBoxTexture:
							cuts = "%.0f %.0f %.0f %.0f" % [track_box.texture_margin_left, track_box.texture_margin_top, track_box.texture_margin_right, track_box.texture_margin_bottom]
						var from: Vector2 = bar.get_global_transform_with_canvas() * Vector2(bar.size.x * 0.5, track_box.get_margin(SIDE_TOP) + 20.0)
						var to: Vector2 = bar.get_global_transform_with_canvas() * Vector2(bar.size.x * 0.5, track_box.get_margin(SIDE_TOP) + 80.0)
						for step in 4:                                # over it, pressed, moved, let go
							var mev: InputEventMouse
							if step == 1 or step == 3:
								var grip := InputEventMouseButton.new()
								grip.button_index = MOUSE_BUTTON_LEFT
								grip.pressed = step == 1
								mev = grip
							else:
								var pull := InputEventMouseMotion.new()
								pull.relative = to - from if step == 2 else Vector2.ZERO
								mev = pull
							mev.button_mask = MOUSE_BUTTON_MASK_LEFT if step == 1 or step == 2 else 0
							mev.position = from if step < 2 else to
							mev.global_position = mev.position
							Input.parse_input_event(mev)
							await get_tree().process_frame
						await get_tree().process_frame
						print("prologue: shop at start: after the drag the mouse is on the bar, the tooltip is %s" % ("shown" if shop._tip.visible else "hidden"))
						print("prologue: shop at start: the bar's handle dragged 60 down: the list from 0 to %d of %d; the track's cuts (left top right bottom) %s" % [sc.scroll_vertical, far, cuts])
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_%d_%s_dragged.png" % [shop_shot.trim_suffix(".png"), actor, shop._service_buttons.find(e), now])
						sc.scroll_vertical = was
				if now == "unsocket":
					# a gem set in the first thing that holds a socket, then the thing picked
					# as the bag's right click does
					for ci in inventory.cells(int(inventory.TAB_GEAR)).size():
						var held: Dictionary = inventory.cell(int(inventory.TAB_GEAR), ci)
						if held.is_empty() or int(items.max_sockets(held)) <= 0:
							continue
						if int(held.get("sockets", 0)) <= 0:
							items.add_socket(held)
						var set_ok: bool = items.set_gem(held, 0, int(vendors._item_named("Gem_Ruby_02")))
						var took: String = shop.sell_cell(int(inventory.TAB_GEAR), ci)
						print("prologue: shop at start: unsocket: a gem set in \"%s\" (%s), the pick answers \"%s\", its gems now %s; %s" % [String(held.get("name", "")), str(set_ok), took, str(held.get("gems", [])), _shop_state()])
						break
				if now == "add_socket" and shop._tab_slot_icon != null:
					# the slot tab: a thing picked in the bag, paid as the hero stands, then with the materials
					for ci in inventory.cells(int(inventory.TAB_GEAR)).size():
						if shop.sell_cell(int(inventory.TAB_GEAR), ci) != "":
							continue
						for i in 10:
							await get_tree().process_frame
						var into: Dictionary = shop._socket_on
						var had := int(into.get("sockets", 0))
						print("prologue: shop at start: add socket: \"%s\" in the slot (%d / %d sockets), pay disabled: %s, button \"%s\", line \"%s\"" % [String(into.get("name", "")), had, int(items.max_sockets(into)), str(shop._pay_button.disabled), String(shop._pay_button.text).replace("\n", " | "), String(shop._pay_line.text).replace("\n", " | ")])
						for nd in vendors.needs(vendors.service_recipe(shop._service), inventory, int(into.get("power", 0)), into):
							inventory.add_currency(int(nd.item), int(nd.need))
						shop._fill_things()
						shop._layout()
						for i in 10:
							await get_tree().process_frame
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_socket_chosen.png" % [shop_shot.trim_suffix(".png"), actor])
						var gold_was := int(inventory.gold())
						var off: bool = shop._pay_button.disabled
						shop._pay_button.pressed.emit()
						for i in 10:
							await get_tree().process_frame
						print("prologue: shop at start: add socket with the materials: pay disabled: %s, sockets %d -> %d, gold %d -> %d, the slot %s" % [str(off), had, int(into.get("sockets", 0)), gold_was, int(inventory.gold()), "kept" if not (shop._socket_on as Dictionary).is_empty() else "free"])
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_socket_paid.png" % [shop_shot.trim_suffix(".png"), actor])
						break
				var picked_at := -1
				if now in ["enchant", "imprint"] and shop._rows.get_child_count() == 0:
					var order: Array = range(inventory.cells(int(inventory.TAB_GEAR)).size())
					if now == "enchant":                             # the thing with the most lines first
						order.sort_custom(func(x, y): return vendors.enchant_choices(inventory.cell(int(inventory.TAB_GEAR), x)).size() > vendors.enchant_choices(inventory.cell(int(inventory.TAB_GEAR), y)).size())
					for ci in order:
						if picked_at < 0 and shop.sell_cell(int(inventory.TAB_GEAR), ci) == "":
							picked_at = ci
					for i in 10:
						await get_tree().process_frame
				if now in ["enchant", "imprint"] and (picked_at >= 0 or shop._rows.get_child_count() > 0):
					# the first thing chosen, then its first line (or the first aspect) taken
					var first_row = shop._rows.get_child(0) if picked_at < 0 else null
					var thing: Dictionary = first_row.payload.get("instance", {}) if picked_at < 0 else inventory.cell(int(inventory.TAB_GEAR), picked_at)
					var lines_before := PackedStringArray()
					for af in thing.get("affixes", []):
						lines_before.append(String(af.get("text", "")))
					var gold_before := int(inventory.gold())
					if first_row != null:
						shop._act(first_row)
					for i in 10:
						await get_tree().process_frame
					var offered := PackedStringArray()
					for rw in shop._rows.get_children():
						if "name_label" in rw:
							offered.append("%s [%s | %s]" % [String(rw.name_label.text), String(rw.needs_label.text), String(rw.price_label.text)])
						else:
							for part in rw.get_children():
								if part is Label:
									offered.append(String((part as Label).text))
					print("prologue: shop at start: %s: \"%s\" chosen, %d rows: %s" % [now, String(thing.get("name", "")), offered.size(), " ; ".join(offered).left(600)])
					if shop_shot != "":
						get_viewport().get_texture().get_image().save_png("%s_%d_%d_%s_chosen.png" % [shop_shot.trim_suffix(".png"), actor, shop._service_buttons.find(e), now])
					if shop._tab_slot_icon != null:
						# a click on the slot empties it; the thing is then picked again
						var click := InputEventMouseButton.new()
						click.button_index = MOUSE_BUTTON_LEFT
						click.pressed = true
						shop._tab_slot_icon.gui_input.emit(click)
						for i in 6:
							await get_tree().process_frame
						var left: Dictionary = shop._enchant_on if now == "enchant" else shop._imprint_on
						print("prologue: shop at start: %s: a click on the slot: the slot is %s, picture %s, %d rows" % [now, "empty" if left.is_empty() else "NOT empty", str(shop._tab_slot_icon.texture != null), shop._rows.get_child_count()])
						for ti in inventory.cells(inventory.TAB_GEAR).size():
							if is_same(inventory.cell(inventory.TAB_GEAR, ti), thing):
								shop.sell_cell(inventory.TAB_GEAR, ti)
								break
						for i in 6:
							await get_tree().process_frame
					if now == "enchant" and shop._affix_button != null:
						shop._affix_button.pressed.emit()
						for i in 10:
							await get_tree().process_frame
						print("prologue: shop at start: possible affixes: window %s, %d lines" % [str(shop._codex_veil != null), int(shop._affix_lines)])
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_affixes.png" % [shop_shot.trim_suffix(".png"), actor])
						shop._codex_close()
					if now == "imprint" and shop._codex_on():
						# the codex: opened by its button, the first aspect taken, paid by the foot's button
						shop._codex_button.pressed.emit()
						for i in 10:
							await get_tree().process_frame
						print("prologue: shop at start: codex open: %s, %d aspects, the button disabled: %s; a row %.0f high, the list %.0f" % [str(shop._codex_veil != null), shop._codex_entries.size(), str(shop._codex_button.disabled), (shop._codex_entries[0] as Control).size.y if not shop._codex_entries.is_empty() else 0.0, ((shop._codex_entries[0] as Control).get_parent().get_parent() as Control).size.y if not shop._codex_entries.is_empty() else 0.0])
						if shop._codex_entries.size() > 2:
							# the wheel: two rows down, one up - the list's top must be a row's top each time
							var csc: ScrollContainer = (shop._codex_entries[0] as Control).get_parent().get_parent()
							var tops := PackedStringArray()
							for wheel in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
								var wev := InputEventMouseButton.new()
								wev.button_index = wheel
								wev.pressed = true
								csc.gui_input.emit(wev)
								await get_tree().process_frame
								tops.append(str(csc.scroll_vertical))
							print("prologue: shop at start: codex wheel down, down, up: the list at %s; the rows' tops %d, %d, %d" % [", ".join(tops), int((shop._codex_entries[0] as Control).position.y), int((shop._codex_entries[1] as Control).position.y), int((shop._codex_entries[2] as Control).position.y)])
							if shop_shot != "":
								get_viewport().get_texture().get_image().save_png("%s_%d_codex_scrolled.png" % [shop_shot.trim_suffix(".png"), actor])
							await _shop_bar_sounds(csc, "codex")
							csc.scroll_vertical = 0
							await get_tree().process_frame
						if not shop._codex_entries.is_empty() and items.has_method("aspect_ranks"):
							var ar: Dictionary = items.aspect_ranks(int(vendors.imprint_choices(thing)[0].affix), thing)
							print("prologue: shop at start: codex first row: %.0f high; ranks %s, highest %d by %s, by rank %s, line \"%s\"" % [(shop._codex_entries[0] as Control).size.y, str(ar.get("ranks", [])), int(ar.get("max_rank", 0)), String(ar.get("max_rank_by", "")), str(ar.get("by_rank", false)), String(ar.get("text", "")).left(200)])
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_codex.png" % [shop_shot.trim_suffix(".png"), actor])
						if not shop._codex_entries.is_empty():
							(shop._codex_entries[0] as Button).pressed.emit()
						for i in 10:
							await get_tree().process_frame
						print("prologue: shop at start: codex picked: aspect %d, open: %s, pay disabled: %s, line \"%s\"" % [int(shop._codex_affix), str(shop._codex_veil != null), str(shop._pay_button.disabled), String(shop._pay_line.text).replace("\n", " | ")])
						for nd in vendors.needs(vendors.imprint_recipe(shop._service), inventory, int(thing.get("power", 0)), thing):
							inventory.add_currency(int(nd.item), int(nd.need))
						shop._fill_things()
						shop._layout()
						for i in 10:
							await get_tree().process_frame
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_codex_picked.png" % [shop_shot.trim_suffix(".png"), actor])
						var seen := shop._codex_preview() as Dictionary
						var cats := {}
						for ca in vendors.imprint_choices(thing):
							var cat := int((items._aspect_affixes.get(int(ca.affix), {}) as Dictionary).get("eCategory", -1))
							cats[cat] = int(cats.get(cat, 0)) + 1
						print("prologue: shop at start: codex preview: quality %d, aspect \"%s\", slot picture: %s; the fitting aspects by eCategory: %s" % [int(seen.get("quality", -1)), String((seen.get("aspect", {}) as Dictionary).get("name", "")), str(shop._tab_slot_made.texture != null), str(cats)])
						shop._show_tip(shop._tab_slot_made, seen)
						for i in 10:
							await get_tree().process_frame
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_codex_preview.png" % [shop_shot.trim_suffix(".png"), actor])
						shop._tip.visible = false
						print("prologue: shop at start: codex with the materials: pay disabled: %s, line \"%s\"" % [str(shop._pay_button.disabled), String(shop._pay_line.text).replace("\n", " | ")])
						shop._pay_button.pressed.emit()
						for i in 10:
							await get_tree().process_frame
						print("prologue: shop at start: codex paid: gold %d -> %d, aspect \"%s\"" % [gold_before, int(inventory.gold()), String((thing.get("aspect", {}) as Dictionary).get("name", ""))])
					if now == "enchant" and not shop._enchant_radios.is_empty():
						print("prologue: shop at start: enchant entries: the bag shows tab %d (gear is %d); an entry is %.0f high, the list %.0f" % [int(bag.tab) if bag != null else -1, int(inventory.TAB_GEAR), ((shop._enchant_radios[0].button as Button).get_parent() as Control).size.y, shop._scroll.size.y])
						# the game's entries: nothing chosen, then the first line's radio, the
						# foot's button as the hero stands and with the materials
						var asked_e: Dictionary = vendors.enchant_recipe(shop._service, thing)
						print("prologue: shop at start: enchant entries: %d, chosen line %d, pay disabled: %s, button \"%s\", line \"%s\"" % [shop._enchant_radios.size(), int(shop._enchant_line), str(shop._pay_button.disabled), String(shop._pay_button.text).replace("\n", " | "), String(shop._pay_line.text).replace("\n", " | ")])
						(shop._enchant_radios[0].button as Button).pressed.emit()
						for i in 6:
							await get_tree().process_frame
						print("prologue: shop at start: enchant entries: the first radio pressed: chosen line %d, radio on: %s, pay disabled: %s, line \"%s\"" % [int(shop._enchant_line), str((shop._enchant_radios[0].button as Button).button_pressed), str(shop._pay_button.disabled), String(shop._pay_line.text).replace("\n", " | ")])
						for nd in vendors.needs(asked_e, inventory, int(thing.get("power", 0)), thing):
							inventory.add_currency(int(nd.item), int(nd.need))
						shop._fill_things()
						shop._layout()
						for i in 10:
							await get_tree().process_frame
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_enchant_entries.png" % [shop_shot.trim_suffix(".png"), actor])
						var off_e: bool = shop._pay_button.disabled
						var gold_e := int(inventory.gold())
						shop._pay_button.pressed.emit()
						for i in 10:
							await get_tree().process_frame
						var after_e := PackedStringArray()
						for af in thing.get("affixes", []):
							after_e.append(String(af.get("text", "")))
						print("prologue: shop at start: enchant entries paid: pay disabled before: %s, gold %d -> %d, entries now %d, chosen line %d; lines before: %s; after: %s" % [str(off_e), gold_e, int(inventory.gold()), shop._enchant_radios.size(), int(shop._enchant_line), " / ".join(lines_before).left(200), " / ".join(after_e).left(200)])
						if shop_shot != "":
							get_viewport().get_texture().get_image().save_png("%s_%d_enchant_entries_paid.png" % [shop_shot.trim_suffix(".png"), actor])
					elif shop._rows.get_child_count() > 0:
						# first as the hero stands (the row may be short of a material), then
						# with what the recipe asks put in his purse
						var asked_of: Dictionary = vendors.enchant_recipe(shop._service, thing) if now == "enchant" else vendors.imprint_recipe(shop._service)
						var short_why := String(shop._rows.get_child(0).payload.get("short", ""))
						shop._act(shop._rows.get_child(0))
						for i in 10:
							await get_tree().process_frame
						print("prologue: shop at start: %s as the hero stands: the row is short of \"%s\", gold %d -> %d, aspect \"%s\"" % [now, short_why, gold_before, int(inventory.gold()), String((thing.get("aspect", {}) as Dictionary).get("name", ""))])
						if short_why != "":
							for nd in vendors.needs(asked_of, inventory, int(thing.get("power", 0)), thing):
								inventory.add_currency(int(nd.item), int(nd.need))
							shop._fill_things()
							shop._layout()
							for i in 10:
								await get_tree().process_frame
							if shop_shot != "":
								get_viewport().get_texture().get_image().save_png("%s_%d_%d_%s_paid.png" % [shop_shot.trim_suffix(".png"), actor, shop._service_buttons.find(e), now])
							if shop._rows.get_child_count() > 0:
								print("prologue: shop at start: %s with the materials: the row is short of \"%s\"" % [now, String(shop._rows.get_child(0).payload.get("short", ""))])
								shop._act(shop._rows.get_child(0))
								for i in 10:
									await get_tree().process_frame
						var lines_after := PackedStringArray()
						for af in thing.get("affixes", []):
							lines_after.append(String(af.get("text", "")))
						print("prologue: shop at start: %s done: gold %d -> %d; lines before: %s; after: %s; aspect: %s" % [now, gold_before, int(inventory.gold()), " / ".join(lines_before), " / ".join(lines_after), String((thing.get("aspect", {}) as Dictionary).get("name", ""))])
				await _shop_press_tab_buttons(actor, now)
			var cross: Button = null
			if shop._frame != null:
				for ch in shop._frame.get_children():
					if ch is Button:
						cross = ch
			if cross != null:
				await _shop_click(cross)
			print("prologue: shop at start: a press on the frame's cross: the window is %s" % ("still open" if shop.is_open() else "closed"))
			continue
		if shop_shot != "":
			for i in 40:
				await get_tree().process_frame
			var path := shop_shot if asked.size() == 1 else "%s_%d.png" % [shop_shot.trim_suffix(".png"), actor]
			get_viewport().get_texture().get_image().save_png(path)
			print("prologue: shop at start: picture saved: %s" % path)
		await _shop_wheel(str(actor))
		if vendors.category(actor) == "stash":
			await _shop_chest_buttons()
	if shop_shot != "":
		get_tree().quit()


# For the run --shop-open=<actor>:clicks: the open tab's own buttons and its anvil pressed with
# the mouse's events, and what that did to the bag, the purse and the save.
func _shop_state() -> String:
	var gear := 0
	for c in inventory.cells(int(inventory.TAB_GEAR)):
		if not (c as Dictionary).is_empty():
			gear += 1
	var stones := 0
	for c in inventory.cells(int(inventory.TAB_SOCKETABLES)):
		if not (c as Dictionary).is_empty():
			stones += int((c as Dictionary).get("count", 1))
	var bits := PackedStringArray()
	for frag in ["GemMaterial_Amethyst", "GemMaterial_Ruby", "GemMaterial_Skull"]:
		bits.append(str(int(inventory.currencies.get(int(vendors._item_named(frag)), 0))))
	var keys := 0
	for c in inventory.cells(int(inventory.TAB_KEYS)):
		if not (c as Dictionary).is_empty():
			keys += 1
	bits.append("keys %d, powder %d" % [keys, int(inventory.currencies.get(int(vendors._item_named("CraftingMaterial_Salvage_Nightmare_Sigil_Powder")), 0))])
	return "%d things in the bag, %d gems, fragments (amethyst/ruby/skull) %s, %d gold, %d things want repair" % [gear, stones, "/".join(bits), int(inventory.gold()), (vendors.repairable(inventory) as Array).size()]


func _shop_cells(n: Node, out: Array) -> void:
	if n is Control and "slot" in n and "tab" in n and "index" in n and (n as Control).is_visible_in_tree():
		out.append(n)
	for ch in n.get_children():
		_shop_cells(ch, out)


func _shop_press_tab_buttons(actor: int, tab_kind: String) -> void:
	# the anvil pressed in, then a press on a thing of the bag
	var anvil: Button = shop._tab_toggle
	if anvil != null and is_instance_valid(anvil):
		await _shop_click(anvil)
		if tab_kind == "salvage" and bag != null:
			print("prologue: shop at start: salvage: the bag shows tab %d, the panel takes tab %d" % [int(bag.tab), int(shop._salvage_tab())])
		if tab_kind == "salvage" and bag != null and bag.is_open() and int(bag.tab) != int(shop._salvage_tab()):
			bag.show_tab(int(shop._salvage_tab()))               # gems lie in the bag's other tab
			for i in 10:
				await get_tree().process_frame
		var cells: Array = []
		_shop_cells(get_tree().root, cells)
		for c in cells:
			if shop.is_ancestor_of(c):
				continue
			var inst = inventory.equipped.get(String(c.slot)) if String(c.slot) != "" else inventory.cell(int(c.tab), int(c.index))
			if not (inst is Dictionary) or (inst as Dictionary).is_empty():
				continue
			var fits: bool = int(vendors.repair_cost(inst)) > 0 if tab_kind == "repair" else (String(c.slot) == "" and int(c.tab) == int(shop._salvage_tab()) and not (shop._salvages(inst) as Array).is_empty())
			if not fits:
				continue
			var before := _shop_state()
			await _shop_click(c)
			print("prologue: shop at start: the anvil is %s; a press on \"%s\" in the bag: before %s; after %s" % ["pressed in" if anvil.button_pressed else "NOT pressed in", String((inst as Dictionary).get("name", "")), before, _shop_state()])
			break
		if shop_shot != "":
			get_viewport().get_texture().get_image().save_png("%s_%d_%s_after.png" % [shop_shot.trim_suffix(".png"), actor, tab_kind])
		if is_instance_valid(anvil) and anvil.button_pressed:
			await _shop_click(anvil)
	var first := true
	var order: Array = shop._tab_buttons.duplicate()
	order.sort_custom(func(x, y): return int(String(x.what).ends_with("_all")) < int(String(y.what).ends_with("_all")))   # "all" last
	var whats: Array = []
	for o in order:
		whats.append(String(o.what))
	for what_now in whats:
		# a press builds the tab anew: the button is looked up again by what it does
		var e = null
		for o in shop._tab_buttons:
			if String(o.what) == String(what_now) and is_instance_valid(o.button):
				e = o
		if e == null:
			continue
		var b: Button = e.button
		if b.disabled or not (String(e.what) in ["repair_all", "salvage_0", "salvage_1", "gems_2", "gems_3", "gems_4", "gems_all"]):
			continue
		var before := _shop_state()
		var said := b.text                               # the press may build the tab anew
		await _shop_click(b)
		var q: Control = shop._stash.asking()
		var asked_now := q != null
		if q != null:
			if shop_shot != "" and first:
				get_viewport().get_texture().get_image().save_png("%s_%d_%s_question.png" % [shop_shot.trim_suffix(".png"), actor, tab_kind])
			if first:                                        # first "no": nothing may change
				await _shop_click(q.find_child("No", true, false))
				print("prologue: shop at start: \"%s\" then \"no\": before %s; after %s; the question is %s" % [said, before, _shop_state(), "gone" if shop._stash.asking() == null else "still there"])
				if not is_instance_valid(b):
					break
				await _shop_click(b)
				q = shop._stash.asking()
			first = false
			if q != null:
				await _shop_click(q.find_child("Yes", true, false))
		print("prologue: shop at start: a press on \"%s\" (%s)%s: before %s; after %s" % [said, String(e.what), " (asked, \"yes\")" if asked_now else " (not asked)", before, _shop_state()])
	if shop_shot != "":
		for i in 5:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%d_%s_buttons_after.png" % [shop_shot.trim_suffix(".png"), actor, tab_kind])
	# the save: written, read back, and the bag in it as it stands
	if SaveGame.current != "" and SaveGame.save("", "the shop check"):
		var body: Dictionary = SaveGame.read(SaveGame.current)
		var want: String = JSON.stringify(JSON.parse_string(JSON.stringify(inventory.to_save())))
		print("prologue: shop at start: saved after the tab \"%s\": the file read back holds the bag as it stands: %s (%s)" % [tab_kind, str(_shop_holds(body, want)), _shop_state()])


func _shop_holds(v, want: String) -> bool:
	if v is Dictionary:
		if JSON.stringify(v) == want:
			return true
		for k in v:
			if _shop_holds(v[k], want):
				return true
	elif v is Array:
		for x in v:
			if _shop_holds(x, want):
				return true
	return false


# For checks: the chest's buttons pressed one after another, none that spends or loses anything;
# what each sounded is printed by _shop_click.
func _shop_chest_buttons() -> void:
	var st = shop._stash
	print("prologue: shop at start: the chest: the chosen tab, the button of one more tab, the first tab again")
	await _shop_click(st._tabs_row.get_child(int(vendors.stash_tab)))
	if st._tabs_row.get_child_count() > int(vendors.stash_tab_count()):
		await _shop_click(st._tabs_row.get_child(st._tabs_row.get_child_count() - 1))
		await _shop_click(st._tabs_row.get_child(0))
	print("prologue: shop at start: the chest: a filter's box ticked, cleared; the filters cleared; the name's edit")
	if not st._filter_buttons.is_empty():
		await _shop_click(st._filter_buttons[0].button)
		await _shop_click(st._filter_buttons[0].button)
	if st._clear != null and st._clear.is_visible_in_tree():
		await _shop_click(st._clear)
	if st._edit_button != null and st._edit_button.is_visible_in_tree():
		await _shop_click(st._edit_button)


# For checks: a list's scroll bar under the mouse and pressed; whether the style's two sounds play.
func _shop_bar_sounds(sc: ScrollContainer, tag: String) -> void:
	var bar := sc.get_v_scroll_bar()
	if not bar.is_visible_in_tree():
		print("prologue: shop at start: %s: no bar to sound" % tag)
		return
	sc.scroll_vertical = 0
	await get_tree().process_frame
	var sounds = load("res://viewer/ui_sound.gd")
	var style: int = sounds.name_hash("Scrollbar")
	var on: Vector2 = bar.get_global_transform_with_canvas() * Vector2(bar.size.x * 0.5, 30.0)
	var off: Vector2 = sc.get_global_transform_with_canvas() * (sc.size * 0.5)
	var told := PackedStringArray()
	for kind in ["scroll_over", "scroll_click"]:
		if kind == "scroll_over":
			for at in [off, on]:
				var mv := InputEventMouseMotion.new()
				mv.position = at
				mv.global_position = at
				Input.parse_input_event(mv)
				await get_tree().process_frame
		else:
			for down in [true, false]:
				var press := InputEventMouseButton.new()
				press.button_index = MOUSE_BUTTON_LEFT
				press.pressed = down
				press.position = on
				press.global_position = on
				Input.parse_input_event(press)
		var sound := -1
		var heard := 0                               # the most voices with this sound at once
		var from := Time.get_ticks_msec()
		while Time.get_ticks_msec() - from < 1500:
			await get_tree().process_frame
			sound = sounds.sound_of(Game.storage, sounds._dialogs, 468977, style, kind)
			var voices := 0
			for p in sounds._players:
				if is_instance_valid(p) and p.playing and p.stream != null and is_same(p.stream, sounds._streams.get(sound)):
					voices += 1
			heard = maxi(heard, voices)
		told.append("%s: sound %d, voices %d" % [kind, sound, heard])
	print("prologue: shop at start: %s: the bar's sounds: %s; the bar's enter signal has %d listeners" % [tag, "; ".join(told), bar.mouse_entered.get_connections().size()])


# For checks: the open window's list under the mouse's wheel, two rows down and one up - a row's
# top must stand at the list's top each time. The list is left at its start.
func _shop_wheel(tag: String) -> void:
	var sc: ScrollContainer = shop._scroll
	if not shop.is_open() or not sc.get_v_scroll_bar().visible or shop._rows.get_child_count() < 3:
		print("prologue: shop at start: %s: no list to scroll" % tag)
		return
	sc.scroll_vertical = 0
	var over: Vector2 = sc.get_global_transform_with_canvas() * (sc.size * 0.5)
	var hover := InputEventMouseMotion.new()
	hover.position = over
	hover.global_position = over
	Input.parse_input_event(hover)
	await get_tree().process_frame
	var stops := PackedStringArray()
	for way in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
		for down in [true, false]:
			var notch := InputEventMouseButton.new()
			notch.button_index = way
			notch.pressed = down
			notch.position = over
			notch.global_position = over
			Input.parse_input_event(notch)
		for i in 2:
			await get_tree().process_frame
		stops.append(str(sc.scroll_vertical))
	var tops := PackedStringArray()
	for i in 3:
		tops.append(str(int((shop._rows.get_child(i) as Control).position.y)))
	print("prologue: shop at start: %s: the list's wheel down, down, up: at %s; the rows' tops %s" % [tag, ", ".join(stops), ", ".join(tops)])
	if shop_shot != "":
		get_viewport().get_texture().get_image().save_png("%s_%s_by_row.png" % [shop_shot.trim_suffix(".png"), tag])
	# the tooltip after a turn of the wheel with the mouse at rest: first as the engine leaves it
	# (the rule off for this run only, not written), then with the rule; after 2 frames and
	# after half a second
	const TIP_RULE := "vendors.tip_follows_scroll"
	var had = Rules._own.get(TIP_RULE)
	var named := func(r) -> String: return String(r.name_label.text) if r != null and is_instance_valid(r) else "none"
	for follows in [false, true]:
		Rules._own[TIP_RULE] = follows
		sc.scroll_vertical = 0
		await get_tree().process_frame
		for x in [1.0, 0.0]:                                 # a real move, so that the start is right
			var nudge := InputEventMouseMotion.new()
			nudge.position = over + Vector2(x, 0)
			nudge.global_position = nudge.position
			nudge.relative = Vector2(1.0 - 2.0 * x, 0)
			Input.parse_input_event(nudge)
			await get_tree().process_frame
			await get_tree().process_frame
		var said := PackedStringArray(["before: tip \"%s\", under the mouse \"%s\"" % [named.call(shop._tip_row) if shop._tip.visible else "hidden", named.call(shop._row_under(over))]])
		for down in [true, false]:
			var turn := InputEventMouseButton.new()
			turn.button_index = MOUSE_BUTTON_WHEEL_DOWN
			turn.pressed = down
			turn.position = over
			turn.global_position = over
			Input.parse_input_event(turn)
		for wait in ["2 frames", "0.5 s"]:
			if wait == "2 frames":
				await get_tree().process_frame
				await get_tree().process_frame
			else:
				await get_tree().create_timer(0.5).timeout
			said.append("%s: tip \"%s\", under the mouse \"%s\"" % [wait, named.call(shop._tip_row) if shop._tip.visible else "hidden", named.call(shop._row_under(over))])
		print("prologue: shop at start: %s: the tooltip %s: %s" % [tag, "with the rule" if follows else "without the rule", "; ".join(said)])
	if had == null:
		Rules._own.erase(TIP_RULE)
	else:
		Rules._own[TIP_RULE] = had
	if shop_shot != "":
		get_viewport().get_texture().get_image().save_png("%s_%s_tip.png" % [shop_shot.trim_suffix(".png"), tag])
	sc.scroll_vertical = 0


# A press of the left mouse button on a control's middle, as the mouse sends it; some frames after.
var _shop_heard: Array = []      # the button sounds asked for since the last _shop_click
func _shop_hear(kind: String, sound: int) -> void:
	_shop_heard.append("%s %d" % [kind, sound])

func _shop_click(c: Control) -> void:
	if shop._stash != null and not shop._stash.button_sounded.is_connected(_shop_hear):
		shop._stash.button_sounded.connect(_shop_hear)
	_shop_heard.clear()
	var at: Vector2 = c.get_global_transform_with_canvas() * (c.size * 0.5)
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	Input.parse_input_event(move)
	await get_tree().process_frame
	for down in [true, false]:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = down
		press.position = at
		press.global_position = at
		Input.parse_input_event(press)
		await get_tree().process_frame
	for i in 20:
		await get_tree().process_frame
	print("prologue: shop at start: a click at %.0f, %.0f: button sounds: %s" % [at.x, at.y, ", ".join(_shop_heard) if not _shop_heard.is_empty() else "none"])


# For checks (--service-check): what a player's use of the persons of service does, without a
# picture (it runs without a window too). The hero's "interacted" is sent as when he reaches a
# clicked person; the goods are bought and sold with mouse presses on the screen's rows.
func _service_check() -> void:
	var bad := 0
	var say := func(what: String, ok: bool) -> int:
		print("service check: %s %s" % ["ok  " if ok else "FAIL", what])
		return 0 if ok else 1
	var hero = view.hero
	for i in 900:                     # the quest's last words first
		if runner == null or not is_instance_valid(runner) or not runner.talking:
			break
		await get_tree().process_frame
	var near := {}                    # category -> the nearest actor of it
	for a in view.ambient.actors:
		var cat: String = vendors.category(int(a.get("actor", -1)))
		if cat == "" or not is_instance_valid(a.node):
			continue
		if not near.has(cat) or (a.node as Node3D).position.distance_to(hero.position) < (near[cat].node as Node3D).position.distance_to(hero.position):
			near[cat] = a
	print("service check: persons of service here: %s; the list of items by type whole: %s" % [str(near.keys()), str(vendors.warm(0))])
	for cat in near:
		var a: Dictionary = near[cat]
		bad += say.call("%s %d can be used (ambient.usable)" % [cat, int(a.actor)], view.ambient.usable(a, []))
		bad += say.call("%s %d has a mark for the map and over the head (hud._service_icon)" % [cat, int(a.actor)], hud._service_icon(a) != null)
	if near.has("healer"):
		var h: Dictionary = near["healer"]
		hero.life = maxf(1.0, float(hero.life_max) * 0.25)
		inventory.use_potion()
		var charges := int(inventory.potions)
		hero.interacted.emit(h)
		await get_tree().process_frame
		bad += say.call("the healer fills the life (%.0f of %.0f) and the charges (%d -> %d of %d), with no screen" % [float(hero.life), float(hero.life_max), charges, int(inventory.potions), int(inventory.potions_max)],
			is_equal_approx(float(hero.life), float(hero.life_max)) and int(inventory.potions) == int(inventory.potions_max) and not shop.is_open())
		while runner != null and is_instance_valid(runner) and runner.talking:
			await get_tree().process_frame
	if near.has("vendor"):
		var v: Dictionary = near["vendor"]
		var from: Vector3 = hero.position
		# the player's own click: the place of the vendor's body on the screen, hero.click there,
		# the hero walks up and uses the vendor
		var body: Vector3 = (v.node as Node3D).position
		var sp = hud._to_screen(body + Vector3(0, 0, 1.0))
		var steered: bool = hero.controlled
		hero.controlled = true
		var dist: float = hero.position.distance_to(body)
		var clicked: bool = sp != null and get_viewport().get_visible_rect().has_point(sp) and hero.click(sp)
		var frames := 0
		while clicked and not shop.is_open() and frames < 900:
			frames += 1
			await get_tree().process_frame
		hero.controlled = steered
		bad += say.call("a click on the vendor at %s on the screen (%.1f m away, steering was %s) walks the hero up and opens the shop and the bag (after %d frames, %.1f m away)" % [str(sp), dist, str(steered), frames, hero.position.distance_to(body)],
			clicked and shop.is_open() and bag != null and bag.is_open())
		if not shop.is_open():        # the rest is checked all the same
			hero.position = body + Vector3(1.5, 0, 0)
			hero.interacted.emit(v)
		for i in 5:
			await get_tree().process_frame
		var rows: Array = shop._rows.get_children()
		bad += say.call("the shop shows goods (%d rows)" % rows.size(), not rows.is_empty())
		if not rows.is_empty():
			var row = rows[0]
			var inst: Dictionary = row.payload.get("instance", {})
			var price: int = vendors.price_buy(inst, int(v.actor))
			var press := func(control: Control, button: int) -> void:
				var mv := InputEventMouseMotion.new()
				mv.position = control.get_global_rect().get_center()
				mv.global_position = mv.position
				get_viewport().push_input(mv)
				var under := get_viewport().gui_get_hovered_control()
				print("service check: the mouse at %s is over %s" % [str(mv.position), str(under.get_path()) if under != null else "nothing"])
				var e := InputEventMouseButton.new()
				e.button_index = button
				e.pressed = true
				e.position = control.get_global_rect().get_center()
				e.global_position = e.position
				get_viewport().push_input(e)
			press.call(row, MOUSE_BUTTON_RIGHT)
			await get_tree().process_frame
			bad += say.call("a right press on %s (price %d) with %d gold buys nothing" % [String(inst.get("name", "?")), price, inventory.gold()], inventory.gold() >= price or shop._rows.get_child_count() == rows.size())
			inventory.add_currency(vendors.currency(int(v.actor)), price + 7)
			shop._fill()
			await get_tree().process_frame
			if shop_shot != "":           # with --shop-shot: the picture of the shop the player opened
				for i in 40:
					await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png(shop_shot)
				print("service check: picture saved: %s" % shop_shot)
			var n: int = shop._rows.get_child_count()
			press.call(shop._rows.get_child(0), MOUSE_BUTTON_RIGHT)
			await get_tree().process_frame
			await get_tree().process_frame
			bad += say.call("a right press with the gold buys it: 7 gold left (%d), one row fewer (%d -> %d)" % [inventory.gold(), n, shop._rows.get_child_count()],
				inventory.gold() == 7 and shop._rows.get_child_count() == n - 1)
			var tab: int = inventory.tab_of(inst)
			var at := -1
			var cells: Array = inventory.cells(tab)
			for i in cells.size():
				if not (cells[i] as Dictionary).is_empty() and int(cells[i].get("sno", 0)) == int(inst.get("sno", -1)):
					at = i
			var gets: int = vendors.price_sell(inst)
			# the bought thing dragged with the mouse from its cell of the bag onto the shop's first row
			var cell: Control = null
			var stack: Array = [bag]
			while not stack.is_empty():
				var node: Node = stack.pop_back()
				if node is Control and ("tab" in node) and ("index" in node) and ("slot" in node) and int(node.get("tab")) == tab and int(node.get("index")) == at and (node as Control).is_visible_in_tree():
					cell = node
				stack.append_array(node.get_children())
			if cell != null and at >= 0 and shop._rows.get_child_count() > 0:
				var a0: Vector2 = cell.get_global_rect().get_center()
				var a1: Vector2 = (shop._rows.get_child(0) as Control).get_global_rect().get_center()
				var mouse := func(pos: Vector2, pressed, moved: Vector2) -> void:
					var e: InputEvent
					if pressed == null:
						e = InputEventMouseMotion.new()
						e.relative = moved
						e.button_mask = MOUSE_BUTTON_MASK_LEFT
					else:
						e = InputEventMouseButton.new()
						e.button_index = MOUSE_BUTTON_LEFT
						e.pressed = pressed
					e.position = pos
					e.global_position = pos
					get_viewport().push_input(e)
				mouse.call(a0, true, Vector2.ZERO)
				await get_tree().process_frame
				for k in 6:
					mouse.call(a0.lerp(a1, (k + 1) / 6.0), null, (a1 - a0) / 6.0)
					await get_tree().process_frame
				var dragging: bool = get_viewport().gui_is_dragging()
				mouse.call(a1, false, Vector2.ZERO)
				await get_tree().process_frame
				await get_tree().process_frame
				bad += say.call("the thing dragged from the bag's cell %s onto the shop at %s is sold for %d (dragging %s, gold %d, buy-back %d)" % [str(a0), str(a1), gets, str(dragging), inventory.gold(), vendors.buyback.size()],
					inventory.gold() == 7 + gets and vendors.buyback.size() == 1)
				if inventory.gold() == 7 + gets:
					at = -1
			else:
				bad += say.call("the bag's cell of the bought thing is on the screen (tab %d, cell %d)" % [tab, at], false)
			if at >= 0:
				bad += say.call("the bought thing is sold back for %d (it was bought for %d)" % [gets, price], at >= 0 and vendors.sell(int(v.actor), inventory, tab, at) == "" and inventory.gold() == 7 + gets and gets < price)
		hero.position += Vector3(float(vendors.service(int(v.actor)).get("reach", 2.5)) + 6.0, 0, 0)
		for i in 5:
			await get_tree().process_frame
		bad += say.call("walking away closes the shop and the bag", not shop.is_open() and not bag.is_open())
		hero.position = from
	print("service check: %d failed" % bad)


# OURS. What the windows of service read ahead (their records, 100 MB of memory and more with the
# pictures, most of it the craftsmen's: that part waits for a craftsman) is read when the hero comes within "vendors.ahead_reach" m of a person or a chest of
# service, not from the start (0: from the start). And while memory is short (less free than
# "memory.windows_free" MB), what no window shows and nobody asked for in "memory.windows_keep" s is
# let go: the dialogs' records and the sheets of pictures. The shops' own sheets stay while one of
# service is near, and are read again on the worker when the hero comes back.
# The speaker (ActorDefinition.ptVOData[].snoSpeaker) of a person, -1 when not known.
func _speaker_of(actor: int) -> int:
	return int(view.ambient._facts(actor).get("speaker", -1)) if view != null and view.ambient != null else -1


# What the persons of service who stand in the scene say, and the goods the shops will show, read
# before they are asked for: a conversation (its record is one for all persons, a third of a second:
# quest_runner.gd read_talk) or one shop's goods per job. True when a job was given.
# OURS: the reading ahead as a whole.
const TALK_EVENTS := ["greeting", "goodbye", "bought", "sold", "buyback", "crafted", "salvaged"]
var _goods_read := {}            # "actor:level:class:seed" -> true
func _service_ahead() -> bool:
	if view.ambient == null or inventory == null or not Game.worker_free():
		return false
	var asked := {}                  # conversation -> {speaker: true}
	var first := -1
	for a in view.ambient.actors:
		var actor := int(a.get("actor", -1))
		if not is_instance_valid(a.node) or not vendors.knows_service(actor) or not (vendors.category(actor) in ["vendor", "crafter", "healer"]):
			continue
		var speaker := _speaker_of(actor)
		if speaker <= 0:
			continue
		for i in TALK_EVENTS.size():
			var conv: int = vendors.talk(actor, TALK_EVENTS[i])
			if conv > 0 and not QuestRunner.talk_kept(conv, speaker):
				if not asked.has(conv):
					asked[conv] = {"at": i, "speakers": {}}
				asked[conv].speakers[speaker] = true
				if first < 0 or i < int(asked[first].at):
					first = conv
	var st = Game.storage
	if first > 0:
		var who: Array = asked[first].speakers.keys()
		return Game.run(func(): return QuestRunner.read_talk(st, first, who), func(r):
			QuestRunner.keep_talk(first, r)
			print("prologue: the words of %d persons of service read ahead (conversation %d)" % [who.size(), first]))
	if UiStash.to_adopt():
		return false
	var lv: int = shop._level()              # as the window will ask
	var cls: int = shop._class()
	var reach := Rules.num("vendors.ahead_reach", 45.0)
	for a in view.ambient.actors:
		var actor := int(a.get("actor", -1))
		if not is_instance_valid(a.node) or not vendors.knows_service(actor) or vendors.category(actor) != "vendor" \
				or (reach > 0.0 and (a.node as Node3D).position.distance_to(view.hero.position) > reach):
			continue
		var seed: int = vendors.restock_seed(actor)
		var key := "%d:%d:%d:%d" % [actor, lv, cls, seed]
		if _goods_read.has(key):
			continue
		var v = vendors
		var female := bool(shop.hero.get("female", false))
		return Game.run(func():
			return UiStash.read_again(st, UiStash.not_read(v.read_goods(actor, lv, cls, female, seed)), 1 << 30),
			func(_r): _goods_read[key] = true)
	return false


func _look_for_service(dt: float) -> void:
	_shops_look -= dt
	if _shops_look > 0.0 or _loading != null or view == null or view.hero == null:
		return
	_shops_look = 0.5
	var reach := Rules.num("vendors.ahead_reach", 45.0)
	var all := reach <= 0.0 or shop_open != ""
	var crafter: bool = all or (shop != null and shop.is_open() and vendors.category(int(shop.actor)) == "crafter")
	_shops_near = all or (shop != null and shop.is_open())
	if not all and view.ambient != null:
		for a in view.ambient.actors:
			if is_instance_valid(a.node) and (a.node as Node3D).position.distance_to(view.hero.position) <= reach \
					and view.ambient.offers_service(a):
				var cat: String = vendors.category(int(a.actor))
				_shops_near = _shops_near or cat in ["vendor", "crafter", "stash"]
				crafter = crafter or cat == "crafter"
	if (_shops_near and not _shops_wanted) or (crafter and not _crafters_wanted):
		_shops_from = Time.get_ticks_msec()
		_shops_wanted = true
		_crafters_wanted = _crafters_wanted or crafter
	if _shops_near and _vendors_ready and shop != null and not shop.is_open() and not UiStash.to_adopt() and Game.worker_free():
		var again: Array = []
		for id in UiStash.sheets():
			if UiDialog.sheet_kept(int(id)) == null:
				again.append(id)
		if not again.is_empty():
			var st = Game.storage
			_shops_look = 0.0
			Game.run(func(): return UiStash.read_again(st, again, Rules.whole("vendors.warm_job_usec", 40000)), func(_r): pass)
			return
	if _shops_near and _vendors_ready and shop != null and not shop.is_open() and _service_ahead():
		return
	if float(OS.get_memory_info().get("free", INF)) >= Rules.num("memory.windows_free", 1500.0) * 1048576.0 or (shop != null and shop.is_open()) or Game.busy:
		return
	var keep := int(Rules.num("memory.windows_keep", 60.0) * 1000.0)
	if shop != null and not _shops_near:
		shop.let_go_pictures()
	var records := UiDialog.let_go_records(keep)
	var sheets := UiDialog.let_go_sheets(keep, UiStash.sheets() if _shops_near else {})
	if records + int(sheets[0]) > 0:
		print("prologue: memory is short: %d dialogs' records and %d sheets of pictures (%.1f MB) no window shows let go, %d sheets left; %d read again so far" % [
			records, sheets[0], sheets[1], sheets[2], UiDialog.sheets_again])


const SUB_OVER_BAR := 0.2
# The HUD (minimap, objective tracker) stands only while the player steers: not over a cutscene.
# The walk grid drawn on the ground (walk_view.gd), for checks.
var _walk_view_asked := false
var _walk_view: MeshInstance3D = null

func _walk_view_tick(dt: float) -> void:
	if not _walk_view_asked and not Rules.flag("debug.walk_view", false) and _walk_view == null:
		return
	if view == null or not is_instance_valid(view) or view.hero == null or view.world == null:
		return
	if _walk_view == null or not is_instance_valid(_walk_view):
		_walk_view = preload("res://viewer/walk_view.gd").new()
		_walk_view.asked = _walk_view_asked
		view.world.add_child(_walk_view)
	_walk_view.tick(dt, Game.storage, view.hero)


func _process(_dt: float) -> void:
	_walk_view_tick(_dt)
	_world_watch(_dt)
	if not _weather_fogs.is_empty() and view != null and is_instance_valid(view) and view.hero != null and is_instance_valid(view.hero):
		var seen = view.hero.get("observed")
		if seen is Dictionary and not (seen as Dictionary).is_empty():
			Weather.fog_seen(view, _weather_fogs, float(seen.fog_start), float(seen.fog_exponent))
	_weather_doors(_dt)
	_weather_turns(_dt)
	_devices_tick(_dt)
	states.tick(_dt)
	_watch_facts(_dt)
	if ground != null and view != null and is_instance_valid(view.get("ambient")) and view.get("combat") != null:
		ground.ambient = view.ambient
		ground.combat = view.combat
		if ground.font == null and Game.worker_free() and bag != null and bag.get("dlg") != null:
			ground.font = bag.dlg.font(bag.FONT)
		view.ambient.ground = ground
		ground.tick(_dt, view.get("hero"))
	if vendors != null:
		vendors.tick(_dt)   # the clock the shops' goods change by
		# What the first shop reads (the list of items by type, the pools, a thing of each kind
		# described) is read ahead on the worker, a part per job, whenever no other job runs and
		# no loading screen stands: never on this thread beside a job.
		_look_for_service(_dt)
		if ((_shops_wanted and not _vendors_ready) or (_crafters_wanted and not _crafters_ready)) and Game.worker_free() and _loading == null and (shop == null or not shop.is_open()) and view != null and view.hero != null and inventory != null:
			var lv := int(view.hero.level)
			var cls := int(inventory.class_sno)
			var v = vendors
			var crafters := _crafters_wanted
			var pictures = shop.ui if shop != null else null   # the SwUi with its frames built
			Game.run(func():
				if not v.warm(Rules.whole("vendors.warm_job_usec", 40000)):
					return false
				# the chest's window: its records, sheets of pictures and plates, a part per job
				if not UiStash.read_ahead(v.storage, pictures, Rules.whole("vendors.warm_job_usec", 40000)):
					return false
				if not v.prime(lv, cls, Rules.whole("vendors.warm_job_usec", 40000), crafters):
					return false
				if not crafters:
					return true
				# the sheets of the craftsmen's tab pictures
				if not UiStash.read_sheets(v.storage, pictures, v.tab_pictures(), Rules.whole("vendors.warm_job_usec", 40000)):
					return false
				# the craftsmen's tab panels: their dialogs, pictures and plates
				return UiStash.read_panels(v.storage, pictures, v.tab_panels(), Rules.whole("vendors.warm_job_usec", 40000)),
				func(r):
					if bool(r):
						_vendors_ready = true
						_crafters_ready = _crafters_ready or crafters
						if shop != null and is_instance_valid(shop):
							shop.crafters_read = _crafters_ready
						print("prologue: the shops' records and pictures read%s, %d ms since one came near" % [", the craftsmen's too" if crafters else "", Time.get_ticks_msec() - _shops_from]))
		# what the shops' reading ahead left as images becomes textures, a sheet per frame
		if _vendors_ready and shop != null and UiStash.to_adopt() and _loading == null and not shop.is_open():
			shop.take_read_ahead(Rules.whole("vendors.adopt_frame_usec", 3000))
		# the names of the persons of service met since (the first text of a record costs most of
		# a second): read on the worker, so a window opens without waiting for them
		if (_vendors_ready or not _shops_wanted) and _loading == null and vendors.names_todo() > 0 and (shop == null or not shop.is_open()) and not Game.busy:
			var named = vendors
			Game.run(func():
				named.read_names()
				return true,
				func(_r): pass)
		_shop_at_start()
	# a cutscene plays its own music and voices: the area's sound and the steps are silent meanwhile
	var in_igc: bool = igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing"))
	if in_igc:
		_igc_pending = false   # its first frame is here
	# for checks (--rise-check): what the screen shows while a cutscene is awaited with no loading picture
	if _igc_pending and _loading == null:
		_gap_frames += 1
		if _gap_frames == 20:
			# (the option is read here: its own reading comes with the cutscene's start)
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--rise-check="):
					var gap_png := "%s_gap.png" % a.trim_prefix("--rise-check=").split(",")[0]
					get_viewport().get_texture().get_image().save_png(gap_png)
					print("prologue: rise check: 20 frames without a loading picture before the cutscene: picture %s" % gap_png)
	in_igc = in_igc or _igc_pending   # nor while one is asked for and not playing yet
	in_igc = in_igc or _loading != null   # nor under a loading screen (the world is not standing yet)
	if view != null and view.get("area_sound") != null and is_instance_valid(view.area_sound):
		view.area_sound.muted = in_igc
		if not (igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing"))):
			view.area_sound.cutscene_music = -1   # the cutscene is over: its music gives way
		if view.get("step_sound") != null and is_instance_valid(view.step_sound):
			view.step_sound.muted = in_igc
	if hud != null and is_instance_valid(hud):
		hud.visible = not (igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing")) and not (talk != null and talk.panel_open)
		# a cutscene closes the bag and the shop
		if igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing"):
			if shop != null and shop.is_open():
				shop.close()
			if bag != null and bag.is_open():
				bag.close()
		if talk != null:
			talk.visible = not (igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing"))
			talk.log_covered = shop != null and is_instance_valid(shop) and shop.is_open()   # the shop's goods stand there
		# ours: over the bottom bar (the ActionBar's template is 505 of the 1200 design rows high,
		# its standing parts the lowest SUB_OVER_BAR of the screen) the subtitle stands higher
		if subtitle != null and hud.get("bar_root") != null:
			var vh := float(get_viewport().get_visible_rect().size.y)
			subtitle.offset_bottom = -(vh * SUB_OVER_BAR if hud.visible else 90.0)
			subtitle.offset_top = subtitle.offset_bottom - subtitle.size.y


# The area's name over the minimap: the level area's own name text, else its fog of war's
# szUITextName (HYPOTHESIS: the label the game shows there; the game's picture shows the zone).
func _area_name() -> String:
	var la := int(plan.get("level_area", -1))
	if la <= 0:
		return ""
	var s: String = Game.storage.text(la, "Name")
	print("prologue: area name of %d: \"%s\"" % [la, s])
	if s != "":
		return s
	var r = JSON.parse_string(Game.storage.record_json(la))
	if r is Dictionary and r.get("snoFogOfWar") is Dictionary:
		var f = JSON.parse_string(Game.storage.record_json(int(r.snoFogOfWar.sno)))
		if f is Dictionary:
			print("prologue: fog of war %s: %s" % [r.snoFogOfWar.get("name", "?"), f.get("szUITextName", "")])
			var key := String(f.get("szUITextName", ""))
			if key != "":
				return key
	return ""


# The weather of a part of the story. No record names it (0 records point to
# weather_FracturedPeaks_prologue, a night at every hour with its own snowfall: the server sets it),
# so ours, by the names: while the quest's name holds STORY_WORDS' word, the weather named as the
# level area's with that word added ("weather_FracturedPeaks_Cave" -> "..._Cave_prologue"), or as
# its region's ("weather_FracturedPeaks_Nevesk" -> "weather_FracturedPeaks_prologue").
const STORY_WORDS := ["prologue"]   # ours
const WEATHER_GROUP := 47
static var _weather_names := {}      # (the worker's alone)
static func _story_weather(quest_id: int, sno: int, wname: String) -> int:
	var qn := String(Game.storage.sno_info(quest_id).get("name", "")).to_lower()
	for word in STORY_WORDS:
		if not qn.contains(word):
			continue
		_weather_names_read()
		var parts := wname.split("_")
		var tries := [wname + "_" + word]
		if parts.size() >= 2:
			tries.append(parts[0] + "_" + parts[1] + "_" + word)
		for t in tries:
			if _weather_names.has(String(t).to_lower()):
				return int(_weather_names[String(t).to_lower()])
	return sno


# The weather of a level area (snoWeather), else of its world (WorldDefinition.tEnvironment.snoWeather), as the
# quest has it: {"sno", "name"}, {} for none. Worker: it and all Weather.read asks are read and kept.
static var _weather_facts := {}      # [level area, world, quest, a weather volume's, one over it] -> that
static var _weather_lock := Mutex.new()
# A world of tiles that names none, or the default one (674 of the 718), has the light of its tiles' set: HYPOTHESIS by the
# names, "Tileset_Ancients_Blood" (SceneDefinition.snoAudioContext) -> "weather_dungeon_ancients_blood". The set most of
# its tiles belong to counts; a set without a weather of its own takes that of the shorter name ("..._cave_root" ->
# "..._cave"), then of a dungeon in general.
const DEFAULT_WEATHER := "weather_default"
const TILES_WEATHER := "weather_dungeon_"
const ANY_TILES_WEATHER := "weather_dungeonbase_x1_physical"
# OURS: the sets whose weather is named otherwise, picked by the words of its name (or by a world of that set which names
# one: DGN_Step_BetrayersRow has weather_DrySteppes_physical).
const TILES_WEATHER_BY_HAND := {
	"protodun_south": "weather_dungeon_produn_south", "x1_dungeon_cavebug": "weather_dungeon_cave_bug_base",
	"dgn_sewers_kurast": "weather_dungeon_sewers_kurast", "zigin_kurast": "weather_dungeon_zigin_interior",
	"zigout_naha": "weather_zigout_naha_physical_densejungle_rain_drlg", "raid_khazra": "weather_dungeon_khazra_war",
	"sightless_skovos": "weather_dungeon_sightless_skovos_player", "sightless_mephisto_skovos": "weather_dungeon_sightless_skovos_mephisto",
	"askari_city": "weather_dungeon_askari_city_physical", "zak_palace": "weather_zak_palace_pristine",
	"firstborn_coral": "weather_skov_firstborn_coral_natural", "firstborn_lava_standard": "weather_firstborn_lava_underground",
	"river_lava_standard": "weather_skov_skartara_dungeon_riverlava", "river_skovos": "weather_skov_philios_physical",
	"forest_skovos": "weather_skov_lycander_physical", "scos_rockypine": "weather_scosglen_rockypine",
	"frac_pine": "weather_fracturedpeaks_taiga_fracpine", "kehj_oasis": "weather_kehjistan_oasis",
	"hawe_swamp": "weather_hawezar_bog_swamp", "teg_savanna": "weather_teganzesavanna_physical",
	"step_grassland": "weather_drysteppes_physical", "step_city": "weather_drysteppes_physical", "step_canyon": "weather_drysteppes_physical",
}
static func _tiles_weather(chunks: Array) -> int:
	var count := {}
	for c in chunks:
		var sc = JSON.parse_string(Game.storage.record_json(int(c.scene) & 0xFFFFFF))
		var a = sc.get("snoAudioContext") if sc is Dictionary else null
		if a is Dictionary and String(a.get("name", "")) != "":
			var n := String(a.name).to_lower()
			n = n.substr(n.find("tileset_") + 8) if n.contains("tileset_") else n
			count[n] = int(count.get(n, 0)) + 1
	var sets := count.keys()
	sets.sort_custom(func(a, b): return count[a] > count[b] or (count[a] == count[b] and a < b))
	_weather_names_read()
	for n in sets:
		var found := _named_weather(n)
		if found > 0:
			return found
	return int(_weather_names.get(ANY_TILES_WEATHER, 0))


static func _named_weather(tile_set: String) -> int:
	var by_hand := int(_weather_names.get(String(TILES_WEATHER_BY_HAND.get(tile_set, "")), 0))
	if by_hand > 0:
		return by_hand
	var parts := tile_set.split("_")
	while not parts.is_empty():
		var whole := "_".join(parts)
		for n in [whole, whole.replace("ancients_", "ancient_"), whole.trim_prefix("protodun_")]:
			if _weather_names.has(TILES_WEATHER + n):
				return int(_weather_names[TILES_WEATHER + n])
		parts.remove_at(parts.size() - 1)
	return 0


static func _weather_names_read() -> void:
	if _weather_names.is_empty():
		for e in Game.storage.toc_entries(WEATHER_GROUP):
			_weather_names[String(e.name).to_lower()] = int(e.id)


static func _weather_learn(la_id: int, world: int, quest_id: int, chunks := [], inside := -1, above := -1) -> void:
	var la = JSON.parse_string(Game.storage.record_json(la_id)) if la_id > 0 else null
	if inside > 0:
		la = {"snoWeather": {"sno": inside, "name": String(Game.storage.sno_info(inside).get("name", ""))}}
	if not (la is Dictionary and la.get("snoWeather") is Dictionary) and world > 0:
		var wr = JSON.parse_string(Game.storage.record_json(world))
		la = wr.get("tEnvironment") if wr is Dictionary else null
		var named = la.get("snoWeather") if la is Dictionary else null
		if not chunks.is_empty() and (not (named is Dictionary) or String(named.get("name", "")).to_lower() == DEFAULT_WEATHER):
			var of := _tiles_weather(chunks)
			if of > 0:
				la = {"snoWeather": {"sno": of, "name": String(Game.storage.sno_info(of).get("name", ""))}}
	var got := {}
	if la is Dictionary and la.get("snoWeather") is Dictionary:
		var sno := _story_weather(quest_id, int(la.snoWeather.sno), String(la.snoWeather.get("name", "")))
		got = {"sno": sno, "name": String(Game.storage.sno_info(sno).get("name", "?")), "under": -1}
		if above > 0:
			got = {"sno": above, "name": "%s over %s" % [Game.storage.sno_info(above).get("name", "?"), got.name], "under": sno}
		Weather.read(Game.storage, int(got.sno), 0.0, int(got.under))
		WeatherSky.learn_world(Game.storage, world)
	_weather_lock.lock()
	_weather_facts[[la_id, world, quest_id, inside, above]] = got
	_weather_lock.unlock()


# Play's light: the level area's weather (snoWeather) at the time of day (weather.gd), again every
# WEATHER_EVERY s (night falls at 18:00); not while a cutscene plays its own weather.
var _weather_fogs := {}
func _weather_tick() -> void:
	if not is_inside_tree():
		return
	get_tree().create_timer(WEATHER_EVERY).timeout.connect(_weather_tick)
	if view == null or (igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing")):
		return
	_weather_now()


# The weather's light is put on under the loading picture, in every world the hero comes to. What is read ahead with the
# quest's plan is the weather of the area the quest names; in the area a saved hero stands in, or in a world of tiles, it
# was asked for only once the picture had gone, waited 13 to 23 s behind the panels' and the pictures' reading, and until
# then the world stood in the viewer's own light, with no fog. Read here, not by a job: in the worker's one free moment
# (its next job is taken in the same frame); those who go with the hero are read in the same turn, after it.
func _weather_stands() -> void:
	while Game.busy:
		Game.wanted = true
		await Game.first_turn
	if view == null or not is_instance_valid(view):
		return
	var of := _weather_place()
	if _weather_known(of) == null:
		_weather_learn(of[0], of[1], of[2], tiles.get("chunks", []), of[3], of[4])
	_weather_now()


static func _weather_known(of: Array):
	_weather_lock.lock()
	var known = _weather_facts.get(of)
	_weather_lock.unlock()
	return known


# Whose weather it is: [level area, world, quest, the weather of the inside he is in (MarkerWeatherVolumeData) or -1, one that lies over the place's own or -1]. An area that names none has its world's, in a world of a fixed layout too:
# Hell's areas (1089106, 1089080 of world 579397) name none, and Hell stood in the viewer's own light, with no fog.
func _weather_place() -> Array:
	var la_id := int(plan.get("level_area", -1))
	var world := int(tiles.world) if not tiles.is_empty() else int(plan.get("world", -1))
	# in the open world: of the area he stands in (a quest may name none: 535877)
	if tiles.is_empty() and view.hero != null and is_instance_valid(view.hero) and view.area_sound != null and is_instance_valid(view.area_sound):
		var here := int(view.area_sound.area_at((view.hero as Node3D).position))
		if here > 0:
			la_id = here
	var inside := _weather_inside()
	return [la_id, world, int(quest), inside, _weather_above(la_id) if inside <= 0 else -1]


# Under a roof the volume's own weather holds (weather_scosglen_physical_interior: no rain, no wet floor).
func _weather_inside() -> int:
	if not Rules.flag("picture.weather_inside", true) or view == null or not is_instance_valid(view) or view.hero == null or not is_instance_valid(view.hero) \
			or view.area_sound == null or not is_instance_valid(view.area_sound):
		return -1
	return int(view.area_sound.weather_at((view.hero as Node3D).position))


# The Helltide's (world_events.gd), over the one of area `la_id`.
func _weather_above(la_id: int) -> int:
	return int(side_play.great.sky(la_id)) if side_play != null and side_play.great != null else -1


var _inside_wait := 0.0
func _weather_doors(dt: float) -> void:
	_inside_wait -= dt
	if _inside_wait > 0.0 or _weather_of.size() < 5 or igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing"):
		return
	_inside_wait = 0.5      # ours
	if _weather_inside() != int(_weather_of[3]) or int(_weather_of[3]) <= 0 and _weather_above(int(_weather_of[0])) != int(_weather_of[4]):
		_weather_now()


# The weather that lies on the world, whose it is and in which view. Another area's comes over it as its record says
# (weather.gd turned), not at once (rule picture.weather_turn); WEATHER_STEP s a step, ours.
const WEATHER_STEP := 0.05
var _weather_from := {}      # the one it goes over from ({}: none comes), to which, for how long, and since the last step
var _weather_to := {}
var _weather_since := 0.0
var _weather_wait := 0.0
var _weather_on := {}
var _weather_of := []
var _weather_view := 0


func _weather_turns(dt: float) -> void:
	if _weather_from.is_empty() or view == null or not is_instance_valid(view) or _weather_view != view.get_instance_id():
		return
	_weather_since += dt
	_weather_wait -= dt
	if _weather_wait > 0.0:
		return
	_weather_wait = WEATHER_STEP
	var share := Weather.turned(float(_weather_to.get("approach", 1.0)), _weather_since)
	_weather_lay(Weather.mix(_weather_from, _weather_to, share))
	if share >= 1.0:
		_weather_from = {}


func _weather_lay(w: Dictionary) -> void:
	if view == null or not is_instance_valid(view) or igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing"):
		return
	_weather_on = w
	Weather.apply(view, w, _weather_fogs)
	Weather.hero_light(view.hero, w)


func _weather_now() -> void:
	if view == null or not is_instance_valid(view):
		return
	var of := _weather_place()
	var chunks: Array = tiles.get("chunks", [])
	var known = _weather_known(of)
	if known == null:
		_flakes = {}
		# not read yet: the worker reads it, now or in its first free turn (told of its end with all the others, the
		# weather found it taken again each time), then it is put on
		if not Game.run(func(): _weather_learn(of[0], of[1], of[2], chunks, of[3], of[4]), func(_r): _weather_again()):
			Game.wanted = true
			if not Game.first_turn.is_connected(_weather_again):
				Game.first_turn.connect(_weather_again, CONNECT_ONE_SHOT)
		return
	if (known as Dictionary).is_empty():
		return
	var tod := Weather.time_of_day()
	var w := Weather.read(Game.storage, int(known.sno), tod, int(known.under))
	w["underground"] = not tiles.is_empty()
	w["world"] = of[1]
	var other: bool = not _weather_on.is_empty() and _weather_view == view.get_instance_id() and _weather_of != of
	var turning: bool = _weather_view == view.get_instance_id() and not _weather_from.is_empty()
	_weather_to = w
	if other and Rules.flag("picture.weather_turn", true):
		_weather_from = _weather_on
		_weather_since = 0.0
	elif not (turning and _weather_of == of):      # (the clock went on while it comes: it goes on towards the new values)
		_weather_from = {}
		_weather_lay(w)
	_weather_of = of
	_weather_view = view.get_instance_id()
	_flakes = {} if Weather.particles(view, w) else w
	if not _flakes.is_empty() and not Game.busy_changed.is_connected(_weather_turn):
		Game.busy_changed.connect(_weather_turn)
	print("prologue: weather %s at %02d:%02d: sun x%.1f, fog %s, hero light %.0f" % [known.name,
		int(tod * 24.0), int(fposmod(tod * 1440.0, 60.0)), float(w.get("sun_intensity", 0.0)), w.get("fog_color"), float(w.get("hero_intensity", 0.0))])


var _flakes := {}      # the weather whose particles wait for the worker's job to end
func _weather_turn(on: bool) -> void:
	if on:
		return
	Game.busy_changed.disconnect(_weather_turn)
	if not _flakes.is_empty() and is_instance_valid(view):
		if Weather.particles(view, _flakes):
			_flakes = {}
		else:
			Game.busy_changed.connect(_weather_turn)      # another job has begun already


func _weather_again() -> void:
	if is_inside_tree() and not (igc_player != null and is_instance_valid(igc_player) and igc_player.get("playing")):
		_weather_now()


# The quest of `plan` with a new runner; `first`: the world was just loaded (its props become
# obstacles, the opening cutscene may play).
func _run_quest(first := false) -> void:
	var hero = view.hero
	var t: Dictionary = plan.get("texts", {})
	# the talks heard go on from the quest before (ours: quest_runner.gd `heard`)
	var heard_before: Dictionary = runner.heard.duplicate() if runner != null and is_instance_valid(runner) else {}
	var book_before: Dictionary = runner.book if runner != null and is_instance_valid(runner) else {}   # the hero's quest book (quest_ledger.gd)
	if _zone_marks_of == view.get_instance_id() and tiles.is_empty() and plan.get("markers") is Dictionary:
		(plan.markers as Dictionary).merge(_zone_marks)
	if population != null and is_instance_valid(population):
		population._zones_met.clear()     # a new quest: other layers' conditions may hold now
	if side_play == null:
		side_play = preload("res://viewer/side_play.gd").new()
		side_play.play = self
		add_child(side_play)
	runner = QuestRunner.new()
	ActorFields.waits = _waits_for
	runner.heard = heard_before
	runner.book = book_before
	runner.inventory = inventory   # a quest's reward: gold and the item
	runner.items = items
	runner.auto = auto
	runner.female = female or _actor_name(int(view.play_actor)).ends_with("F")
	runner.hero_class = _class_tag(int(view.play_actor))
	runner.vendors = vendors
	runner.shop = shop
	runner.quest_id = int(quest)
	if not _carried.is_empty():   # a change of world within the quest: it goes on where it stood (before the file's: the book is taken once)
		runner.from_save(_carried)
		_carried = {}
	var tq := Time.get_ticks_usec()
	SaveGame.attach("quests", runner)   # a continued game: the phase it stood at (the runner takes its own quest's only)
	tq = Game.slow("prologue: the quest's save", tq)
	runner.world = int(plan.get("world", -1))
	runner.outer_world = int(came_from.get("world", -1))
	runner.outer_markers = (came_from.plan as Dictionary).get("markers", {}) if came_from.get("plan") is Dictionary else {}
	runner.area_spots = {}
	for v in tiles.get("areas", []):
		if not runner.area_spots.has(int(v.level_area)):
			runner.area_spots[int(v.level_area)] = v.position
	runner.areas_now = _areas_in.duplicate()
	runner.tile_end = tiles.get("end", Vector3.INF)
	runner.tile_areas = null if tiles.is_empty() else (tiles.get("areas", []) as Array).map(func(a): return int(a.level_area))
	runner.offers = side_play
	if hud != null:
		hud.side_play = side_play
	runner.area_ground = _area_ground
	runner.area_way = _area_way
	runner.areas_watched = view.get("area_sound") != null and is_instance_valid(view.area_sound)
	runner.progress = _progress
	runner.more_facts = func(): return PlayFacts.of(self)
	runner.zones = func():
		var out := []
		for a in (runner.areas_now if population != null and is_instance_valid(population) else []):
			out.append_array(population._zones_of.get(int(a), []))
		return out
	runner.world_wanted.connect(_on_world_wanted)
	runner.monster_wanted.connect(_on_monster_wanted)
	runner.boss_wanted.connect(_on_boss_wanted)
	_foe_asked = {}
	runner.foe_place_wanted.connect(_foe_place)
	runner.foe_fell.connect(_on_foe_fell)
	if view.ambient != null:
		view.ambient.brings_back = func(who: int, when: float): return runner != null and is_instance_valid(runner) and runner.asks_death_of(who, when)
		if not view.ambient.still_felled.is_connected(_on_still_felled):
			view.ambient.still_felled.connect(_on_still_felled)
	runner.thing_wanted.connect(func(actor, at): view.place_foe(actor, at, 0, Callable()))
	runner.groups_wanted.connect(_on_groups_wanted)
	runner.encounter_wanted.connect(_on_encounter_wanted)
	runner.escort_wanted.connect(func(actor, at, done): view.put_escort(actor, at, done))
	runner.linked_wanted.connect(func(ms, at, ids): view.put_linked(ms, at, ids))
	_encounters = []
	if SaveGame.current != "":
		runner.hero_name = String(SaveGame.part("hero").get("name", ""))
	# the hero's life at his level (stats.gd)
	if "life_max" in hero and float(hero.life_max) <= 0.0:
		var st = view.combat.stats if view.get("combat") != null else load("res://viewer/stats.gd").new(Game.storage)   # the fight's, read already
		hero.life_max = st.player_life(int(hero.level))   # (what he wears is counted by combat.gd worn_changed)
		hero.life = hero.life_max
		if "saved_life" in hero and float(hero.saved_life) > 0.0:   # a continued game's
			hero.life = minf(float(hero.saved_life), hero.life_max)
		print("prologue: hero life %.0f at level %d" % [hero.life_max, int(hero.level)])
	tq = Game.slow("prologue: the hero's life", tq)
	add_child(runner)
	if _followers == null:
		_followers = preload("res://viewer/followers.gd").new()
		_followers.play = self
		add_child(_followers)
		var kept = preload("res://viewer/quest_doors.gd").new()
		kept.play = self
		add_child(kept)
		_barriers = preload("res://viewer/quest_barriers.gd").new()
		_barriers.play = self
		add_child(_barriers)
	var title := String(t.get("Name", "Prolog"))
	if hud != null:
		hud.goal_from = runner   # the objective's place on the minimap
	runner.phase_changed.connect(func(_uid, head):
		var ts := Time.get_ticks_usec()
		objective.text = "%s\n• %s" % [Game.shown_text(title), Game.shown_text(head)]
		if hud != null:
			hud.set_quest(title, head)
		Game.slow("phase: the tracker's entry", ts))
	runner.progressed.connect(func(head):
		objective.text = "%s\n• %s" % [Game.shown_text(title), Game.shown_text(head)]
		if hud != null:
			hud.set_quest(title, head))
	runner.sign_read.connect(func(node, text):
		if hud == null:
			return
		if sign_panel == null or not is_instance_valid(sign_panel):
			sign_panel = SignPanel.new()
			hud.get_parent().add_child(sign_panel)   # over the bars
		sign_panel.hero = view.hero
		sign_panel.show_sign(Game.storage, hud.ui, node, text))
	runner.phase_changed.connect(_on_phase)
	runner.counted.connect(_on_counted)
	runner.phase_changed.connect(func(_uid, _head): _autosave.call_deferred("quest phase"))
	# QuestPhase.snoAudioContext: the phase's own audio context (area_sound.gd, source 1)
	runner.phase_changed.connect(func(uid, _head):
		if view != null and view.get("area_sound") != null and is_instance_valid(view.area_sound):
			var ph = runner.phases.get(uid)
			var ctx = ph.get("snoAudioContext") if ph is Dictionary else null
			view.area_sound.override_context = int(ctx.sno) if ctx is Dictionary else -1)
	runner.cutscene.connect(func(eg):
		if eg in played_igcs:   # a continued game: played before the save
			runner.cutscene_done(eg)
		else:
			_play_igc(eg, func():
				_film_ended = Time.get_ticks_msec()
				runner.cutscene_done(eg)))
	runner.finished.connect(func():
		objective.text = "%s\n✓" % title
		if hud != null:
			hud.set_quest("", ""))
	if service_check and first:
		runner.finished.connect(func():
			await _service_check()
			get_tree().quit(), CONNECT_ONE_SHOT)
	if shop_shot != "" and first and not service_check and not _shop_open_asked:
		runner.finished.connect(func():
			await _shop_picture()
			get_tree().quit(), CONNECT_ONE_SHOT)
	if talk_shots != "" and first:
		# the next quest would walk the hero away: the run ends with the pictures
		# and with pictures of the quest's own talks while they run; after the pictures the chain
		# goes on (the run ends by --quit-after), with a picture now and then: the log after a reload
		load("res://viewer/checks/talk_pictures.gd").during(self, talk_shots)
		runner.finished.connect(func():
			await load("res://viewer/checks/talk_pictures.gd").run(self, talk_shots)
			load("res://viewer/checks/talk_pictures.gd").later(self, talk_shots)
			_next_quest(), CONNECT_ONE_SHOT)
	elif not (service_check and first):   # the service check stays in this quest's world too
		runner.finished.connect(_next_quest, CONNECT_ONE_SHOT)
	runner.line.connect(func(who, text):
		if talk == null:
			subtitle.text = Game.shown_text(("%s: %s" % [who, text]) if who != "" else text))
	runner.said.connect(func(kind, who, text, at):
		if talk != null:
			talk.say(kind, who, text, at))
	runner.fade.connect(func(out_s, hold, back_s):
		if talk != null:
			talk.fade(out_s, hold, back_s))
	# the line's voice, and the music down under it (area_sound.gd say_line, voice_lines.gd)
	runner.line_voice.connect(func(c, n, how):
		if view != null and view.get("area_sound") != null and is_instance_valid(view.area_sound):
			view.area_sound.say_line(c, n, how))
	runner.audio_state.connect(func(group, value):
		if view != null and view.get("area_sound") != null and is_instance_valid(view.area_sound):
			view.area_sound.set_audio_state(group, value))
	if talks == null:
		talks = Talks.new(Game.storage)
		var ask := [Callable()]
		ask[0] = func(is_busy: bool):
			if not is_busy and talks.start(Game.run) and Game.busy_changed.is_connected(ask[0]):
				Game.busy_changed.disconnect(ask[0])
		Game.busy_changed.connect(ask[0])
		ask[0].call(Game.busy)
	tq = Game.slow("prologue: the talks", tq)
	runner.talks = talks
	if view.ambient != null:
		view.ambient.talks = talks
	runner.choices.connect(func(who, labels, convs):
		if talk != null:
			talk.choose(who, labels, func(i): runner.pick(int(convs[i]))))
	if igc < 0 and quest == FIRST_QUEST:
		igc = OPENING_IGC
	if igc in played_igcs:
		igc = 0
	var begin := func():
		runner.setup(Game.storage, hero, plan.record, t, plan.markers)
		runner.side = load("res://viewer/side_quests.gd").new()
		runner.add_child(runner.side)
		runner.side.attach(runner)
		_read_smalls()
		_world_stands()
	if not first:
		Game.storage.set_quest_progress(_progress(-1))
		if view != null and is_instance_valid(view) and view.has_method("conditions_changed"):
			view.conditions_changed()
		begin.call()
		return
	var cut := igc
	igc = 0   # a cutscene plays once: a later reload (the next quest elsewhere) does not repeat it
	_opening_cut = cut if quest == FIRST_QUEST else 0   # the cutscene before the first quest (hero_rise.gd)
	_igc_pending = cut > 0
	# deferred: _opening goes on from here (the loading picture, the weather) before the quest starts
	(func():
		if cut > 0:
			_play_igc(cut, begin)
		else:
			begin.call()).call_deferred()


# G6: a cutscene (igc_player.gd), then `after`.
# A cutscene asked for and not playing yet (its records are being read, the worker is awaited):
# the play's sounds are as silent as under the cutscene itself (the mute in _process), or the
# world's actors were heard for seconds before its first frame.
var _igc_pending := false
var _loading_held := false   # the world's own loading picture kept for a cutscene asked at the start
var _gap_frames := 0   # --rise-check: frames the world stood without a loading picture before the cutscene


func _play_igc(id: int, after: Callable) -> void:
	_igc_pending = true
	view.chunks_hold = true   # until _igc_done: the world's chunks do not follow the cutscene's hero
	var hero_actor := int(view.play_actor)
	var tex := Game.scene_texture_size()
	objective.text = ""
	_show_loading(true)
	var started := Game.run(func(): return IgcPlayer.prepare(Game.storage, id, hero_actor, tex), func(p):
		if int(p.stage_world) > 0 and stage == null:
			_load_stage(int(p.stage_world), func(): _start_igc(id, p, after))
		else:
			_start_igc(id, p, after))
	if not started:
		Game.ask_again(self, func(): _play_igc(id, after))


# 10 M18: the IGC's stage world in a second, hidden scene viewer; `done` once it is shown.
func _load_stage(w: int, done: Callable) -> void:
	var args := PackedStringArray(["--world=%d" % w, "--game-view", "--no-effects"])
	if int(view.tex_max) >= 0:
		args.append("--tex=%d" % int(view.tex_max))
	if _layers_before == null:
		_layers_before = Scenes.layers_kept()
	var keep = Game.extra_args
	Game.extra_args = args
	stage = load("res://viewer/scenes.tscn").instantiate()
	stage.cmdline_args = false
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.visible = false
	add_child(stage)
	move_child(stage, view.get_index() + 1)
	Game.extra_args = keep
	print("prologue: loading the stage world %d" % w)
	stage.world_shown.connect(done, CONNECT_ONE_SHOT)


func _start_igc(id: int, p: Dictionary, after: Callable) -> void:
	_show_loading(false)
	if _loading_held:   # the world's loading picture went only now: what follows its going
		_loading_held = false
		if hud != null and is_instance_valid(hud):
			hud.loading_gone()
		print("prologue: the loading picture went with the cutscene's start")
	if igc_player != null and is_instance_valid(igc_player):
		igc_player.queue_free()   # the cutscene before, let go of already (_igc_done)
	igc_player = IgcPlayer.new()
	# the cutscene's music through the play's music player (area_sound.gd): the bank's own track and rules
	igc_player.music_through = func(m: int, prepare: bool) -> bool:
		return view != null and view.get("area_sound") != null and is_instance_valid(view.area_sound) and view.area_sound.cutscene(m, prepare)
	igc_player.audio_state = func(group: int, value: int):
		if view != null and view.get("area_sound") != null and is_instance_valid(view.area_sound):
			view.area_sound.set_audio_state(group, value)
	igc_player.storage = Game.storage
	igc_player.view = view
	igc_player.stage = stage
	igc_player.world = view.world
	igc_player.locators = view.locators
	igc_player.camera_markers = view.camera_markers
	igc_player.camera_paths = view.camera_paths
	igc_player.fallback = Transform3D(Basis.IDENTITY, plan.start)
	igc_player.hero = view.hero
	igc_player.hero_actor = int(view.play_actor)
	igc_player.ambient = view.ambient
	igc_player.female = runner.female
	igc_player.hero_class = runner.hero_class
	igc_player.view_camera = view.camera
	igc_player.shots_dir = shots_dir
	igc_player.camera_fix = _axis(igc_axis)
	if igc_shot != "":
		igc_player.shot_at = float(igc_shot.get_slice(",", 0))
		igc_player.shot_path = igc_shot.get_slice(",", 1)
		for i in range(2, igc_shot.get_slice_count(","), 2):   # then pairs of window fractions to name
			igc_player.shot_pick.append(Vector2(float(igc_shot.get_slice(",", i)), float(igc_shot.get_slice(",", i + 1))))
	if igc_plan != "":
		var pj = JSON.parse_string(FileAccess.get_file_as_string(igc_plan))
		if pj is Dictionary:
			igc_player.plan = pj.get("shots", [])
			igc_player.plan.sort_custom(func(a, b): return float(a.get("t", 0)) < float(b.get("t", 0)))
	add_child(igc_player)
	igc_player.line.connect(func(who, text): subtitle.text = Game.shown_text(("%s: %s" % [who, text]) if who != "" else text))
	igc_player.finished.connect(func():
		if not (id in played_igcs):
			played_igcs.append(id), CONNECT_ONE_SHOT)
	# the hero's hands are empty in a cutscene unless its records put something there
	if view.hero != null and view.hero.get("model") != null:
		InventoryLook.show_held(view.hero.model, false)
	# the power the cutscene leaves the player in (hero_rise.gd wake_of: he lies and rises when it
	# ends); OURS for the opening, whose records name none: the rule's power. Its clips are read
	# while the cutscene plays; the hands stay empty until he has drawn his weapons (_rise_then).
	_rise_wake = ""
	_rise_data = null
	if Rules.flag("play.rise_after_cutscene", true) and view.hero != null:
		var wakes := []
		if HeroRise.wake_of(p) != "":
			wakes.append(HeroRise.wake_of(p))
		if id == _opening_cut:
			wakes.append(Rules.text("play.opening_wake_power", "Player_Event_Faint_WakeUp"))
		if not wakes.is_empty():
			_rise_ask(wakes)
	# for checks: --rise-check=<png prefix>[,<s>]: pictures of the rising and the draw, then quit;
	# with <s> the cutscene is ended after that long (as its own end does)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rise-check="):
			var rc := a.trim_prefix("--rise-check=").split(",")
			_rise_shots = rc[0]
			if rc.size() > 3:
				_rise_stay = float(rc[3])   # a fourth field: seconds the play goes on after the last picture
			if rc.size() > 2 and rc[2] != "":
				_rise_pitch = float(rc[2])   # a third field: the camera's pitch for the pictures (a low camera, near)
			if rc.size() > 1 and float(rc[1]) > 0.0:
				get_tree().create_timer(float(rc[1])).timeout.connect(func():
					if igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing")):
						igc_player.stop())
	igc_player.finished.connect(func():
		if _rise_wake == "" and view != null and view.hero != null and view.hero.get("model") != null:
			InventoryLook.show_held(view.hero.model, true), CONNECT_ONE_SHOT)
	igc_player.finished.connect(_igc_done.bind(after), CONNECT_ONE_SHOT)
	print("prologue: igc %d, %d locators in the loaded scenes" % [id, view.locators.size()])
	igc_player.start(p)


# What a cutscene leaves behind is let go (it stayed for as long as the game ran, and each cutscene
# added its own): the player with all it read (igc_player.gd release), its clips on the hero's and
# the actors' players, and its stage's ground pictures.
const Scenes = preload("res://viewer/scenes.gd")
var _layers_before = null   # the ground layers kept when the stage was asked for (scenes.gd), until the stage's are let go


func _forget_layers() -> void:
	if _layers_before == null or stage != null:
		return   # another cutscene's stage is up already: its end lets go of both
	if Game.busy:   # the worker may be reading them
		get_tree().create_timer(0.5).timeout.connect(_forget_layers)
		return
	print("prologue: %d ground layers of the cutscene's stage let go" % Scenes.forget_layers(_layers_before))
	_layers_before = null


# The clips are taken off when their players play something else, some time after (the change
# from one clip to the next blends both).
func _drop_clips(lent: Array, tries: int) -> void:
	if lent.is_empty() or tries >= Rules.whole("cutscene.drop_clips_tries", 10):
		return
	get_tree().create_timer(Rules.num("cutscene.drop_clips_after", 2.0)).timeout.connect(func():
		if igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing")):
			_drop_clips(lent, tries)   # another cutscene may be using them
			return
		var left: Array = IgcPlayer.drop_clips(lent)
		print("prologue: the cutscene's clips taken off %d players, %d still hold one" % [lent.size() - left.size(), left.size()])
		_drop_clips(left, tries + 1))


func _igc_done(after: Callable) -> void:
	if view != null and is_instance_valid(view):
		view.chunks_hold = false
	if stage != null:
		stage.queue_free()
		stage = null
		_forget_layers.call_deferred()   # its ground's pictures, once its nodes have left
	if igc_player != null and is_instance_valid(igc_player):
		_drop_clips(igc_player.release(), 0)
	if _rise_wake != "":
		_rise_then(after)
	else:
		after.call()


# ---- the hero rises and draws his weapons after a cutscene (hero_rise.gd) ----
var _opening_cut := 0     # the cutscene played before the first quest
var _rise_wake := ""      # the power the cutscene in play leaves the hero in ("": none)
var _rise_data = null     # hero_rise.gd read()'s answer for it, once the worker has read it


# The clips are read on the game's one worker (asked again while it is busy).
func _rise_ask(wakes: Array) -> void:
	var wake := ",".join(PackedStringArray(wakes))
	_rise_wake = wake
	# what is in his hands, the right hand's first (inventory_look.gd held(): the weapon of the
	# basic attack, and the off hand's thing when that weapon leaves the hand free)
	var worn := []
	if inventory != null:
		var main: Dictionary = inventory.weapon()
		if int(main.get("sno", 0)) > 0:
			worn.append(int(main.sno))
		if not bool(main.get("two_handed", false)):
			for slot in InventoryLook.OFF_SLOTS:
				var inst = inventory.equipped.get(slot)
				if inst is Dictionary and int(inst.get("sno", 0)) > 0 and not is_same(inst, main) and worn.size() < 2:
					worn.append(int(inst.sno))
	var actor := int(view.play_actor)
	var female: bool = runner != null and bool(runner.female)
	var draw := Rules.flag("play.draw_after_wake", true)
	var share := Rules.num("play.draw_show_share", 0.35)
	_rise_read(wake, wakes, actor, female, worn, draw, share)


func _rise_read(wake: String, wakes: Array, actor: int, female: bool, worn: Array, draw: bool, share: float) -> void:
	if _rise_wake != wake or _rise_data != null:
		return
	# its sounds' files are read in the same job (area_sound.gd read_shot), not one by one in play
	var cs0 = view.get("clip_sound") if view != null and is_instance_valid(view) else null
	var of_hero: Dictionary = cs0.data_of(int(cs0.get("hero_actor"))) if cs0 != null and is_instance_valid(cs0) and cs0.has_method("data_of") else {}
	var taken := Game.run(func():
		var got = HeroRise.read(Game.storage, actor, female, wakes, worn, draw, share)
		var streams := {}
		var t0 := Time.get_ticks_msec()
		if got is Dictionary and not of_hero.is_empty():   # (his tables not read yet: the line below, as before)
			for snd in HeroRise.sound_ids(got, of_hero):
				var r: Array = AreaSoundRead.read_shot(Game.storage, int(snd))
				if r[0] != null:
					streams[int(snd)] = r[0]
		return [got, streams, Time.get_ticks_msec() - t0], func(res):
		var d = res[0]
		if _rise_wake == wake:
			_rise_data = d
			var area = view.get("area_sound") if view != null and is_instance_valid(view) else null
			if area != null and is_instance_valid(area) and not (res[1] as Dictionary).is_empty():
				print("prologue: the rise's sounds read with its clips: %d sound files in %d ms, %d new" % [(res[1] as Dictionary).size(), int(res[2]), area.take_streams(res[1])])
			# its sounds are read ahead while the cutscene plays
			var cs = view.get("clip_sound") if view != null and is_instance_valid(view) else null
			# (first in the line: the film's end leaves the worker busy for seconds)
			if cs != null and is_instance_valid(cs) and cs.has_method("warm") and d is Dictionary:
				cs.warm(HeroRise.sound_ids(d, cs.data_of(int(cs.get("hero_actor"))) if cs.has_method("data_of") else {}), true))
	if not taken:
		Game.ask_again(self, func(): _rise_read(wake, wakes, actor, female, worn, draw, share))


# The cutscene is over: the hero lies, rises, draws; the keys are his and `after` runs (the quest
# begins) when he stands. Clips not read by now (a cutscene skipped at once) are waited for, for
# RISE_WAIT frames at most.
const RISE_WAIT := 180   # ours: frames
var _rise_shots := ""    # --rise-check: the pictures' path prefix
var _rise_note := {}     # hero_rise.gd play()'s notes for the pictures
var _rise_stay := 0.0    # --rise-check: seconds in play after the last picture, before the game quits
var _rise_far := 0.0     # --rise-check: the play camera's own distance (the last two pictures)
var _rise_pitch := NAN   # --rise-check: the camera's pitch for the pictures (NAN: the play's own)


# For checks: a picture in the middle of every step, at the draw's frame and after it, and of the
# hero standing; then the game quits.
func _rise_pictures(d: Dictionary) -> void:
	if view.camera != null and "distance" in view.camera:
		_rise_far = float(view.camera.distance)
		view.camera.distance = minf(float(view.camera.distance), 6.0)
		if not is_nan(_rise_pitch) and "pitch" in view.camera:
			view.camera.pitch = _rise_pitch
			view.camera.distance = 3.0
	var marks := []
	var t := 0.0
	for st in d.get("steps", []):
		if String(st.what) == "draw":
			marks.append([t + float(st.show_at) - 0.1, "before_draw"])
			marks.append([t + float(st.show_at) + 0.07, "draw"])
		else:
			marks.append([t + float(st.seconds) * 0.5, "lying" if bool(st.loop) else "rising"])
		t += float(st.seconds)
	marks.append([t + 1.0, "standing"])
	# then, standing, the weapons sheathed again: from the play's camera and from behind
	marks.append([t + 2.0, "sheathed"])
	marks.append([t + 2.5, "sheathed_back"])
	# and as the play shows him: from behind and from the front at the play camera's own distance
	marks.append([t + 3.0, "sheathed_back_far"])
	marks.append([t + 3.5, "sheathed_far"])
	var now := 0.0
	var lay := 0.0   # the first step's length: the marks after it wait for the lying's real end
	for st in d.get("steps", []):
		if bool(st.loop) and lay == 0.0:
			lay = float(st.seconds)
	for m in marks:
		if float(m[0]) > lay and lay > 0.0:
			while not bool(_rise_note.get("risen", false)):
				await get_tree().process_frame
			now = maxf(now, lay)   # the marks after the lying count from its real end
			lay = 0.0
		if String(m[1]) == "sheathed" and view.hero != null and view.hero.get("model") != null:
			InventoryLook.sheathe(view.hero.model, true)
		if String(m[1]) == "sheathed_back" and view.camera != null and "yaw" in view.camera:
			view.camera.yaw += PI
			# the check's own light, at the camera: from behind he stands in his own shadow
			var lamp := OmniLight3D.new()
			lamp.name = "rise_check_lamp"
			lamp.omni_range = 14.0
			lamp.light_energy = 3.0
			(view.camera as Node3D).add_child(lamp)
		if String(m[1]) == "sheathed_back_far" and view.camera != null and _rise_far > 0.0:
			view.camera.distance = _rise_far
			var lamp = view.camera.get_node_or_null("rise_check_lamp")
			if lamp != null:
				lamp.queue_free()
		if String(m[1]) == "sheathed_far" and view.camera != null and "yaw" in view.camera:
			view.camera.yaw -= PI
		await get_tree().create_timer(maxf(0.01, float(m[0]) - now)).timeout
		now = float(m[0])
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s_%s.png" % [_rise_shots, String(m[1])])
		img.convert(Image.FORMAT_RGBF)
		img.adjust_bcs(12.0, 1.0, 1.0)   # a night scene: a second picture made brighter, to see the pose by
		img.convert(Image.FORMAT_RGB8)
		img.save_png("%s_%s_bright.png" % [_rise_shots, String(m[1])])
		print("prologue: rise picture %s at %.2f s" % [String(m[1]), now])
	if _rise_stay > 0.0:
		print("prologue: rise check: the play goes on for %.0f s" % _rise_stay)
		await get_tree().create_timer(_rise_stay).timeout
	get_tree().quit()
func _rise_then(after: Callable) -> void:
	var frames := 0
	while _rise_data == null and frames < RISE_WAIT:
		await get_tree().process_frame
		frames += 1
	var d = _rise_data
	_rise_wake = ""
	_rise_data = null
	var hero = view.hero if view != null and is_instance_valid(view) else null
	if hero != null and is_instance_valid(hero):
		if d is Dictionary:
			for l in d.get("log", []):
				print("prologue: rise: %s" % String(l))
			if _rise_shots != "":
				_rise_pictures(d)
			_rise_note = {}
			await HeroRise.play(hero, d, view.get("clip_sound") if view != null else null, _rise_note)
		elif hero.get("model") != null:
			InventoryLook.show_held(hero.model, true)
	after.call()


# The camera's turn on its hardpoint: Godot's camera looks down -Z with +Y up.
static func _axis(a: String) -> Basis:
	match a:
		"-x":
			return Basis.looking_at(Vector3(-1, 0, 0), Vector3(0, 0, 1))
		"-z":
			return Basis.IDENTITY
		"x":
			return Basis.looking_at(Vector3(1, 0, 0), Vector3(0, 0, 1))
		"y":
			return Basis.looking_at(Vector3(0, 1, 0), Vector3(0, 0, 1))
		"z":
			return Basis.looking_at(Vector3(0, 0, 1), Vector3(0, 1, 0))
	return Basis.looking_at(Vector3(1, 0, 0), Vector3(0, 0, 1))


func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	add_child(l)
	return l


# ---- the world's devices (devices.gd): chests, shrines, wells, waypoints ----

var _device_word: Label = null
var _device_word_left := 0.0

func _devices_begin() -> void:
	var d = view.get("devices")
	if d == null or view.ambient == null:
		return
	d.world = int(plan.get("world", -1)) if tiles.is_empty() else int(tiles.world)
	d.hero = view.hero
	d.ambient = view.ambient
	view.ambient.devices = d
	SaveGame.attach("devices", d)     # used ones, and the shrine's gift he still has
	if not tiles.is_empty() and not bool(tiles.get("resumed", false)):
		d.forget(d.world)             # a dungeon laid anew: its chests are shut again
		tiles["resumed"] = true
	d.used.connect(func(_a, what):
		if what.kind == "shrine" and not (what.buff as Dictionary).is_empty():
			_device_says("%s\n%s" % [what.buff.name, what.buff.text])
		elif what.kind == "waypoint" and bool(what.get("new", false)):
			_device_says(String(Game.storage.text(int(what.level_area), "Name")))
		elif what.kind == "waypoint" and progress != null and progress.world_map != null:
			progress.world_map.open())      # (one that is his already takes him further)
	d.refused.connect(func(_a, why, text):
		_device_says(text)
		_say_refusal(String(why)))


func _devices_settle() -> void:
	if view != null and is_instance_valid(view) and view.get("devices") != null:
		view.devices.settle(Game)      # a chest opened just now


func _devices_tick(dt: float) -> void:
	if _device_word_left > 0.0:
		_device_word_left -= dt
		_device_word.modulate.a = clampf(_device_word_left, 0.0, 1.0)
	if view == null or not is_instance_valid(view) or view.get("devices") == null or view.hero == null or _changing:
		return
	var d = view.devices
	d.inventory = inventory
	d.items = items
	d.class_sno = int(inventory.class_sno) if inventory != null else -1
	d.runner = runner if runner != null and is_instance_valid(runner) else null
	d.tick(dt, Game)


# OURS: a few words over the hero for some seconds.
func _device_says(text: String) -> void:
	if text.strip_edges() == "":
		return
	if _device_word == null:
		_device_word = _label(20)
		_device_word.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_device_word.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_device_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_device_word.position.y += 150
	_device_word.text = text
	_device_word_left = Rules.num("devices.word_seconds", 5.0)


# The hero's paragon boards, read on the worker when it is free: until then a loaded game's nodes give
# nothing (they wait in paragon.gd). The Paragon tab takes the same boards.
func _read_boards(paragon, cls: int) -> void:
	if paragon.ready():
		return
	var asked: bool = not Game.busy and Game.run(func(): return Paragon.read_class(Game.storage, cls),
		func(data):
			if data is Dictionary and not (data as Dictionary).is_empty() and not paragon.ready():
				var before: Array = inventory.CORE_STATS.map(func(k): return inventory.core_stat(k))
				paragon.set_boards(data)
				print("play: paragon boards read, %d attached, %d nodes held, %d lines given; the hero's core numbers %s, without them %s" % [
					paragon.attached.size(), paragon.owned.size(), (paragon.worn().affixes as Array).size(),
					str(inventory.CORE_STATS.map(func(k): return inventory.core_stat(k))), str(before)]))
	if not asked:
		await Game.busy_changed
		if is_inside_tree():
			_read_boards.call_deferred(paragon, cls)


# The name of the hero's actor: known since the worker read his class (stats.gd name_of). One not known is waited for: a
# wrong name would give him another class's lines.
static func _actor_name(actor_id: int) -> String:
	var n := StatsScript.name_of(Game.storage, actor_id)
	if n == "" and actor_id > 0:
		Game.wait_worker()
		n = String(Game.storage.sno_info(actor_id).get("name", ""))
	return n


# The class tag of the hero's lines (".Bar.M"): from the actor's name.
static func _class_tag(actor_id: int) -> String:
	var n := _actor_name(actor_id).to_lower()
	for k in [["barb", "Bar"], ["druid", "Dru"], ["necro", "Nec"], ["rogue", "Rog"], ["sorc", "Sor"], ["spirit", "Spi"], ["paladin", "Pal"], ["warlock", "War"]]:
		if n.begins_with(k[0]):
			return k[1]
	return "Bar"


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not _left:
		if loot != null:
			loot.settle()        # what kills still have to leave goes into the last save
			if ground != null and is_instance_valid(ground):
				ground.take_all()
		_devices_settle()
		_autosave("quit")
		_left = true


func _exit_tree() -> void:
	if not _left:
		if loot != null:
			loot.settle()
			if ground != null and is_instance_valid(ground):
				ground.take_all()
		_devices_settle()
		_autosave("leaving")   # to the menu, or the run ends
	SaveGame.close()
	if Game.storage != null:
		Game.storage.set_quest_progress({})   # the viewers show every actor again


# G8: a new phase: markers' visibility conditions are decided again (who stands where).
var _at_peace := []      # the actors put down for a talk (_put_prefab)

# The foes a phase or the one after it waits for are read, and the set that holds each is looked for, while the hero is still
# on his way: Andariel (589956, phase 5) came 35 s after she was called, behind the film of the phase before.
static var _set_of := {}      # actor -> [the marker set that places him, how many name him] (_on_monster_wanted)

func _foes_ahead(uid: int) -> void:
	if not Rules.flag("quests.foes_ahead", true) or runner == null or not is_instance_valid(runner):
		return
	for actor in runner.foes_ahead(uid):
		var v = view
		_foe_place(actor)
		while v != null and is_instance_valid(v) and v == view and runner != null and is_instance_valid(runner) and int(runner.current) == uid:
			if v.warm_actors([actor]):
				break
			await get_tree().create_timer(0.3).timeout


# Worker: where a layer of world `w` puts the set `prefab` down (docs/11 QD4zp). A marker of its may hold the set's name with the
# markers changed for that one place (MarkerPrefabData.arPrefabCustomizations): the arena of Duriel's fight in Caldeum is
# 792353:477, with him, ten maggots, the eggs and the trigger (radius 7) each at its own place, which all lie in one point in the
# set itself. {xf, custom, marks: [the set's markers there]}; {} when none says it. Of several the first.
static var _foe_sets := {}      # "world:prefab" -> it
static func _stand_of(prefab: int, w: int, held: Array) -> Dictionary:
	var key := "%d:%d" % [w, prefab]
	if _foe_sets.has(key):
		return _foe_sets[key]
	_foe_sets[key] = {}
	for ms in held:
		var name := String(Game.storage.sno_info(int(ms)).get("name", ""))
		if _zone_world(name.substr(0, maxi(name.find(" ("), 0))) != w:
			continue
		var rec = JSON.parse_string(Game.storage.record_json(int(ms)))
		for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
			for b in (m.ptBase if m.get("ptBase") is Array else []):
				var custom: Dictionary = Gates.customized(b)
				if not custom.has(prefab):
					continue
				var p: Array = m.transform.wp
				var q: Dictionary = m.transform.q
				var xf := Transform3D(Basis(Quaternion(q.x, q.y, q.z, q.w).normalized()), Vector3(p[0], p[1], p[2]))
				var d := Gates.blank()
				Gates.collect(Game.storage, prefab, xf, d, {}, {}, 1, custom)
				_foe_sets[key] = {"xf": xf, "custom": custom, "marks": (d.markers as Dictionary).values()}
				print("prologue: set %d stands at %s by %s, marker %d" % [prefab, xf.origin.snapped(Vector3.ONE * 0.1), name, int(m.nID)])
				return _foe_sets[key]
	return {}


# The place of the foe `actor` is looked for, once in a world, and told to the quest ([]: no record says one). Which layers name his
# set is one pass over all of them, 4 s the first time (kept on the disk then): by a reader of its own, beside the worker.
var _foe_asked := {}      # "world:actor" -> whether it is known
func _foe_place(actor: int) -> void:
	if runner == null or not is_instance_valid(runner):
		return
	var r = runner
	var w := int(r.world)
	var key := "%d:%d" % [w, actor]
	if _foe_asked.has(key):
		while not _foe_asked.get(key, true):
			await get_tree().process_frame
		return
	_foe_asked[key] = false
	var marks := []
	if tiles.is_empty() and w > 0 and Rules.flag("quests.foe_places", true) and Game.storage.has_method("layers_naming"):
		var got := [null]
		Game.run_soon(self, func(): return int(_find_set(actor, {})[0]), func(x): got[0] = x)
		while got[0] == null:
			await get_tree().process_frame
		var its: int = got[0]
		if its > 0:
			var store = Game.storage.beside() if Game.storage.has_method("beside") else null
			var held := [[]]
			var look := func(): held[0] = Game.kept_as("held_by_%d" % its, "1", func():
				return Array((store if store != null else Game.storage).layers_naming(PackedInt64Array([its])).get(its, [])))
			if store != null:
				var task := Pool.add(look, "who holds a foe's set")
				while not Pool.ended(task):
					await get_tree().process_frame
				Pool.take(task)
			else:
				look.call()
			got[0] = null
			Game.run_soon(self, func(): return _stand_of(its, w, held[0]), func(x): got[0] = x)
			while got[0] == null:
				await get_tree().process_frame
			marks = (got[0] as Dictionary).get("marks", [])
	_foe_asked[key] = true
	if is_instance_valid(r):
		r.foe_place_known(actor, w, marks)


# Worker: [the set that places `actor`, how many sets name him]; one whose place is known (`placed`) before all others.
func _find_set(actor: int, placed: Dictionary) -> Array:
	if _set_of.has(actor) and placed.is_empty():
		return _set_of[actor]
	var sets: PackedInt32Array = Game.storage.prefabs_naming(actor)
	var first := Array(sets).filter(func(ms): return placed.has(int(ms)))
	for ms in first + Array(sets):
		var d := Gates.blank()
		Gates.collect(Game.storage, int(ms), Transform3D.IDENTITY, d, {}, {}, 1)
		if d.actors.any(func(a): return int(a.sno) == actor):
			if placed.is_empty():
				_set_of[actor] = [int(ms), sets.size()]
			return [int(ms), sets.size()]
	return [-1, sets.size()]


func _on_phase(uid: int, _head: String) -> void:
	_foes_ahead(uid)
	if not _at_peace.is_empty() and runner != null and not _at_peace.any(func(a): return runner.speaks_with(uid, int(a.get("actor", -1)))):
		for a in _at_peace:
			a.erase("peace")
		_at_peace = []
	if view != null and is_instance_valid(view):
		view.spawn_phase = uid   # the spawners at work for the phase before stop
	var ts := Time.get_ticks_usec()
	Game.storage.set_quest_progress(_progress(uid))
	FarWay.forget()
	_open_targets()
	ts = Game.slow("phase: quest progress set", ts)
	if view != null and view.has_method("show_conditions"):
		view.show_conditions(func(r: Dictionary):   # once the worker has read them
			print("prologue: phase %d: %d actors and props shown, %d hidden by their conditions" % [uid, r.shown, r.hidden])
			if r.stale:
				_refresh_obstacles(),
			_progress(uid), _next_progresses(uid))
	Game.slow("phase: conditions asked", ts)


# A callback asked for by a condition has had an event (one Vigo gives way to another once his talk has begun, 536307).
func _on_counted(uid: int) -> void:
	Game.storage.set_quest_progress(_progress(uid))
	_open_targets()
	if view != null and is_instance_valid(view) and view.has_method("show_conditions"):
		view.show_conditions(func(r: Dictionary):
			print("prologue: phase %d, by its counts: %d actors and props shown, %d hidden" % [uid, r.shown, r.hidden])
			if r.stale:
				_refresh_obstacles(),
			_progress(uid))


# The quest progresses that may follow phase `uid`: the quest's other phases, those listed after it first.
func _next_progresses(uid: int) -> Array:
	if runner == null:
		return []
	var uids: Array = runner.phases.keys()
	var at := uids.find(uid)
	return (uids.slice(at + 1) + uids.slice(0, maxi(at, 0))).map(func(u): return _progress(int(u)))


# W6r: blockers that this phase opened or closed: the grid is built again beside the one in use.
func _refresh_obstacles() -> void:
	if view != null and is_instance_valid(view) and view.has_method("grid_blockers_changed"):
		view.grid_blockers_changed()


# G8/G9: quest progress for conditions: the quests done (3), this one in progress (2) at `phase`.
func _progress(phase: int) -> Dictionary:
	var d := {}
	for q in done_quests:
		d[q] = [3, -1]
	d[quest] = [2, phase]
	if runner != null and runner.current == phase and runner.quest_id == quest and not runner.counts.is_empty():
		d[quest] = [2, phase, runner.counts.duplicate()]
	if side_play != null:
		d.merge(side_play.progress())
	d.merge(Chains.states(done_quests, quest))
	if _is_public(_land):
		d["public"] = true
	# W3g: the foes of this dungeon that have fallen, by marker set, as counts
	var fell: Dictionary = tiles.get("fallen", {})
	for ms in fell:
		var had := {}
		for id in fell[ms]:
			had[int(id)] = 1
		d[int(ms)] = [0, -1, had]
	# W3v: the server's props in the set of a small quest this one shows beside it (event 41) stand while that one goes; OURS: its
	# bodies without a picture do not stand at all (no record says when the script takes them away, and the last of the foes of
	# 1575887 stood behind them, out of the hero's reach)
	for small in _smalls.get(quest, {}):
		var goes := _small_goes(int(small), phase)
		for of in _smalls[quest][small]:
			for id in (of[2] if goes else [of[1]] + (of[2] as Array)):
				if not d.has(int(of[0])):
					d[int(of[0])] = [0, -1, {}]
				d[int(of[0])][2][int(id)] = 1
	for ms in lifted:   # W3p: the barriers that went, as the fallen
		if not d.has(ms):
			d[ms] = [0, -1, {}]
		for id in lifted[ms]:
			d[ms][2][id] = 1
	return d


# W3v: the small quests a quest waits for by event 41, with the markers of them in sets of their own: quest -> {small: [[set,
# marker, [the markers of bodies without a picture there]], ...]}. Read once for a quest and kept on the disk.
var _smalls := {}
func _read_smalls() -> void:
	var its := int(quest)
	if _smalls.has(its) or runner == null:
		return
	_smalls[its] = {}
	var ids := {}
	for uid in runner.phases:
		for id in runner.smalls_of(int(uid)):
			ids[id] = true
	if ids.is_empty():
		return
	Game.run_soon(self, func():
			return Game.kept_as("small_sets_%d" % its, "2", func():
				var got := {}
				for id in ids:
					for ms in Game.storage.prefabs_naming(int(id)):
						var rec = JSON.parse_string(Game.storage.record_json(int(ms)))
						var bare := []
						var its_mark := -1
						for m in (rec.get("tMarkerSet", []) if rec is Dictionary else []):
							var who = m.get("snoname") if m is Dictionary else null
							if who is Dictionary and int(who.get("sno", -1)) == int(id):
								its_mark = int(m.get("nID", -1))
							elif who is Dictionary and ["Collision", "Collider", "Blocker"].any(func(w): return String(who.get("name", "")).contains(w)):
								bare.append(int(m.get("nID", -1)))
						if its_mark >= 0:
							got.get_or_add(int(id), []).append([int(ms), its_mark, bare])
				return {"sets": got}).sets,
		func(got):
			_smalls[its] = got
			if not (got as Dictionary).is_empty():
				print("prologue: quest %d: its small quests stand in sets of their own: %s" % [its, got])
			if not (got as Dictionary).is_empty() and int(quest) == its and runner != null and is_instance_valid(runner) and runner.current >= 0:
				_on_counted(runner.current))


func _small_goes(small: int, phase: int) -> bool:
	return runner != null and is_instance_valid(runner) and small in runner.smalls_of(phase) and not Ledger.is_completed(runner.book, small)


# The subzone the hero is in: whether the game is a private or a public one goes by it (game_kind.gd).
var _land := -1
var _land_world := -1
var _land_told := {}       # the last answers: [subzone, quest, how many are done] -> public
func _is_public(zone: int) -> bool:
	if zone <= 0:
		return false
	# (a stronghold's quest is not one of the campaign's: the book has it)
	var won := GameKind.strongholds_of(runner.book.get("done", [])) if runner != null and is_instance_valid(runner) and runner.book.get("done") is Array else []
	var key := [zone, quest, done_quests.size(), won.size(), Rules.flag("quests.strongholds_won", false), Rules.flag("quests.public_game", true)]
	if not _land_told.has(key):
		if _land_told.size() > 64:
			_land_told = {}
		_land_told[key] = GameKind.public(zone, done_quests + won, quest)
	return _land_told[key]


# What the record of the world he came into says of it (place_facts.gd): the level of its monsters, its floors, the territories' outlines.
const PlaceFacts = preload("res://viewer/place_facts.gd")
func _place_read(world: int) -> void:
	_level_by(PlaceFacts.known(world))
	if PlaceFacts.known(world).is_empty() and world > 0:
		Game.run_soon(self, func(): return PlaceFacts.of(Game.storage, world), func(p):
			if world == _land_world:
				_level_by(p))


func _level_by(place: Dictionary) -> void:
	StatsScript.world_level = int(place.get("level", 0))
	if StatsScript.world_level > 0:
		print("prologue: the monsters of this world are of level %d, by its record" % StatsScript.world_level)


# The name over the minimap, asked anew as he goes from one level area into another.
var _titled := []
func _title_now(areas: Array, at: Vector3) -> void:
	if hud == null or not is_instance_valid(hud) or not Rules.flag("hud.area_names", true):
		return
	var place := PlaceFacts.known(int(plan.get("world", -1)))
	var flat := Vector2(at.x, at.y)
	var lands: Dictionary = GameKind.places.get("territories", {})
	var key := [areas.duplicate(), PlaceFacts.territories(place, flat)]
	if key == _titled:
		return
	_titled = key
	var of_zone := -1
	for a in areas:
		of_zone = maxi(of_zone, int(lands.get(int(a), -1)))
	Game.run_soon(self, func(): return PlaceFacts.title(Game.storage, areas, place, flat, of_zone), func(t):
		if key == _titled and not (t as Dictionary).is_empty() and hud != null and is_instance_valid(hud):
			hud.set_area(String(t.name), t.color))


# Whether the area he stands in is a town (place_facts.gd town): what strikes is not used there. Asked anew as he goes from one into another.
var _town_of := []      # [the areas, the hero asked for]
func _town_now(areas: Array) -> void:
	if view == null or view.hero == null or not is_instance_valid(view.hero) or not ("in_town" in view.hero):
		return
	var here := [areas.duplicate(), (view.hero as Node).get_instance_id()]
	if here == _town_of:
		return
	_town_of = here
	if not Rules.flag("hero.no_skills_in_town", true):
		return
	var hero = view.hero
	Game.run_soon(self, func(): return areas.any(func(a): return PlaceFacts.town(Game.storage, int(a), func(c): return Game.storage.condition_holds(c))), func(t):
		if here == _town_of and is_instance_valid(hero) and bool(t) != hero.in_town:
			hero.in_town = bool(t)
			print("prologue: the hero is %s (areas %s)" % ["in a town" if t else "out of the town", areas]))


# He stands in these level areas of `world`: true when the game is of the other kind now. `likely`: the subzone his quest starts in.
func _land_now(world: int, areas: Array, likely := -1) -> bool:
	var before := _is_public(_land)
	if world != _land_world:
		_land = -1
		_land_world = world
		_place_read(world)
	var was := _land
	_land = GameKind.zone_of(areas, _land, likely if int(GameKind.zones.get(-likely, -1)) == world else -1, _is_public)
	if _land != was:
		print("prologue: the hero is in subzone %d %s: a %s game" % [_land, String(Game.storage.sno_info(_land).get("name", "")) if _land > 0 else "", "public" if _is_public(_land) else "private"])
	return _is_public(_land) != before


# The other kind of game: who and what stands there is decided again, and the walk grid is laid anew where a way opened or shut.
func _game_turned() -> void:
	var uid: int = runner.current
	Game.storage.set_quest_progress(_progress(uid))
	FarWay.forget()
	_open_targets()
	if view != null and view.has_method("show_conditions"):
		view.show_conditions(func(r: Dictionary):
			print("prologue: the other kind of game: %d actors and props shown, %d hidden" % [r.shown, r.hidden])
			if r.stale:
				_refresh_obstacles()
			_land_layers_again(),
			_progress(uid), _next_progresses(uid))


var _barriers = null       # quest_barriers.gd

# Barriers that went for good (quest_barriers.gd): marker set -> [marker]. Saved.
var lifted := {}

## `keys`: "set:id" each. What stands by them goes, and the walk grid is made without it.
func lift(keys: Array) -> void:
	for k in keys:
		var of: Array = lifted.get_or_add(int(String(k).get_slice(":", 0)), [])
		var id := int(String(k).get_slice(":", 1))
		if not (id in of):
			of.append(id)
	if runner != null and is_instance_valid(runner):
		_on_counted(runner.current)


# The save's part and back: {"set": [marker]}, whatever else stands there is left out.
static func lifted_from(d) -> Dictionary:
	var out := {}
	for ms in (d if d is Dictionary else {}):
		if int(ms) > 0 and d[ms] is Array:
			out[int(ms)] = (d[ms] as Array).filter(func(x): return x is float or x is int).map(func(x): return int(x))
	return out


# One who fell before lies in a part of the world read again: what stood by him (W3g) goes there too.
func _on_still_felled(who: int, at: Vector3) -> void:
	if runner != null and is_instance_valid(runner):
		runner._foe_marker_fell(who, at)


func _on_foe_fell(marker_set: int, marker: int) -> void:
	if _barriers != null and is_instance_valid(_barriers):
		_barriers.fell(marker_set, marker)
	if tiles.is_empty():
		return
	if not tiles.has("fallen"):
		tiles["fallen"] = {}
	var key := str(marker_set)
	if not tiles.fallen.has(key):
		tiles.fallen[key] = []
	if not (marker in tiles.fallen[key]):
		(tiles.fallen[key] as Array).append(marker)


# A quest that ends with a cutscene: the next one begins at its own start marker (tMarkerHandleStartLocation), as the
# hero wakes on the cart in the barn after the inn (quests 449858, 449860). OURS: no record says who moves him there.
# The hero walks into a subzone of the open world: its layers are put down in play, those its record lists for this world
# and those named after it whose condition holds now (the way into the Orbei Monastery, "Step_WesternFlats
# (OrbeiPrivate)", is in no list and no quest names it).
var _zone_marks := {}      # their markers, "set:id", for the next quests of the same world
var _zone_marks_of := 0
func _zone_layers(zone: String) -> void:
	if not Rules.flag("quests.zone_layers", true) or not tiles.is_empty() or view == null or not is_instance_valid(view) or int(view.auto_world) <= 0:
		return
	var in_world := int(view.auto_world)
	var have := Array(view.layer_sets)
	var of = view
	Game.run_soon(self, func():
		var st = Game.storage
		var ids := []
		for x in st.toc_entries(80):
			if String(x.name) != zone:
				continue
			var z = JSON.parse_string(st.record_json(int(x.id)))
			for w in (z.get("arWorldMarkerSets", []) if z is Dictionary else []):
				if _sno(w.get("snoWorld")) == in_world:
					ids.append(_sno(w.get("snoMarkerSet")))
		for x in st.toc_entries(24):
			var n := String(x.name)
			if not n.begins_with(zone + " (") or n.contains("(Population") or n.contains("Graveyards)") or int(x.id) in ids or int(x.id) in have:
				continue
			var r = JSON.parse_string(st.record_json(int(x.id)))
			var c := _sno(r.get("snoCampaignEnableCondition")) if r is Dictionary else -1
			if c > 0 and st.condition_holds(c):
				ids.append(int(x.id))
		ids = ids.filter(func(i): return i > 0 and not (i in have) and not SKIP_LAYERS.any(func(s): return String(st.sno_info(i).get("name", "")).contains(s)))
		return [ids, _marks_of_sets(st, ids)],
		func(r): _lay_sets(of, "the hero comes into %s: %d layers of it are put down" % [zone, (r[0] as Array).size()], r))


# The land he is in asked for its layers again: a condition may hold now that did not when he came (the game turned public, a
# state of the world was set), and a land is entered but once.
func _land_layers_again() -> void:
	if _land > 0:
		_zone_layers(String(Game.storage.sno_info(_land).get("name", "")))


# Worker: the markers of these sets by "set:id", as a plan has them.
static func _marks_of_sets(st, ids: Array) -> Dictionary:
	var mk := {}
	if not ids.is_empty():
		for m in st.marker_sets_layout(PackedInt32Array(ids)).get("markers", []):
			var key := "%d:%d" % [int(m.layer), int(m.id)]
			if not mk.has(key):
				mk[key] = TriggerShape.put({"position": m.position, "sno": int(m.sno), "name": String(st.sno_info(int(m.sno)).get("name", ""))},
					TriggerShape.of_layout(m), m.rotation)
	return mk


# [sets, their markers] are put down in the world that stands (`of`: the view they were read for).
func _lay_sets(of, why: String, r: Array) -> void:
	if view != of or not is_instance_valid(view) or not tiles.is_empty():
		return
	r = [(r[0] as Array).filter(func(i): return not (i in view.layer_sets)), r[1]]      # (asked for twice before the first came)
	if (r[0] as Array).is_empty():
		return
	print("prologue: %s: %s" % [why, str(r[0])])
	if _zone_marks_of != view.get_instance_id():
		_zone_marks_of = view.get_instance_id()
		_zone_marks = {}
	_zone_marks.merge(r[1])
	if runner != null and is_instance_valid(runner):
		(runner.markers as Dictionary).merge(r[1])
		runner._loaded_sets()
	view.add_layers(r[0])


## The sets with the givers of quests that can be taken now, where the hero is.
func lay_offers(sets: Array) -> void:
	if not tiles.is_empty() or view == null or not is_instance_valid(view) or int(view.auto_world) <= 0:
		return
	var of = view
	var have := Array(view.layer_sets)
	var ids := sets.filter(func(i): return not (i in have))
	if not ids.is_empty():
		Game.run_soon(self, func(): return [ids, _marks_of_sets(Game.storage, ids)],
			func(r): _lay_sets(of, "%d sets with quests to take are put down" % (r[0] as Array).size(), r))


var _film_ended := 0       # msec, the last cutscene's end
var _by_film := false      # the quest just done ended within rule quests.film_moves_within s of it


# Whether a quest's start is the place its first phase waits for him to come to (event 52 at the same marker: "Return to
# Donan", 521679): he is to walk there, no cutscene puts him down at it.
static func _start_is_goal(record) -> bool:
	if record is String:
		record = JSON.parse_string(record)
	if not (record is Dictionary) or not (record.get("tMarkerHandleStartLocation") is Dictionary) or not (record.get("arQuestPhases") is Array) or record.arQuestPhases.is_empty():
		return false
	var start := QuestRunner._key(record.tMarkerHandleStartLocation)
	for s in record.arQuestPhases[0].get("arCallbackSets", []):
		for c in s.get("arCallbacks", []):
			var m = c.get("tScriptMessageMap")
			if not (m is Dictionary) or int(m.get("eEventType", -1)) != 52:
				continue
			for f in m.get("arEventFilters", []):
				for x in f.get("pMessageFilter", []):
					if x is Dictionary and x.get("tMarkerHandle") is Dictionary and QuestRunner._key(x.tMarkerHandle) == start:
						return true
	return false


# The loading picture over a hero put down far off in the world that stands, until the ground under him does.
func _ground_awaited() -> void:
	if view == null or not view.has_method("chunk_missing_at") or not view.chunk_missing_at(view.hero.position):
		return
	_show_loading(true)
	var till := Time.get_ticks_msec() + int(Rules.num("load.ground_wait", 60.0) * 1000.0)
	while Time.get_ticks_msec() < till and not _changing and view != null and is_instance_valid(view) and view.hero != null \
			and view.chunk_missing_at(view.hero.position):
		await get_tree().process_frame
	if not _changing:
		_show_loading(false)


# G9: the chain's next quest (QuestChainDefinition.arSteps), after this one is done.
# Once for each: the world he was on his way into as it ended runs the ended quest once more, and that tells its end again
# (521683 ended before the cave stood: 553247 was passed over whole).
var _following := -1         # the quest whose next one is being read
var set_aside := -1          # the campaign's quest that waits while another is played (side_play.gd): it goes on when that one is over
var side_play = null         # side_play.gd
func _next_quest(again := false) -> void:
	if not again and _following == int(quest):
		return
	_following = int(quest)
	if not (quest in done_quests):
		done_quests.append(quest)
		_by_film = _film_ended > 0 and Time.get_ticks_msec() - _film_ended < Rules.num("quests.film_moves_within", 5.0) * 1000.0
	var from := int(quest)
	var done := done_quests.duplicate()
	var back := set_aside if set_aside != from and not (set_aside in done) else -1
	if not Game.run(func():
			var next: int = back if back > 0 else Chains.next(Chains.read(Game.storage), done, from)
			return _read_plan(next) if next > 0 else {},
		func(p: Dictionary):
			if p.is_empty():
				print("prologue: the campaign is done (%d quests)" % done_quests.size())
				return
			print("prologue: quest %d done; %s: %d" % [from, "the one set aside" if back > 0 else "next in the chain", int(p.get("quest", -1))])
			set_aside = -1
			_continue_with(p)):
		Game.ask_again(self, _next_quest.bind(true))


## Another quest the hero has taken is the one in play (side_play.gd): the one in play waits in his book as it stands.
func play_instead(p: Dictionary) -> void:
	_by_film = false
	_continue_with(p)


func _continue_with(p: Dictionary) -> void:
	if p.has("error"):
		print("prologue: quest %d cannot start: %s" % [int(p.get("quest", -1)), p.error])
		objective.text += "\n(%s)" % p.error
		return
	if _changing or view == null or not is_instance_valid(view):
		# he is on his way into another world (out of the dungeon whose quest is done): once it stands
		get_tree().create_timer(0.5).timeout.connect(_continue_with.bind(p))
		return
	_following = -1
	var next_world := int(p.get("world", -1))
	var other_world := false
	if not tiles.is_empty() and next_world > 0 and next_world != int(tiles.world) and next_world != int(came_from.get("world", -1)):
		# it begins in a third world (the first way down, quest 889465, in the Frac_Underworld, after the Condemned Mines'
		# escape): straight there, to the start it names. In the game its server moves the player.
		print("prologue: quest %d begins in world %d; the hero goes there from the world of tiles %d" % [int(p.quest), next_world, int(tiles.world)])
		other_world = true
		tiles = {}
		came_from = {}
		_areas_in = []
		if Game.storage.has_method("set_layer_labels"):
			Game.storage.set_layer_labels(false, PackedInt64Array())
	elif tiles.is_empty() and next_world > 0 and int(plan.get("world", -1)) > 0 and next_world != int(plan.world):
		other_world = true
	if not tiles.is_empty():
		# the next quest begins where the hero stands, in the world of tiles; its own world is the
		# one left for it, and the way out leads there
		print("prologue: quest %d goes on in the world of tiles %d" % [int(p.quest), int(tiles.world)])
		quest = int(p.quest)
		came_from["plan"] = p
		plan = _tiles_plan(p, tiles.start)
		runner.queue_free()
		_run_quest()
		return
	var hero = view.hero
	var here: Vector3 = hero.position if hero != null else p.start
	var inside := func(v: Vector3): return v == Vector3.INF or Vector2(v.x - area_mid.x, v.y - area_mid.y).length() < area_r - 10.0
	var new_layers := []
	for x in (p.layers as PackedInt32Array):
		if not (x in (view.layer_sets as PackedInt32Array)):
			new_layers.append(x)
	if not new_layers.is_empty():
		print("prologue: quest %d names %d layers not loaded: %s" % [int(p.quest), new_layers.size(), new_layers])
	# An open world is read on as the hero walks: its next quest needs no loading, wherever it leads; its layers are put
	# down in play.
	var walks_on: bool = hero != null and int(view.auto_world) > 0 and int(p.get("world", -1)) == int(view.auto_world)
	if not other_world and (walks_on or (inside.call(here) and inside.call(p.goal))):
		# the same world: the next quest goes on from where the hero stands
		print("prologue: quest %d goes on in the loaded world" % int(p.quest))
		if _by_film and hero != null and p.start is Vector3 and p.start != Vector3.INF and p.start != Vector3.ZERO and inside.call(p.start) \
				and not _start_is_goal(p.get("record")):
			var f = Game.storage.nav_floor((p.start as Vector3) + Vector3(0, 0, 0.5), 8)
			hero._drop_way()
			hero.position = f if f != null else p.start
			print("prologue: after the cutscene the hero stands at the quest's start %s" % hero.position)
			_ground_awaited()
		quest = int(p.quest)
		plan = p
		view.add_layers(new_layers)
		if runner != null and is_instance_valid(runner):   # (gone already when he left a dungeon as its quest ended)
			runner.queue_free()
		_run_quest()
	else:
		print("prologue: quest %d's objective %s is outside the loaded world; loading round it" % [int(p.quest), p.goal])
		quest = int(p.quest)
		# the things, the map and the quests done go on into the new world through the save
		plan = p
		world_from = Vector3.INF
		_show_loading(true)
		_autosave("leaving a world")
		_hero_numbers = Callable()   # (they are of the hero who goes)
		if view != null and is_instance_valid(view):
			view.leave_in_parts()
		for n in [runner, objective, subtitle, view]:
			if n != null and is_instance_valid(n):
				n.queue_free()
		runner = null
		view = null
		_start(p)


var shots_dir := ""


func _shots_every(every: float, folder: String) -> void:
	shots_dir = folder
	DirAccess.make_dir_recursive_absolute(folder)
	var n := [0]
	var t := Timer.new()
	t.wait_time = maxf(1.0, every)
	t.autostart = true
	add_child(t)
	t.timeout.connect(func():
		var tp := Time.get_ticks_usec()
		var img := get_viewport().get_texture().get_image()
		var path := "%s/shot_%04d.png" % [folder, n[0]]
		n[0] += 1
		# made small and written beside the game: done here each picture held it for 200 to 450 ms
		Pool.let_run(func():
			if not OS.get_cmdline_user_args().has("--shots-whole"):
				img.resize(img.get_width() / 2, img.get_height() / 2)
			img.save_png(path), "a picture for a check")
		Game.part("a picture for a check", tp))


# While a cutscene and its stage world are read (tens of seconds; building their nodes holds the
# main thread), and while another part of the world comes (into a world of tiles, out of it, to a quest
# elsewhere: until _opening is done with it), a loading screen stands over the view instead of a still, half-built frame. Its
# picture is the game's own, picked at random (loading_pictures.gd).
var _loading: CanvasLayer = null
const Pool = preload("res://viewer/pool.gd")
const LoadingPictures = preload("res://viewer/loading_pictures.gd")


# A random loading picture as a texture, or null when none is read.
func _random_loading_picture() -> Texture2D:
	var sno := LoadingPictures.pick(Game.storage, (GameKind.places.get("pictures", {}) as Dictionary).get(int(plan.get("world", -1)), []))
	if sno < 0:
		print("prologue: no loading pictures")
		return null
	var img := Game.picture(Game.storage, sno, 1)
	if img == null:
		print("prologue: loading picture %d has no image" % sno)
		return null
	print("prologue: loading picture %d (%s), %dx%d" % [sno, String(Game.storage.sno_info(sno).get("name", "")), img.get_width(), img.get_height()])
	return ImageTexture.create_from_image(img)


# The game's loading screen dialog over the picture, for its tip (a random one of the game's).
func _loading_tip() -> void:
	if not Game.is_open:
		return
	var ui = UiDialog.shared_reader(Game.storage)   # the one reader of the picture frames
	if ui == null:
		return
	var ld := UiDialog.new(Game.storage, ui)
	for n in LOADING_HIDDEN:
		ld.hidden[n] = true
	var root := ld.build(LOADING_DIALOG)
	ld.random_tip()
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(root)
	_loading.add_child(holder)
	var fit := func():
		var sz := get_viewport().get_visible_rect().size
		var k := sz.y / UiDialog.DESIGN.y
		root.scale = Vector2(k, k)
		ld.relayout(root, Vector2(sz.x / k, UiDialog.DESIGN.y))
	fit.call()
	if igc_plan != "":
		# for checks: the plan's "loading_png", a picture of this screen once its tip is shown
		var pj = JSON.parse_string(FileAccess.get_file_as_string(igc_plan))
		if pj is Dictionary and pj.has("loading_png"):
			if bool(pj.get("loading_tip_longest", false)):   # the longest of the game's tips, to see it wrap
				var all: Dictionary = Game.storage.texts(UiDialog.LOADING_TIPS)
				var longest := ""
				for k in all:
					if String(all[k]).length() > longest.length():
						longest = String(all[k])
				if ld.nodes.get("TipText") is Label:
					(ld.nodes["TipText"] as Label).text = UiDialog._plain(longest)
					fit.call()
			for i in 30:
				await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(String(pj.loading_png))
			print("prologue: loading picture saved ", pj.loading_png)
			if bool(pj.get("quit_after_loading", false)):
				get_tree().quit()


func _show_loading(on: bool) -> void:
	if not on:
		if _loading != null:
			_loading.queue_free()
			_loading = null
		return
	if _loading != null:
		return
	_loading = CanvasLayer.new()
	_loading.layer = 20
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading.add_child(bg)
	# The storage is not for two threads: the picture, the frames and the tip are read here, on the
	# main thread, so a worker's job in flight (a cutscene met in play starts beside the stream's
	# reads) is waited for first.
	if Game.busy:
		Game.wait_worker()
	var pic := _random_loading_picture()
	if pic != null:
		var tr := TextureRect.new()
		tr.texture = pic
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_loading.add_child(tr)
	_loading_tip()
	add_child(_loading)


# ---- saving (save_game.gd's "campaign" part) ----
# The quest in play, the quests done, the cutscenes played, the world and the part of it that
# stands (the two ends of the way it was loaded round: `_start` builds the same part again and puts
# the hero where the "body" part says). Record ids only.
func to_save() -> Dictionary:
	if plan.is_empty() or plan.has("error"):
		return {}
	var d := {"quest": quest, "done_quests": done_quests.duplicate(), "cutscenes": played_igcs.duplicate(),
		"world": int(plan.get("world", -1)), "level_area": int(plan.get("level_area", -1)), "subzone": int(plan.get("subzone", -1))}
	if not lifted.is_empty():
		d["lifted"] = lifted.duplicate(true)
	if set_aside > 0:
		d["set_aside"] = set_aside
	if world_from != Vector3.INF and world_to != Vector3.INF:
		d["area_from"] = [world_from.x, world_from.y, world_from.z]
		d["area_to"] = [world_to.x, world_to.y, world_to.z]
		d["layers"] = world_layers.duplicate()   # the loaded world's marker sets (an earlier quest's, when this one went on in it)
	if not tiles.is_empty() and not came_from.is_empty():
		# a world of tiles is built again from its seed (ours: the game keeps a dungeon on its
		# server); "inside": the hero's saved position is a place in it. The world named above
		# stays the one left for it.
		var arr := func(v: Vector3): return [v.x, v.y, v.z] if v != Vector3.INF else null
		var out_plan: Dictionary = came_from.plan
		d["world"] = int(came_from.world)
		d["level_area"] = int(out_plan.get("level_area", -1))
		d["subzone"] = int(out_plan.get("subzone", -1))
		d["tiles"] = {"world": int(tiles.world), "seed": int(tiles.seed), "length": int(tiles.length), "named": tiles.get("named", []), "rooms": tiles.get("rooms", []), "layout": Gates.layout_mark(tiles), "fallen": tiles.get("fallen", {}),
			"inside": not _changing}
		d["back"] = {"world": int(came_from.world), "at": arr.call(came_from.at), "from": arr.call(came_from.from), "to": arr.call(came_from.to),
			"layers": (came_from.layers as Array).duplicate()}
		d.erase("area_from")
		d.erase("area_to")
		d.erase("layers")
	return d


func from_save(d: Dictionary) -> void:
	_resume = d
	_following = -1
	quest = int(d.get("quest", quest))
	lifted = lifted_from(d.get("lifted"))
	set_aside = int(d.get("set_aside", -1) if d.get("set_aside") != null else -1)
	done_quests = []
	played_igcs = []
	for q in (d.get("done_quests") if d.get("done_quests") is Array else []):
		done_quests.append(int(q))
	for c in (d.get("cutscenes") if d.get("cutscenes") is Array else []):
		played_igcs.append(int(c))
	print("prologue: from the save: quest %d, %d quests done, %d cutscenes played" % [quest, done_quests.size(), played_igcs.size()])


# Where a continued game stood: {from, to, at}, {} when the save names no place in this quest's
# world (a new game, a save written between two worlds). Used once: a later world of this run is
# its quest's own.
func _saved_place(p: Dictionary) -> Dictionary:
	var d := _resume
	_resume = {}
	var vec := func(v) -> Vector3:
		return Vector3(v[0], v[1], v[2]) if v is Array and v.size() == 3 else Vector3.INF
	var from: Vector3 = vec.call(d.get("area_from"))
	var to: Vector3 = vec.call(d.get("area_to"))
	var at: Vector3 = vec.call(SaveGame.part("body").get("position"))
	# a quest that names no world of its own goes on in the saved one
	if int(p.get("world", -1)) <= 0 and int(d.get("world", -1)) > 0 and int(d.get("quest", -1)) == int(p.get("quest", -2)):
		p["world"] = int(d.world)
		p["level_area"] = int(d.get("level_area", -1))
	if int(d.get("quest", -1)) != int(p.get("quest", -2)) or int(d.get("world", -1)) != int(p.get("world", -2)) \
			or from == Vector3.INF or to == Vector3.INF or at == Vector3.INF:
		return {}
	print("prologue: from the save: the hero at %s" % at.snapped(Vector3.ONE * 0.1))
	return {"from": from, "to": to, "at": at, "layers": d.get("layers") if d.get("layers") is Array else []}


# Writes the game in play. Not while a cutscene plays (it moves the hero about: the save before
# it stays) and not without a hero in the world.
func _autosave(why: String) -> void:
	if SaveGame.current == "" or view == null or not is_instance_valid(view) or view.hero == null or not is_instance_valid(view.hero):
		return
	if igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing")):
		return
	var ts := Time.get_ticks_usec()
	if not SaveGame.save("", why):
		print("prologue: the game was not saved: ", SaveGame.last_error)
	Game.slow("prologue: the game saved", ts)


# ---------------------------------------------------------------- other worlds of a quest
# A quest's way may lead into another world: each of its events names the world it happens in
# (QuestCallback.snoWorld), and "entered world W" is an event of its own (49, with
# ScriptEventParamWorld). A world of tiles (WorldDefinition.eLayoutType 2: a dungeon) has no layout
# in its record: world_gates.gd builds it (storage.dungeon_layout) and reads from the tiles' marker
# sets where the hero comes in, where he leaves and which level area a room is. The quest goes on
# through the change of world (quest_runner.gd to_save / from_save), then hears event 49.
# Ours, where the game's server decides:
#   - which dungeon: its seed is drawn when the hero first walks in (1 with --auto, so checks
#     repeat; --dungeon-seed=N) and kept in the save; DUNGEON_LENGTH tiles on the way;
#   - when the hero goes in: quest_runner.gd `world_wanted`;
#   - the way out: a portal that leads to "the world the player came from" (world_gates.gd) is
#     used by walking into its reach, after the hero has once stood outside that reach (he comes
#     in beside it); he stands again where he left the outer world.
# A world of a fixed layout as a quest's other world (593914: the Sightless Eye) is read like the quest's own, with the
# hero at the start his portal names (_enter_fixed_or; Gates.arrival). One the quest does not lead to is not entered.

const HeroWay = preload("res://viewer/hero_way.gd")
const Gates = preload("res://viewer/world_gates.gd")
const QuestConditions = preload("res://viewer/quest_conditions.gd")
const Observers = preload("res://viewer/observers.gd")
const FarWay = preload("res://viewer/far_way.gd")
const Combat = preload("res://viewer/combat.gd")
# ours: tiles on the way from the entrance to the boss room
var DUNGEON_LENGTH: int:
	get: return Rules.whole("world.dungeon_length", 10)
# ours: seconds between looks at the hero's level areas and the ways out
var WORLD_TICK: float:
	get: return Rules.num("world.watch_every", 0.25)
var dungeon_seed := 0          # --dungeon-seed=<n>: the seed of the next world of tiles (0: drawn)
var tiles := {}                # the world of tiles in play (world_gates.gd read_tiles); {} in a world of a fixed layout
var came_from := {}            # the world left for it: {world, at, from, to, layers, plan (the quest's plan there)}
var _carried := {}             # the quest runner's state across a change of world
var _place_next := {}          # where the next _start stands the hero: {from, to, at, layers}
var _enter_event := -1         # the world whose "entered" event the quest hears once it stands
var _areas_in := []            # the level areas the hero stands in
var _followers = null           # who goes with the hero (followers.gd)
var _changing := false         # a change of world is under way
const NO_WORLD_YET := -2
var _ahead_first := NO_WORLD_YET   # the other world the quest led to when the hero came into this one
var _way_out_armed := false    # the hero has stood outside every way out's reach since he came in
var _came_in := Vector3.INF     # where he stood first since then: he has to have walked off it (the ways of the world round him
                               # are read after it stands; armed before that, he walked out of the Monastery and in again at once)
var _world_wait := 0.0


# The quest's plan as it stands in the world of tiles: the tiles' markers in the dungeon's space,
# no world layers (each tile brings its own marker sets), no objective place of the outer world.
func _tiles_plan(p: Dictionary, at: Vector3) -> Dictionary:
	var q := p.duplicate()
	q["world"] = int(tiles.world)
	q["markers"] = tiles.markers
	q["hiding"] = QuestConditions.hiding(Game.storage, p.get("record", {}), tiles.markers)
	q["layers"] = PackedInt32Array()
	q["start"] = at
	q["goal"] = Vector3.INF
	q["level_area"] = -1
	return q


# A world of a fixed layout the quest leads to, or its own one again: its plan there (_read_plan), the hero at the start his
# way names; `otherwise` for any other world.
func _enter_fixed_or(w: int, entrance: int, otherwise: Callable) -> void:
	var id := int(quest)
	var own := _sno((plan.get("record", {}) as Dictionary).get("snoWorldStartLocation"))
	var from := int(plan.get("world", -1))
	if not Game.run(func():
			if own <= 0 or (Game.storage.world_layout(w).get("chunks", []) as Array).is_empty():
				return {}
			var p := _read_plan(id, w, entrance)
			if w == own and not p.has("error"):
				var to := Gates.arrival(_ways_known(), from, w, entrance, func(c): return Game.storage.condition_holds(c))
				p["start"] = to.get("position", p.start)
			return p if int(p.get("world", -1)) == w and p.get("start", Vector3.INF) != Vector3.INF else {},
		func(p):
			if p.is_empty() or view == null or not is_instance_valid(view):
				otherwise.call()
				return
			print("prologue: the quest goes on in world %d, a fixed layout; the hero at %s" % [w, (p.start as Vector3).snapped(Vector3.ONE * 0.1)])
			if runner != null and is_instance_valid(runner):
				_carried = runner.to_save()
			_enter_event = w
			if not tiles.is_empty() and Game.storage.has_method("set_layer_labels"):
				Game.storage.set_layer_labels(false, PackedInt64Array())
			tiles = {}
			came_from = {}
			plan = p
			_place_next = {"from": p.start, "to": p.start, "at": p.start, "layers": []}
			_drop_world()
			_start(p)):
		Game.ask_again(self, _enter_fixed_or.bind(w, entrance, otherwise))


# The world that stands goes, saved without a place in it (`plan` is that of the next one already).
func _drop_world() -> void:
	world_from = Vector3.INF
	_autosave("leaving a world")
	_hero_numbers = Callable()   # (they are of the hero who goes)
	if view != null and is_instance_valid(view):
		view.leave_in_parts()
	for n in [runner, objective, subtitle, view]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	runner = null
	view = null
	_areas_in = []
	_way_out_armed = false
	_ahead_first = NO_WORLD_YET
	_came_in = Vector3.INF


func _on_world_wanted(w: int, entrance := 0) -> void:
	if _changing or view == null or not is_instance_valid(view) or view.hero == null:
		return
	if not came_from.is_empty() and w == int(came_from.world):
		# (by the way of these tiles that leads there: the gate of Temis is not where he went aboard)
		for g in tiles.get("portals", []):
			if int(g.get("world", -1)) == w and int(g.get("entrance_to_find", 0)) > 0:
				_leave_by(g)
				return
		_leave_tiles()
		return
	if w == int(plan.get("world", -1)) or not tiles.is_empty() and w == int(tiles.get("world", -1)):
		return
	_changing = true
	var seed := dungeon_seed if dungeon_seed > 0 else (1 if auto else randi_range(1, 0x3fffffff))
	print("prologue: the quest's way leads into world %d (seed %d, %d tiles long)" % [w, seed, DUNGEON_LENGTH])
	_show_loading(true)      # from the step over the threshold: its tiles take seconds to read
	_enter_fixed_or(w, entrance, func(): _enter_tiles(w, seed, entrance))


func _enter_tiles(w: int, seed: int, entrance := 0) -> void:
	_read_tiles_then(w, seed, DUNGEON_LENGTH, func(d: Dictionary):
		if not bool(d.ok) or d.start == Vector3.INF:
			# a world of a fixed layout, or tiles without a player start: not entered
			print("prologue: world %d is not entered: %s" % [w, "no player start among its tiles" if bool(d.ok) else "no tiles (%s)" % String(d.note)])
			_changing = false
			_show_loading(false)
			if runner != null and is_instance_valid(runner):
				runner.world_refused(w)
			return
		var hero = view.hero
		if not came_from.is_empty():      # from one world of tiles into another: the way out still leads to where he came from
			came_from["tiles_from"] = int(tiles.get("world", -1))
			_swap_to_tiles(d, d.start, int(d.world))
			return
		came_from = {"world": int(plan.get("world", -1)), "at": hero.position, "from": world_from, "to": world_to,
			"layers": world_layers.duplicate(), "plan": plan}
		_swap_to_tiles(d, d.start, int(d.world)), null, null, entrance)


# The quest waits for the death of an actor no layer places. The game's server puts down a prefab
# that holds it (for the prologue's miniboss: Prologue_ManualBossFight, with its trigger and
# its points); no record points to that prefab, so the standalone marker sets naming the actor are
# looked for (SwStorage.prefabs_naming) and the first that places it is put down at `at`. Ours:
# the place (where the phase before led) and the prefab unturned.
func _on_boss_wanted(area: int) -> void:
	var who = runner
	var v = view
	var layers := Array(plan.layers).map(func(ms): return [int(ms), Transform3D.IDENTITY]) if tiles.is_empty() else []
	var chunks: Array = tiles.get("chunks", [])
	var areas: Array = tiles.get("areas", [])
	Game.run_soon(self, func():
		for c in chunks:
			var at := Transform3D(Basis(c.get("rotation", Quaternion.IDENTITY) as Quaternion), c.get("position", Vector3.ZERO) as Vector3)
			for l in Game.storage.scene_layout(int(c.scene)).get("layers", []):
				layers.append([int(l.get("marker_set", -1)), at])
		var fight := Combat.new(Game.storage)
		return Gates.boss_set(Game.storage, area, layers, areas, func(rec):
			return fight.placements(rec, true).spawners.any(func(sp): return int(fight.monster(int(sp.actor)).get("rarity", 0)) == Combat.Stats.RANK_BOSS)),
		func(r):
			if not is_instance_valid(who) or who != runner or not is_instance_valid(v) or v != view:
				return
			if (r as Dictionary).is_empty() or _encounters.any(func(e): return int(e[0]) == int(r.set)):
				print("prologue: no marker set is known for the boss of area %d" % area)
				who.monster_placed()
				return
			print("prologue: the boss of area %d comes with marker set %d at %s" % [area, int(r.set), (r.xf as Transform3D).origin.snapped(Vector3.ONE * 0.1)])
			_encounters.append([int(r.set), r.xf])
			v.put_spawned(int(r.set), r.xf, func(out):
				if is_instance_valid(who):
					for e in out:
						if int(v.combat.monster(int(e.get("actor", -1))).get("rarity", 0)) == Combat.Stats.RANK_BOSS:
							who.boss_stands(area, e.position)
					who.monster_placed()))


func _on_monster_wanted(actor: int, at: Vector3, count := 1, tries := 0) -> void:
	var done := func():
		if runner != null and is_instance_valid(runner):
			runner.monster_placed()
	if view == null or not is_instance_valid(view) or not view.has_method("place_prefab") or not Game.storage.has_method("prefabs_naming"):
		done.call()
		return
	if _stage_waits.has(actor):      # he was held back till his phase (_later_stages)
		var all: Array = _stage_waits[actor]
		all.sort_custom(func(a, b): return (a.position as Vector3).distance_squared_to(at) < (b.position as Vector3).distance_squared_to(at))
		if view.place_actors(all.slice(0, maxi(1, count)), func(out):
				done.call()
				if runner != null and is_instance_valid(runner) and not (out as Array).is_empty():
					runner.foe_stands(actor, ((out[0] as Dictionary).node as Node3D).position)):
			print("prologue: actor %d comes with his phase, %d of %d" % [actor, maxi(1, count), all.size()])
			_stage_waits.erase(actor)
		elif tries < 1200:
			Game.ask_again(self, func(): _on_monster_wanted(actor, at, count, tries + 1))
		return
	var placed: Dictionary = tiles.get("set_places", {})
	if tiles.is_empty():
		await _foe_place(actor)
	var started := Game.run(func():
		var t0 := Time.get_ticks_msec()
		return _find_set(actor, placed) + [Time.get_ticks_msec() - t0],
		func(r):
			print("prologue: actor %d is placed by prefab %d (%d marker sets name it, looked for in %d ms)" % [actor, int(r[0]), int(r[1]), int(r[2])])
			if view == null or not is_instance_valid(view):
				done.call()
				return
			if int(r[0]) <= 0 or _encounters.any(func(e): return int(e[0]) == int(r[0])):
				# (or of a set that stands already: its boss fell before his phase)
				# no record says where it comes (Rohaksa of 486212, phase 341): it stands there by itself. OURS
				if count > 0 and view.has_method("place_foe"):      # (0: one to talk to, of a prefab or not at all)
					view.place_foe(actor, at, count, func():
						done.call()
						if runner == null or not is_instance_valid(runner) or view.ambient == null or not is_instance_valid(view.ambient):
							return
						for a in view.ambient.actors:
							if int(a.get("actor", -1)) == actor and not a.get("dead", false) and is_instance_valid(a.get("node")):
								runner.foe_stands(actor, (a.node as Node3D).position)
								break)
				else:
					done.call()
				return
			_put_prefab(int(r[0]), at, done, 0, actor if count == 0 else -1, actor)
			if placed.has(int(r[0])):
				_encounters.append([int(r[0]), placed[int(r[0])]]))      # (once)
	if not started:
		if tries < 1200:      # (the worker may read for minutes after a save is loaded)
			Game.ask_again(self, func(): _on_monster_wanted(actor, at, count, tries + 1))
		else:
			done.call()


# A small quest whose marker nothing of the world holds: the set that places it is put down with that marker at `at`,
# unturned (OURS), and its markers are told to the quests.
var _encounters := []   # those put down: [marker set, Transform3D]

func _on_encounter_wanted(small: int, at: Vector3, done: Callable) -> void:
	if view == null or not is_instance_valid(view):
		done.call()
		return
	# (asked every 0.3 s it came minutes late beside the reading of the world: Astaroth, 549187)
	var stand: Array = Array(view.layer_sets) if tiles.is_empty() else []
	var in_world := int(view.auto_world)
	Game.run_soon(self, func():
			# a layer of this world holds that set as a prefab: there it stands, turned and changed as its marker has it (the
			# demons on the roofs, 1024174 in 1193924, "Caldeum_Escort_Roof_Demons": at the goal's marker, 55 m off, they came
			# out on a roof nobody gets to)
			var sets := Array(Game.storage.prefabs_naming(small))
			var held: Dictionary = Game.storage.layers_naming(PackedInt64Array(sets)) if not stand.is_empty() and not sets.is_empty() and Game.storage.has_method("layers_naming") else {}
			# (layers_naming looks at those of a quest's label alone: "(CMP_...)". The stronghold's private layer 1587899 holds both
			# small quests of Kichuk, and a second camp of 1572533 was put down 40 m beside the first)
			for l in (stand if not sets.is_empty() else []):
				if not held.values().any(func(ls): return int(l) in ls):
					for x in Game.storage.links(int(l)):
						if int(x.sno) in sets:
							held[int(x.sno)] = Array(held.get(int(x.sno), [])) + [int(l)]
			for ms in sets:
				for l in held.get(int(ms), []):
					if int(l) in stand:
						var of := Gates.blank()
						Gates.collect(Game.storage, int(l), Transform3D.IDENTITY, of)
						if (of.markers as Dictionary).values().any(func(m): return int(m.sno) == small):
							return [int(l), of.markers, null]
			# or a layer of this world that no subzone lists and that stands now by its own condition (1667659, "Naha_CMP_Kichuk
			# (CMP_BossFight)"): it is put down
			if not stand.is_empty() and in_world > 0:
				for ms in sets:
					for l in held.get(int(ms), []):
						var name := String(Game.storage.sno_info(int(l)).get("name", ""))
						var lr = JSON.parse_string(Game.storage.record_json(int(l)))
						if not (lr is Dictionary) or _sno(lr.get("snoCampaignEnableCondition")) <= 0 or not Game.storage.condition_holds(_sno(lr.snoCampaignEnableCondition)) \
								or _zone_world(name.substr(0, maxi(name.find(" ("), 0))) != in_world:
							continue
						var its := Gates.blank()
						Gates.collect(Game.storage, int(l), Transform3D.IDENTITY, its)
						return [int(l), its.markers, null, true]
			for ms in sets:
				var d := Gates.blank()
				Gates.collect(Game.storage, int(ms), Transform3D.IDENTITY, d, {}, {}, 1)
				for k in d.markers:
					if int(d.markers[k].sno) == small:
						return [int(ms), d.markers, d.markers[k].position]
			return [-1],
		func(r):
			if int(r[0]) <= 0 or view == null or not is_instance_valid(view) or runner == null or not is_instance_valid(runner):
				print("prologue: small quest %d has no marker set of its own" % small)
				done.call()
				return
			if r[2] == null:
				_encounters.append([int(r[0]), Transform3D.IDENTITY])      # (its spawners are asked for there)
				if r.size() > 3:
					_lay_sets(view, "a layer that holds the small quest %d is put down" % small, [[int(r[0])], r[1]])
				(runner.markers as Dictionary).merge(r[1])
				print("prologue: small quest %d stands in layer %d of this world" % [small, int(r[0])])
				done.call()
				return
			var from: Vector3 = at - (r[2] as Vector3)
			# (in a world of tiles its place may be known: world_gates.gd small_arena)
			var stands: Transform3D = (tiles.get("set_places", {}) as Dictionary).get(int(r[0]), Transform3D(Basis.IDENTITY, from))
			from = stands.origin
			_encounters.append([int(r[0]), stands])
			for k in r[1]:
				if not runner.markers.has(k) or runner.markers[k].get("to_come", false):
					runner.markers[k] = (r[1][k] as Dictionary).duplicate()      # (with its trigger's shape)
					runner.markers[k].position = stands * (r[1][k].position as Vector3)
					runner.markers[k]["turn"] = stands.basis.get_rotation_quaternion() * (r[1][k].get("turn", Quaternion.IDENTITY) as Quaternion)
			print("prologue: small quest %d: its marker set %d put down at %s (OURS)" % [small, int(r[0]), (stands * (r[2] as Vector3)).snapped(Vector3.ONE * 0.1)])
			_put_prefab(int(r[0]), from, done, 0))


# A phase waits for an actor group nobody of stands: the layers' spawners put it out.
func _on_groups_wanted(groups: Array, waves: bool, again := false) -> void:
	var who = runner
	var v = view
	# where: the world's layers; in a world of tiles the layers the quests name, then all of its tiles'
	var sets := [Array(plan.layers).map(func(ms): return [int(ms), Transform3D.IDENTITY])]
	if not tiles.is_empty():
		var chunks: Array = tiles.chunks
		var named: Array = tiles.get("named", [])
		var of := func(all: bool) -> Array:
			var out := []
			for c in chunks:
				var at := Transform3D(Basis(c.get("rotation", Quaternion.IDENTITY) as Quaternion), c.get("position", Vector3.ZERO) as Vector3)
				for l in Game.storage.scene_layout(int(c.scene)).get("layers", []):
					if all or int(l.get("marker_set", -1)) in named:
						out.append([int(l.get("marker_set", -1)), at])
			return out
		sets = [of.bind(false), of.bind(true)]
	if not _encounters.is_empty():
		sets.push_front(_encounters.duplicate())
	v.spawn_phase = int(who.current)
	v.spawn_need = int((who.asks if who.asks != null else who).waves_need)
	# a small quest's waves end with its own phase (848427, phase 5: ten ghosts, then those left are to fall)
	var going := Callable()
	var asker: WeakRef = weakref(who.asks) if who.asks != null else null
	if who.asks != null:
		var small: WeakRef = weakref(who.asks)
		var its := int(who.asks.current)
		going = func(): return small.get_ref() != null and int(small.get_ref().current) == its
	while who != null and is_instance_valid(who) and v != null and is_instance_valid(v) and v == view:
		if v.spawn_groups(sets, groups, func(made):
				if is_instance_valid(who):
					if (made as Array).is_empty() and not waves and not again:
						_group_prefab(groups, who)
						return
					who.things_placed(made)
					who.monster_placed()
					if asker != null and asker.get_ref() != null:
						asker.get_ref().groups_placed()
					if (made as Array).is_empty() and not waves:
						who.groups_missing(groups), waves, going):
			return
		# (as Game.run_soon: looked at once a frame, the panels' readers were there first, and after a load the foes of the
		# phase, an ambush, came 22 s late)
		Game.wanted = true
		if Game._busy:
			await Game.first_turn
		else:      # (kept for the ground: no job's end may come)
			await get_tree().process_frame


# Nothing that was read holds the groups: a marker set of no scene does, one the game's server puts down (0x1028ac18, the
# place phase 227 of 2401788 waits at: 13 quests of the chains). OURS: it goes where the phase before led, unturned, as a
# foe's (_on_monster_wanted); then its spawners are asked.
func _group_prefab(groups: Array, who) -> void:
	var at: Vector3 = who.last_target if who.last_target != Vector3.INF else view.hero.position
	Game.run_soon(self, func():
		for g in groups:
			if str(g).contains("@"):      # (a group of a set that is named: no other is looked for)
				continue
			var n := String(g).hex_to_int() if g is String else int(g)
			for ms in Game.storage.prefabs_naming(n if n < 0x80000000 else n - 0x100000000):
				if String(Game.storage.record_json(int(ms))).contains(str(g)):
					return int(ms)
		return -1,
		func(ms):
			if not is_instance_valid(who) or who != runner or view == null or not is_instance_valid(view):
				return
			if int(ms) <= 0 or _encounters.any(func(e): return int(e[0]) == int(ms)):
				who.monster_placed()
				who.groups_missing(groups)
				return
			print("prologue: the groups %s are of marker set %d, which no layer names: put down at %s (OURS)" % [str(groups), int(ms), at.snapped(Vector3.ONE * 0.1)])
			_encounters.append([int(ms), (tiles.get("set_places", {}) as Dictionary).get(int(ms), Transform3D(Basis.IDENTITY, at))])
			_put_prefab(int(ms), at, func():
				if is_instance_valid(who) and who == runner:
					_on_groups_wanted(groups, false, true), 0, -1, -1, groups))


# A prefab of a fight in stages holds the same foe more than once (elias_boss_eyeRoom_01, and _02 twice, with a second gate
# before the chamber behind: 577901): _01 falls in phase 52 of 574680, _02 is another phase's (50), after the petals. Each
# comes with the phase that names him (_on_monster_wanted), as many as it needs, where the prefab has him, the nearest
# first. The gates that came with them have actor groups, by which the game's server calls them; no record says when, and
# they are not put out (HYPOTHESIS).
var _stage_waits := {}      # actor -> [entries of place_actors] held back

func _later_stages(placed: Array, named: int) -> void:
	var stem := func(id: int) -> String: return String(Game.storage.sno_info(id).get("name", "")).rstrip("0123456789")
	var mine: String = stem.call(named)
	var others := placed.filter(func(e): return int(e.actor) != named and mine.ends_with("_") and stem.call(int(e.actor)) == mine)
	if others.is_empty():
		return
	for a in view.ambient.actors.duplicate():
		for e in placed:
			if not is_same(a.get("node"), e.get("node")) or int(e.actor) == named or (e.get("groups", []) as Array).is_empty():
				continue
			if runner.names_actor(int(e.actor)) or (e.groups as Array).any(func(g): return runner.names_group(g)):
				continue      # (this very phase)
			if e in others or a.get("door", false):
				print("prologue: actor %d (%s) of the prefab waits for a later stage" % [int(e.actor), String(Game.storage.sno_info(int(e.actor)).get("name", ""))])
				if e in others:
					var one := {}
					for k in ["actor", "position", "rotation", "scale", "groups"]:
						if e.has(k):
							one[k] = e[k]
					(_stage_waits.get_or_add(int(e.actor), []) as Array).append(one)
				view.ambient.take_out(a)


# The one the quest spoke with gives way to the same one put down for the fight: the scene's Valtha (592558:471, team 1) and that
# of her small quest (1032772:1, team 19) stood there both. OURS: the game's server takes the first away. One still hidden waits
# for a later phase, and stays: Lorath of quest 1120730's phase 465 (1286250:5) was gone with the fight of phase 462, 40 m away.
func _spoken_give_way(placed: Array) -> void:
	if view.ambient == null:
		return
	for a in view.ambient.actors.duplicate():
		if a.has("put") or a.get("dead", false) or not is_instance_valid(a.get("node")) or not (a.node as Node3D).visible:
			continue
		if placed.any(func(e): return int(e.actor) == int(a.get("actor", -1)) and not is_same(e.get("node"), a.node)) and runner.is_spoken_to(a):
			print("prologue: actor %d gives way to the one put down for the fight (OURS)" % int(a.actor))
			view.ambient.take_out(a)


# `speaker`: the one of it the quest has a talk with first: till a phase waits for his fall all of it keeps the peace.
# `groups`: those the phase has to do with: what of the prefab is of them is a place of the phase.
func _put_prefab(prefab: int, at: Vector3, done: Callable, tries: int, speaker := -1, named := -1, groups := []) -> void:
	if view == null or not is_instance_valid(view):
		done.call()
		return
	var said: Dictionary = _foe_sets.get("%d:%d" % [int(runner.world), prefab], {}) if tiles.is_empty() and runner != null and is_instance_valid(runner) else {}
	var stands: Transform3D = (tiles.get("set_places", {}) as Dictionary).get(prefab, said.get("xf", Transform3D(Basis.IDENTITY, at)))
	if not view.place_prefab(prefab, stands, func(res):
			# the prefab's markers with actor groups (its trigger) are told to the quest
			if runner != null and is_instance_valid(runner):
				for a in res.get("all", []):
					runner.placed_things[int(a.sno)] = a.position      # (one without a model too: the switch under the petals)
					if not (a.get("groups", []) as Array).is_empty():
						runner.placed_markers.append(TriggerShape.put({"position": a.position, "groups": a.groups, "name": String(Game.storage.sno_info(int(a.sno)).get("name", ""))},
							a.get("shape", {}), a.rotation))
				if not groups.is_empty():
					runner.things_placed((res.get("all", []) as Array).filter(func(a): return (a.get("groups", []) as Array).any(func(g): return g in groups)) \
						.map(func(a): return {"actor": int(a.sno), "position": a.position, "groups": a.groups}))
				print("prologue: prefab %d: %d of its markers carry actor groups (told to the quest)" % [prefab, runner.placed_markers.size()])
				if view.ambient != null and named > 0:
					_later_stages(res.get("actors", []), named)
				_spoken_give_way(res.get("actors", []))
				for a in (view.ambient.actors if speaker > 0 and view.ambient != null else []):
					if not (res.get("actors", []) as Array).any(func(e): return is_same(e.get("node"), a.get("node"))):
						continue
					if int(a.get("actor", -1)) == speaker or not (Game.storage != null and view.ambient._facts(int(a.actor)).get("operable", false)):
						a["peace"] = true
						a.walk = false      # he stands where his marker has him
						a.path_i = (a.path as PackedVector3Array).size()
						_at_peace.append(a)
					if int(a.get("actor", -1)) == speaker:
						runner.foe_stands(speaker, (a.node as Node3D).position)
			done.call(), said.get("custom", {})):
		if tries < 1200:
			Game.ask_again(self, func(): _put_prefab(prefab, at, done, tries + 1, speaker, named, groups))
		else:
			done.call()


# Worker: the world of tiles and its ways; `then` on the main thread. Waits for the worker.
# `named`: the marker sets that were named when the world was first built (a save's), else those of the quest now in
# play and of the next ones of its chain.
func _read_tiles_then(w: int, seed: int, length: int, then: Callable, named = null, rooms = null, entrance := 0) -> void:
	var q := int(quest)
	if not Game.run(func():
			var got = Gates.read_tiles(Game.storage, w, seed, length, named if named is Array else _named_sets(q),
				rooms if rooms is Array else Gates.rooms(Game.storage, w, _quests_ahead(q)))
			if got is Dictionary and bool(got.get("ok", false)):
				Gates.enter_by_name(got, _ways_known(), entrance)
				var ahead := _quests_ahead(q).map(func(i): return JSON.parse_string(Game.storage.record_json(int(i))))
				Gates.place_sets(Game.storage, got, ahead)
				Gates.start_by_quest(Game.storage, got, ahead)
			_weather_learn(-1, w, q, got.get("chunks", []) if got is Dictionary else [])      # its light, with it
			return got, then):
		Game.ask_again(self, func(): _read_tiles_then(w, seed, length, then, named, rooms, entrance))


# The world that stands goes; the world of tiles `d` comes with the hero at `at`. `entered`: the
# world whose event 49 the quest hears there (-1 for a continued game: he was inside already).
func _swap_to_tiles(d: Dictionary, at: Vector3, entered: int) -> void:
	_changing = true
	tiles = d
	_enter_event = entered
	var phase := -1
	if runner != null and is_instance_valid(runner):
		_carried = runner.to_save()
		phase = int(runner.current)
	plan = _tiles_plan(came_from.plan, at)
	_show_loading(true)
	_stage_waits = {}
	print("prologue: world of tiles %d: %d tiles (%s), %d ways out, %d level area volumes, %d markers; the hero at %s" % [int(d.world),
		(d.chunks as Array).size(), String(d.note), (d.portals as Array).size(), (d.areas as Array).size(), (d.markers as Dictionary).size(), at.snapped(Vector3.ONE * 0.1)])
	print("prologue: the tiles' labelled layers on: %s; the quests' rooms [scene, in, out, label]: %s, those standing: %s" % [str((d.get("labels", {}) as Dictionary).values()),
		str(d.get("rooms", [])), str((d.chunks as Array).filter(func(c): return int(c.scene) >> 24 > 0).map(func(c): return [int(c.scene) >> 24, String(c.get("name", "")), c.position]))])
	_autosave("leaving a world")
	_hero_numbers = Callable()   # (they are of the hero who goes)
	if view != null and is_instance_valid(view):
		view.leave_in_parts()
	for n in [runner, objective, subtitle, view]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	runner = null
	view = null
	_areas_in = []
	_way_out_armed = false
	_ahead_first = NO_WORLD_YET
	_came_in = Vector3.INF
	world_from = at
	world_to = at
	world_layers = []
	var args := PackedStringArray(["--dungeon=%d,%d,%d" % [int(d.world), int(d.seed), int(d.length)],
		"--play=%f,%f,%f" % [at.x, at.y, at.z], "--game-view", "--no-effects"])
	if actor > 0:
		args.append("--actor=%d" % actor)
	_land_now(int(d.world), [])
	Game.storage.set_quest_progress(_progress(phase))
	Game.extra_args = args
	view = load("res://viewer/scenes.tscn").instantiate()
	view.dungeon_chunks = d.chunks   # built once, by read_tiles
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(view)
	move_child(status, -1)
	view.world_shown.connect(_opening, CONNECT_ONE_SHOT)


# Through a way out: the world left for the tiles stands again, the hero where he left it.
# Out through the door the quest opened: to where the chain's next quest starts in the world outside, else to where he
# came from. OURS (quest_runner.gd _door_out).
func _leave_ahead() -> void:
	var done := done_quests + [quest]
	var from := int(quest)
	if not Game.run(func():
			var next: int = Chains.next(Chains.read(Game.storage), done, from)
			var q = JSON.parse_string(Game.storage.record_json(next)) if next > 0 else null
			if not (q is Dictionary) or not (q.get("snoWorldStartLocation") is Dictionary) or not (q.get("vecStartLocation") is Array):
				return [next, -1, null]
			return [next, int(q.snoWorldStartLocation.get("sno", -1)), q.vecStartLocation],
		func(r):
			if tiles.is_empty() or came_from.is_empty():
				return
			if int(r[1]) == int(came_from.world) and r[2] is Array and r[2].size() == 3:
				came_from["at"] = Vector3(r[2][0], r[2][1], r[2][2])
				came_from["from"] = came_from.at
				print("prologue: the way ahead comes out where quest %d starts" % int(r[0]))
			_leave_tiles()):
		Game.ask_again(self, _leave_ahead)


# A way out that names an entrance of the world he came from (dwEntranceNameToFind) comes out there, not where he went in:
# the back door of the Temple of the Primes, 10989, beside Taissa on her ledge. The start of that name (dwEntranceName)
# is looked for in the layers that stood there, those of the quest and those it names, prefabs and all.
var _way_asked := false
func _leave_by(g: Dictionary) -> void:
	# (one back to "the world one came from" names no world, and so no entrance of it)
	var want := int(g.get("entrance_to_find", 0)) if int(g.world) == int(came_from.world) else 0
	var areas: Array = runner.areas_awaited() if runner != null and is_instance_valid(runner) else []
	var far: bool = Gates.far_way(tiles, g)
	if want <= 0 and areas.is_empty() and not far:
		_leave_tiles()
		return
	if _way_asked:
		return
	_show_loading(true)
	var sets := {}
	for l in [came_from.get("layers", []), plan.get("layers", [])]:
		for x in l:
			sets[int(x)] = true
	var id := int(quest)
	var inside := int(tiles.world)
	var outer := int(came_from.world)
	_way_asked = Game.run(func():
			if want <= 0:
				return Gates.back_door(Game.storage, sets.keys(), inside, outer, areas, far)
			for x in _named_sets(id):
				sets[int(x)] = true
			var out := Gates.blank()
			var read := {}
			for x in sets:
				Gates.collect(Game.storage, x, Transform3D.IDENTITY, out, {}, read)
				for s in out.starts:
					if int(s.get("entrance", 0)) == want:
						return s.position
			# (a start of another land, whose layers did not stand there: the game's own list of them)
			for s in _ways_known().get("starts", []):
				if int(s.world) == outer and int(s.entrance) == want:
					return s.position
			return Vector3.INF,
		func(at):
			_way_asked = false
			if tiles.is_empty() or came_from.is_empty():
				_show_loading(false)
				return
			if at is Vector3 and at != Vector3.INF:
				came_from["at"] = at
				came_from["from"] = at
				print("prologue: the way out comes to entrance %d, at %s" % [want, (at as Vector3).snapped(Vector3.ONE * 0.1)])
			elif want > 0:
				print("prologue: entrance %d is in none of %d layers: he comes out where he went in" % [want, sets.size()])
			_leave_tiles())


func _leave_tiles() -> void:
	if _changing or tiles.is_empty() or came_from.is_empty():
		return
	_changing = true
	_show_loading(true)
	var back := came_from
	var p: Dictionary = back.plan
	print("prologue: the hero leaves the world of tiles %d for world %d at %s" % [int(tiles.world), int(back.world), (back.at as Vector3).snapped(Vector3.ONE * 0.1)])
	if runner != null and is_instance_valid(runner):
		_carried = runner.to_save()
	_enter_event = int(back.world)
	if Game.storage.has_method("set_layer_labels"):
		Game.storage.set_layer_labels(false, PackedInt64Array())   # the outer world: every layer of its scenes
	tiles = {}
	came_from = {}
	plan = p
	# the part of the outer world that stood; a later quest's objective, where it has one
	_place_next = {"from": back.from if back.from != Vector3.INF else back.at, "to": p.goal if p.get("goal", Vector3.INF) != Vector3.INF else back.to,
		"at": back.at, "layers": back.layers}
	if _place_next.to == Vector3.INF:
		_place_next.to = back.at
	_drop_world()
	_start(p)


# ---- the way by a waypoint (ui_world_map.gd) ----

## Why he may not go by a waypoint now ("" : he may). OURS, and its words (rules world_map.no_travel...): not in a fight, a film, a talk, or dead.
func why_no_travel() -> String:
	if _changing or Game.busy and view == null or view == null or not is_instance_valid(view) or view.hero == null or not is_instance_valid(view.hero) \
			or igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing")) \
			or runner != null and is_instance_valid(runner) and bool(runner.talking) or "down" in view.hero and bool(view.hero.down):
		return Rules.text("world_map.no_travel", "Teraz nie możesz podróżować.")
	var fight = view.get("combat")
	if fight != null and fight.fighting() and not Rules.flag("world_map.travel_in_fight", false):
		return Rules.text("world_map.no_travel_fight", "Nie możesz podróżować podczas walki.")
	return ""


## The hero comes to `at` (waypoint of level area `area`) of the outer world `world`: that world is laid again round it, as when he leaves tiles,
## with the quest as it stands. Out of tiles too (the world he came from). Whether he goes.
func travel_to(at: Vector3, area: int, world: int) -> bool:
	var inside := not tiles.is_empty() and not came_from.is_empty()
	if why_no_travel() != "" or not tiles.is_empty() and not inside or world != int(came_from.world if inside else plan.get("world", -1)):
		return false
	_changing = true
	_show_loading(true)
	print("prologue: the hero goes by the waypoint of %d to %s" % [area, at.snapped(Vector3.ONE * 0.1)])
	if runner != null and is_instance_valid(runner):
		_carried = runner.to_save()
	var p: Dictionary = (came_from.plan if inside else plan).duplicate()
	p["level_area"] = area
	var layers: Array = (came_from.layers if inside else world_layers).duplicate()
	if inside:
		_enter_event = world
		if Game.storage.has_method("set_layer_labels"):
			Game.storage.set_layer_labels(false, PackedInt64Array())
	tiles = {}
	came_from = {}
	plan = p
	_place_next = {"from": at, "to": at, "at": at, "layers": layers}
	_drop_world()
	_start(p)
	return true


# The quest runner is set up in the world that stands: the "entered world" event of a change of
# world, the loaded layers' spawners' monsters read ahead (scenes.gd warm_spawners).
func _world_stands() -> void:
	_changing = false
	_world_wait = 0.0
	if view != null and is_instance_valid(view) and view.has_method("warm_spawners"):
		view.warm_spawners()
		for g in tiles.get("portals", []):
			if g.get("made", false):
				print("prologue: these tiles hold no way out: a portal back stands at %s (OURS)" % (g.position as Vector3).snapped(Vector3.ONE * 0.1))
				view.place_foe(int(g.sno), g.position, 0, Callable())
	var w := _enter_event
	_enter_event = -1
	if w > 0 and runner != null and is_instance_valid(runner):
		runner.entered_world(w)


func _areas_of(p: Vector3) -> Array:
	var now: Array = Gates.areas_at(tiles.get("areas", []), p)
	if view.get("area_sound") != null and is_instance_valid(view.area_sound):
		for a in Gates.areas_at(view.area_sound.level_areas, p):
			if not (a in now):
				now.append(a)
		var grid := int(view.area_sound.area_at(p))
		if grid > 0 and not (grid in now):
			now.append(grid)
	# a world of tiles: its main area, where no volume says another of its own
	if int(tiles.get("main_area", -1)) > 0 and not now.any(func(a): return a in tiles.own_areas):
		now.append(int(tiles.main_area))
	return now


# Places of a level area on the scenes' area grids round the hero, the nearest to their middle first (at most 12).
const AREA_FAR := 150.0   # ours: m to each side looked at
const AREA_STEP := 5.0

func _area_ground(area: int) -> Array:
	if view == null or not is_instance_valid(view) or view.get("area_sound") == null or not is_instance_valid(view.area_sound) or view.hero == null:
		return []
	var from: Vector3 = view.hero.position
	var out := []
	var mid := Vector3.ZERO
	var n := int(AREA_FAR / AREA_STEP)
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var p := from + Vector3(i, j, 0) * AREA_STEP
			if int(view.area_sound.area_at(p)) == area:
				var f = Game.storage.nav_floor(p, 24)
				if f != null:
					out.append(f)
					mid += f
	if out.is_empty():
		return out
	mid /= out.size()
	out.sort_custom(func(a, b): return mid.distance_squared_to(a) < mid.distance_squared_to(b))
	return out.slice(0, 12)


# The nearest place of a level area by the way there, as the world's map shows it (far_way.gd round_about): the hero is in
# the area as he comes to it. Vector3.INF: the map shows no way to any of it within `quests.area_way_reach` metres.
func _area_way(area: int, from: Vector3) -> Vector3:
	if view.world_chunks.is_empty():
		return Vector3.INF
	var places: PackedVector2Array = await FarWay.round_about(Game, view, view.world_chunks, from, Rules.num("quests.area_way_reach", 250.0))
	var until := Time.get_ticks_usec() + 3000
	for p in places:
		if not _stands():
			return Vector3.INF
		var at := Vector3(p.x, p.y, from.z)
		if int(view.area_sound.area_at(at)) == area:
			var f = Game.storage.nav_floor(at, 24)
			return f if f != null else at
		if Time.get_ticks_usec() > until:
			await get_tree().process_frame
			until = Time.get_ticks_usec() + 3000
	return Vector3.INF


func _stands() -> bool:
	return not _changing and view != null and is_instance_valid(view) and view.get("area_sound") != null and is_instance_valid(view.area_sound)


# Whether the quest came to want this world while the hero already stood here: a phase that begins in the gate's reach takes
# him in at once. (One that wanted it when he came waits till he has walked off, or he would go back in where he came out.)
func _way_wanted_since(w: int) -> bool:
	return w > 0 and w == runner.world_ahead() and w != _ahead_first


# OURS: whether a blow, a dodge or a foe he runs at has brought the hero where he is, not the wish to leave.
func _in_the_fray() -> bool:
	var h = view.hero
	return float(h.evading) > 0.0 or float(h.attacking) > 0.0 or h.attack_target != null


# OURS: whether the hero only goes past a way into another world: his own way leads on, and ends out of its reach.
func _passes_by(at: Vector3) -> bool:
	var h = view.hero
	return h.path_i < h.path.size() and h.path[h.path.size() - 1].distance_to(at) > Rules.num("world.portal_reach", 1.5) * 2.0


# The camera of the place the hero stands in (observers.gd): a volume's, else his level area's.
func _camera_watch(p: Vector3, areas: Array) -> void:
	var hero = view.hero
	if hero.get("observers") == null or not Rules.flag("play.place_cameras", true):
		return
	var of := Observers.of_areas(areas)
	if of > 0:
		hero.observers.claim("area", Observers.known(of), Observers.RANK.AREA)
	elif of == 0:
		hero.observers.let_go("area")
	var volumes: Array = view.area_sound.observers if view.get("area_sound") != null and is_instance_valid(view.area_sound) else []
	var facts := {}
	if volumes.any(func(v): return int(v.active_if) > 0 and Observers.inside(v, p)):
		facts = runner._facts_of_play()
	var id: int = Observers.at(volumes, p, func(c): return Game.storage.condition_holds(c), func(c): return QuestConditions.holds(c, facts))
	if id > 0:
		if not hero.observers.claims("volume"):
			print("prologue: the camera of a volume, observer %d" % id)
		hero.observers.claim("volume", Observers.known(id), Observers.RANK.VOLUME)
	else:
		hero.observers.let_go("volume")


# Each WORLD_TICK: the level areas the hero stands in (the tiles' MarkerLevelAreaVolumeData
# volumes and the scenes' own area grids, area_sound.gd area_at) are told to the quest when they
# change (events 50 and 72), and a way out the hero walks into is taken.
# The reach of the ways near `p` whose own place nobody can stand at: to the nearest one where one can. OURS.
static func _fit_ways(ways: Array, p: Vector3) -> void:
	for way in ways:
		if not way.has("fitted") and p.distance_to(way.position) < 8.0:
			way["fitted"] = true
			var stand = Game.storage.nav_stand(way.position, 8)
			if stand != null:
				var need: float = (stand as Vector3).distance_to(way.position) + 0.6
				if need > float(way.radius):
					print("prologue: the way out at %s is reached from %.1f m" % [(way.position as Vector3).snapped(Vector3.ONE * 0.1), need])
					way.radius = need


# ... and one the phase waits to be used is used from there too (the eye over the edge in the prison of Inarius, 2419237:534).
func _reach_ways(ways: Array) -> void:
	for way in ways:
		var key := "%d:%d" % [int(way.get("set", -1)), int(way.get("id", -1))]
		if way.has("fitted") and runner.waits_for_use(key):
			for a in view.ambient.near(way.position, 1.0):
				if runner.stands_at(a, key):
					a["used_from"] = float(way.radius)


func _world_watch(dt: float) -> void:
	_world_wait -= dt
	if _world_wait > 0.0 or _changing or runner == null or not is_instance_valid(runner) or int(runner.current) < 0 and tiles.is_empty():
		return
	if view == null or not is_instance_valid(view) or view.hero == null or not is_instance_valid(view.hero):
		return
	if igc_player != null and is_instance_valid(igc_player) and bool(igc_player.get("playing")):
		return
	_world_wait = WORLD_TICK
	runner.tile_areas = null if tiles.is_empty() else (tiles.get("areas", []) as Array).map(func(a): return int(a.level_area))
	var p: Vector3 = view.hero.position
	var now := _areas_of(p)
	if view.get("area_sound") != null and is_instance_valid(view.area_sound):
		runner.areas_known(view.area_sound.level_areas)
		runner.portals_known(view.area_sound.portals)
	var left := _areas_in.filter(func(a): return not (a in now))
	var entered := now.filter(func(a): return not (a in _areas_in))
	_areas_in = now
	_title_now(now, p)
	_town_now(now)
	if (not left.is_empty() or not entered.is_empty()) and _land_now(int(runner.world), now):
		_game_turned()
	if not left.is_empty() or not entered.is_empty():
		runner.area_changed(left, entered, _areas_of)
		if not _weather_of.is_empty() and _weather_place() != _weather_of:
			_weather_now()
	_camera_watch(p, now)
	if _changing:
		return
	if _came_in == Vector3.INF:
		_came_in = p
	if _ahead_first == NO_WORLD_YET:
		_ahead_first = runner.world_ahead()
	var off := p.distance_to(_came_in) > Rules.num("world.portal_reach", 1.5)
	if tiles.is_empty():
		if not _ways_open.is_empty():
			_ways_open = PackedInt32Array()
			Game.storage.open_conditions(_targets_open + _facts_open)
			view.show_conditions()
		# a way into another world, used by walking into its reach like the way out (and after he has stood outside it:
		# he comes back beside it)
		var ways: Array = _portals_round()
		if not view.hero.interacted.is_connected(_on_inner_portal):
			view.hero.interacted.connect(_on_inner_portal)
		_fit_ways(ways, p)      # (into the hermitage of 1897953, whose marker stands in the rock: 2.2 m from where the walk ends)
		_reach_ways(ways)
		var way: Dictionary = Gates.portal_at(ways, p, func(c: int): return Game.storage.condition_holds(c))
		if way.is_empty() and runner.world_ahead() > 0:   # OURS: the way the phase leads to is open to him whatever its layer says
			way = Gates.portal_at(ways.filter(func(g): return int(g.world) == runner.world_ahead()), p, func(_c): return true)
		if way.is_empty():
			_way_out_armed = _way_out_armed or off
		elif _inner_end(way) != Vector3.INF:
			if _way_out_armed and not runner.waits_for_use("%d:%d" % [int(way.get("set", -1)), int(way.get("id", -1))]):
				_through_inner(way, "walked into")
		elif int(way.world) != runner.world_ahead() and _in_the_fray():
			_way_out_armed = false   # (he takes it once he has been out of its reach and walks in)
		elif int(way.world) != runner.world_ahead() and _passes_by(way.position):
			pass
		elif (_way_out_armed or _way_wanted_since(int(way.world))) and int(way.world) != int(plan.get("world", -1)):
			_way_out_armed = false
			print("prologue: the hero walks into the way to world %d at %s" % [int(way.world), (way.position as Vector3).snapped(Vector3.ONE * 0.1)])
			_on_world_wanted(int(way.world), int(way.get("entrance_to_find", 0)))
		return
	if came_from.is_empty():
		return
	_open_way_out()
	if runner.world_ahead() > 0:   # the phase leads out of the tiles: its place is the way there
		var by: int = runner.world_by((tiles.portals as Array).map(func(g): return _world_beyond(g)))
		runner.portals_known((tiles.portals as Array).filter(func(g): return _world_beyond(g) == by).map(
			func(g): return {"world": runner.world_ahead(), "position": g.position}))
	if runner.way_ahead != Vector3.INF and p.distance_to(runner.way_ahead) <= Rules.num("world.portal_reach", 1.5):
		runner.way_ahead = Vector3.INF
		_leave_ahead()
		return
	# OURS: one that stands where nobody can (in the thickness of a gate: the Orbei Monastery's) is reached from the nearest
	# place one can stand at
	_fit_ways(tiles.portals, p)
	_reach_ways(tiles.portals)
	if not view.hero.interacted.is_connected(_on_inner_portal):
		view.hero.interacted.connect(_on_inner_portal)
	var g: Dictionary = Gates.portal_at(tiles.portals, p, func(c: int): return Game.storage.condition_holds(c))
	# (one the phase waits to be used is clicked, else its event would be missed)
	if not g.is_empty() and runner.waits_for_use("%d:%d" % [int(g.set), int(g.id)]):
		return
	if not g.is_empty() and _way_out_armed and _inner_end(g) != Vector3.INF:
		_through_inner(g, "walked into")
		return
	if _carried_over():
		return
	_carried_within()
	if g.is_empty():
		_way_out_armed = _way_out_armed or off
	elif _way_out_armed and _world_beyond(g) > 0 and _world_beyond(g) != int(came_from.world) and _world_beyond(g) == runner.world_ahead():
		_way_out_armed = false
		_on_world_wanted(_world_beyond(g), int(g.get("entrance_to_find", 0)))
	elif int(came_from.world) != runner.world_ahead() and _in_the_fray():      # as with the ways of an open world
		_way_out_armed = false
	elif int(came_from.world) != runner.world_ahead() and (_passes_by(g.position) or g.get("made", false) and (runner.goes_on_here() or runner.world_ahead() > 0)):      # (or on the next deck)
		pass
	elif _way_out_armed and (int(g.world_to_choose) == Gates.WORLD_CAME_FROM or int(g.world) == int(came_from.world)):
		_leave_by(g)


# OURS: a phase all of which lies in a third world, with no way there among these tiles, begins there (the ship of quest
# 2128116 is three worlds, 2128109, 2246822 and 2294170, and a script of the game's server takes the hero from deck to deck).
# After `quests.carried_after` seconds, so that what is being said is heard.
var _carry := {}      # {phase, world, since}
func _carried_over() -> bool:
	var after := Rules.num("quests.carried_after", 4.0)
	var w: int = runner.carried_to() if after >= 0.0 else -1
	if w <= 0 or w == int(came_from.get("world", -1)) or (tiles.portals as Array).any(func(g): return _world_beyond(g) == w):
		_carry = {}
		return false
	if int(_carry.get("phase", -1)) != int(runner.current) or int(_carry.world) != w:
		_carry = {"phase": int(runner.current), "world": w, "since": Time.get_ticks_msec()}
	if Time.get_ticks_msec() - int(_carry.since) < after * 1000.0:
		return false
	_carry = {}
	print("prologue: phase %d goes on in world %d, and no way of these tiles leads there: the hero is taken over (OURS)" % [int(runner.current), w])
	_on_world_wanted(w)
	return true


# OURS: a room of these tiles that no way leads into, with a start of its own (Start_Location_0) beside the one the phase
# goes on with: the game's server takes the hero to that start (the vault of Akarat, 1698680, after Eru's rite: 1478621,
# phase 29). After `quests.carried_after` seconds too. Where a shut door is what stops him he is left to open it.
const NO_WAY_AGAIN := 10000    # ms until it is looked at again
const SHUT_NEAR := 8.0         # m from where the way ends
const NEAR_ENOUGH := 5.0       # m from him: a way that ends so near does lead there
var _within := {}              # {phase, since, asked}
func _carried_within() -> void:
	var after := Rules.num("quests.carried_after", 4.0)
	if after < 0.0 or tiles.is_empty() or runner.talking or view == null or not is_instance_valid(view) or view.hero == null:
		return
	var now := Time.get_ticks_msec()
	if int(_within.get("phase", -1)) != int(runner.current):
		_within = {"phase": int(runner.current), "since": now, "asked": 0}
	if now - int(_within.since) < after * 1000.0 or (int(_within.asked) > 0 and now - int(_within.asked) < NO_WAY_AGAIN) or not Game.worker_free():
		return
	_within.asked = now
	var to: Dictionary = Gates.start_beside(runner.waited_markers(), tiles.get("markers", {}))
	for area in (runner.waited_areas() if to.is_empty() else []):      # (or a whole area: the Harbinger's room, phases 101 to 111)
		var start := Gates.area_start(tiles, area)
		if start != Vector3.INF:
			to = {"at": start, "start": start}
			break
	if to.is_empty():
		return
	var hero = view.hero
	var from: Vector3 = hero.position
	var phase := int(runner.current)
	var r := []
	var st = Game.storage
	Game.run(func():
		# (as the hero goes: over climbs and jumps too, by which alone one comes down to the sewers' last hall, 1940583)
		var way := func(there: Vector3, near_by: float) -> PackedVector3Array: return HeroWay.search(st, from, there, near_by, true).path
		r.append(way.call(to.at, 0.0))
		r.append(way.call(to.start, 0.0) if r[0].is_empty() else PackedVector3Array())
		r.append(way.call(to.at, from.distance_to(to.at)) if r[0].is_empty() and r[1].is_empty() else PackedVector3Array()),
		func(_x): _taken_within(r, to, from, phase))


func _taken_within(r: Array, to: Dictionary, from: Vector3, phase: int) -> void:
	if runner == null or not is_instance_valid(runner) or view == null or not is_instance_valid(view) or view.hero == null:
		return
	var hero = view.hero
	if r.size() < 3 or not (r[0] as PackedVector3Array).is_empty() or not (r[1] as PackedVector3Array).is_empty() \
			or int(runner.current) != phase or runner.talking:
		return
	var end: Vector3 = (r[2] as PackedVector3Array)[-1] if not (r[2] as PackedVector3Array).is_empty() else from
	if end.distance_to(to.at) < NEAR_ENOUGH or end.distance_to(to.start) < NEAR_ENOUGH:
		return
	for a in (hero.ambient.actors if hero.ambient != null else []):
		if a.get("door", false) and not a.get("opened", false) and is_instance_valid(a.get("node")) and (a.node as Node3D).position.distance_to(end) < SHUT_NEAR:
			return
	print("prologue: phase %d goes on at %s, where no way leads: the hero is taken to the start beside it (OURS)" % [phase, (to.at as Vector3).snapped(Vector3.ONE * 0.1)])
	_set_hero(to.start)


# The world a way out of the tiles leads to: its own, or for "the world one came from" that one (quest 525526, phase 127:
# out of the Eldhaime estate).
func _world_beyond(g: Dictionary) -> int:
	if int(g.world_to_choose) != Gates.WORLD_CAME_FROM:
		return int(g.world)
	# OURS: he came from other tiles, and the phase wants him there again
	var before := int(came_from.get("tiles_from", -1))
	return before if before > 0 and before == runner.world_ahead() else int(came_from.get("world", -1))


# OURS: the way out the phase leads to stands open whatever its condition asks. That of the vision of Sescheron (portal 341
# of 1017192) wants a designers' variable (977163, GameVariableIsSet) that the game's server sets.
var _ways_open := PackedInt32Array()
func _open_way_out() -> void:
	var ahead: int = runner.world_ahead()
	var want := PackedInt32Array()
	for g in (tiles.portals if ahead > 0 else []):
		if _world_beyond(g) == ahead:
			for c in [int(g.condition)] + (g.get("layers_if", []) as Array):
				if int(c) > 0 and not _targets_open.has(int(c)) and (_ways_open.has(int(c)) or not Game.storage.condition_holds(int(c))):
					want.append(int(c))
	if want == _ways_open:
		return
	_ways_open = want
	Game.storage.open_conditions(want + _targets_open + _facts_open)
	print("prologue: the way out to world %d is open whatever the conditions %s ask (OURS)" % [ahead, want])
	view.show_conditions()


# The conditions of the world that ask for the hero's level, his bag, his achievements and the like, which the core cannot tell (play_facts.gd):
# read once on the worker, in parts, and judged there each FACTS_EACH s (ours) and after each phase, when the facts are others.
const PlayFacts = preload("res://viewer/play_facts.gd")
const WorldStates = preload("res://viewer/world_states.gd")
const Ledger = preload("res://viewer/quest_ledger.gd")
const FACTS_EACH := 2.0
const FACTS_PART_MS := 60      # of the worker's time at once (ours)
var _facts_open := PackedInt32Array()
var _facts_wait := FACTS_EACH
var _facts_reading := {}
var _facts_read := false
var _facts_at_work := false
var _facts_last := 0          # the facts judged last, as a hash
var states := WorldStates.new()      # the numbers the game's server keeps for the world
var _states_shown := {}      # the states of the world as the land's layers were last asked by
func _watch_facts(dt: float) -> void:
	_facts_wait -= dt
	if _facts_wait > 0.0 or _facts_at_work or runner == null or not is_instance_valid(runner) or int(runner.current) < 0 \
			or view == null or not is_instance_valid(view) or _changing or not Rules.flag("quests.world_by_facts", true) or not Game.worker_free():
		return
	if not _facts_read:
		var state := _facts_reading
		_facts_at_work = Game.run(func():
			WorldStates.read(Game.storage)
			return PlayFacts.read(Game.storage, state, FACTS_PART_MS), func(done):
			_facts_at_work = false
			_facts_read = done
			_facts_wait = 0.0 if done else 0.1)
		return
	_facts_wait = FACTS_EACH
	var facts: Dictionary = runner._facts_of_play().duplicate(true)
	facts.erase("life")      # (it changes with each blow, and no marker asks for it)
	states.turn(facts)
	facts["states"] = WorldStates.values
	if hash(facts) == _facts_last:
		return
	var of := hash(facts)
	_facts_at_work = Game.run(func(): return PlayFacts.held(facts), func(open: PackedInt32Array):
		_facts_at_work = false
		_facts_last = of
		if open == _facts_open or runner == null or not is_instance_valid(runner):
			return
		open = PlayFacts.still(open, runner._facts_of_play())      # (a phase may have gone by meanwhile)
		var new := Array(open).filter(func(c): return not _facts_open.has(c))
		print("prologue: %d conditions of the world hold by the hero's own facts (%d new, %d no longer)" % [open.size(), new.size(), _facts_open.size() + new.size() - open.size()])
		_facts_open = open
		Game.storage.open_conditions(_ways_open + _targets_open + _facts_open)
		var turned := _states_shown != WorldStates.values
		_states_shown = WorldStates.values
		if view != null and is_instance_valid(view) and view.has_method("show_conditions"):
			view.show_conditions(func(r: Dictionary):
				if r.stale:
					_refresh_obstacles()
				if turned:
					_land_layers_again()))


# OURS: the one a phase needs in order to go on (a talk, a use, a kill at his marker) is there though a condition would hide
# him in that very phase (quest_conditions.gd to_open). Before the phase's conditions are asked.
var _targets_open := PackedInt32Array()
func _open_targets() -> void:
	if runner == null or not is_instance_valid(runner):
		return
	_facts_open = PlayFacts.still(_facts_open, runner._facts_of_play()) if not _facts_open.is_empty() else _facts_open
	_facts_wait = 0.0
	Game.storage.open_conditions(_ways_open + _facts_open)      # (those of the phase before no longer)
	var want := PackedInt32Array(QuestConditions.to_open(runner.phases.get(runner.current, {}), plan.get("hiding", {}),
		func(c): return Game.storage.condition_holds(c),
		func(cb): return int(runner.counts.get(int(cb.dwUID), 0)) >= int(cb.get("nNeeded", 1)), runner.allowed)) \
		if Rules.flag("quests.targets_shown", true) else PackedInt32Array()
	Game.storage.open_conditions(_ways_open + want + _facts_open)
	if want != _targets_open and not want.is_empty():
		print("prologue: phase %d: the conditions %s hide the one it waits for: taken as held (OURS)" % [int(runner.current), want])
	_targets_open = want


# ---- portals within one world of tiles ----
# A portal whose world is the one it stands in leads to the start whose dwEntranceName is its dwEntranceNameToFind: the
# flaming portal of the Illusion Woods (235538) to the hall of Veneration, an island no exit leads to, and that hall's own
# (235539) back. The second's start is in a layer nothing names (..._MephistoPortal_Exit), at the first portal's place:
# OURS, without a start a portal leads to the nearest other inner one's place.
# In a world of a fixed layout the starts are those of the game's list (Gates.inner_ends, read with the plan): 365 of 808886
# in the Sightless Eye, that phase 382 of quest 593914 has him use, comes out 350 m away, beside the next phase's place.
func _inner_end(g: Dictionary) -> Vector3:
	if tiles.is_empty():
		return (plan.get("inner_ends", {}) as Dictionary).get(int(g.get("entrance_to_find", 0)), Vector3.INF) if int(g.get("world", -1)) == int(plan.get("world", -2)) else Vector3.INF
	return Gates.inner_end(tiles, g)


var _inner_asked := false
const INNER_NEAR := 8.0      # m, OURS: farther than this from the portal he has gone through already

func _on_inner_portal(a: Dictionary) -> void:
	if not is_instance_valid(a.get("node")):
		return
	var at: Vector3 = (a.node as Node3D).position
	for g in (_portals_round() if tiles.is_empty() else tiles.portals):
		if int(g.sno) == int(a.get("actor", -1)) and at.distance_to(g.position) < 1.0 and _inner_end(g) != Vector3.INF \
				and (int(g.condition) <= 0 or Game.storage.condition_holds(int(g.condition))):
			if _inner_asked:
				return
			_inner_asked = true
			# the quest hears of the use first (it waits for the storage)
			await get_tree().process_frame
			while is_instance_valid(runner) and runner.uses_waiting > 0:
				await get_tree().process_frame
			_inner_asked = false
			# (he may have been taken through meanwhile by walking into it)
			if view != null and is_instance_valid(view) and view.hero != null and (view.hero.position as Vector3).distance_to(g.position) < INNER_NEAR:
				_through_inner(g, "used")
			return


func _portals_round() -> Array:
	return view.area_sound.portals if view != null and is_instance_valid(view) and view.get("area_sound") != null and is_instance_valid(view.area_sound) else []


func _through_inner(g: Dictionary, how: String) -> void:
	var to := _inner_end(g)
	if to == Vector3.INF or view == null or not is_instance_valid(view) or view.hero == null:
		return
	_set_hero(to)
	print("prologue: the hero goes through the portal %d:%d (%s) and comes out at %s" % [int(g.set), int(g.id), how, (view.hero.position as Vector3).snapped(Vector3.ONE * 0.1)])


# He stands at another place of the same tiles.
func _set_hero(to: Vector3) -> void:
	var stand = Game.storage.nav_stand(to, 8)
	var hero = view.hero
	hero._drop_way()
	hero.moving = false
	hero.interact_with = null
	hero.position = stand if stand != null else to
	_came_in = hero.position
	_way_out_armed = false
	_world_wait = WORLD_TICK
	if view.get("combat") != null:
		view.combat._revive_at = hero.position      # OURS: he rises where he came out, the island has no other way in
	if tiles.is_empty():
		_ground_awaited()
	runner.moved()


# A continued game saved in a world of tiles: true when it is being built again (from its seed);
# the hero stands where he was saved, or at the entrance for a save written on the way in.
func _resume_tiles(p: Dictionary) -> bool:
	var d := _resume
	if not (d.get("tiles") is Dictionary) or not (d.get("back") is Dictionary) or int(d.get("quest", -1)) != int(p.get("quest", -2)):
		return false
	_resume = {}
	var t: Dictionary = d.tiles
	var b: Dictionary = d.back
	var vec := func(v) -> Vector3:
		return Vector3(v[0], v[1], v[2]) if v is Array and v.size() == 3 else Vector3.INF
	var at: Vector3 = vec.call(SaveGame.part("body").get("position")) if bool(t.get("inside", false)) else Vector3.INF
	var back_at: Vector3 = vec.call(b.get("at"))
	if back_at == Vector3.INF:
		back_at = p.start
	plan = p
	came_from = {"world": int(b.get("world", p.get("world", -1))), "at": back_at, "from": vec.call(b.get("from")), "to": vec.call(b.get("to")),
		"layers": b.get("layers") if b.get("layers") is Array else [], "plan": p}
	status.text = "Wczytywanie..."
	print("prologue: from the save: the world of tiles %d, seed %d" % [int(t.get("world", -1)), int(t.get("seed", 1))])
	_read_tiles_then(int(t.get("world", -1)), int(t.get("seed", 1)), int(t.get("length", DUNGEON_LENGTH)), func(r: Dictionary):
		if not bool(r.ok) or r.start == Vector3.INF:
			print("prologue: the saved world of tiles cannot be built (%s); the quest goes on outside" % String(r.note))
			came_from = {}
			_place_next = {"from": back_at, "to": p.goal if p.goal != Vector3.INF else back_at, "at": back_at, "layers": b.get("layers") if b.get("layers") is Array else []}
			_start(p)
			return
		# (the tiles stand elsewhere than when it was saved, by another version of the rules that lay them: his place is
		# then under a floor or in a wall)
		if at != Vector3.INF and int(t.get("layout", 0)) != Gates.layout_mark(r):
			print("prologue: the saved dungeon is laid out otherwise now; the hero stands at its entrance")
			at = Vector3.INF
		r["resumed"] = true
		if t.get("fallen") is Dictionary:
			var fell := {}
			for ms in t.fallen:
				fell[String(ms)] = (t.fallen[ms] as Array).map(func(x): return int(x))
			r["fallen"] = fell
		_swap_to_tiles(r, at if at != Vector3.INF else r.start, -1), (t.named as Array).map(func(x): return int(x)) if t.get("named") is Array else [],
		(t.rooms as Array).map(func(x): return (x as Array).map(func(n): return int(n))) if t.get("rooms") is Array else null)
	return true


# The hero says why he cannot (refusals.gd), in his own voice; not while a talk or a film goes on.
var _refusals = null
func _say_refusal(why: String) -> void:
	if view == null or not is_instance_valid(view) or runner == null or Game.storage == null:
		return
	var sounds = view.get("area_sound")
	if sounds == null or not is_instance_valid(sounds) or sounds.muted:
		return
	if _refusals == null:
		_refusals = load("res://viewer/refusals.gd").new()
		add_child(_refusals)
	_refusals.storage = Game.storage
	_refusals.run_async = Game.run
	_refusals.busy = func(): return runner.talking or sounds.voice != null and sounds.voice.speaking()
	_refusals.say(why, String(runner.hero_class), bool(runner.female))


# Whether a running quest has to do with the actor `a` (actor_fields.gd): the server would lift then what keeps him from harm. One put
# out for a group of a quest's counts as well.
func _waits_for(a: Dictionary) -> bool:
	if not (a.get("groups", []) as Array).is_empty():
		return true
	if runner == null or not is_instance_valid(runner):
		return false
	if runner.has_to_do_with(a):
		return true
	var beside = runner.get("side")
	return beside != null and is_instance_valid(beside) and (beside.sides as Dictionary).values().any(func(s): return is_instance_valid(s) and s.has_to_do_with(a))
