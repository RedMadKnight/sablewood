# The personalisation screen (the game's "Personalizacja": wardrobe, stable, appearance), drawn
# from the game's own window record and shown over the game's own preview room.
#
# THE RECORDS
#   UIDialog Customization (2083837)            the whole screen: Customization_NavBar (the title,
#       the tabs Wardrobe_Tab / Stable_Tab / Appearance_Tab, CloseButton), the three pages
#       Customization_Wardrobe / _Stable / _Appearance (each a Template_Customization_Panel with
#       its content), Customization_Slot_Selection_Legend (the bottom bar's buttons).
#   UIDialog Customization_Templates (2083838)  its templates: the panel, a slot category (title,
#       wood and stone backing, slot group), a slot (Armour_Equipment_Slot_Button_Template), the
#       appearance content (sub tabs, steppers, colour circles), the legend. ui_dialog.gd follows
#       them with `linked` on, with the styles of StyleButtons (3944), StyleWindows (207620),
#       MainInGameMenu (142317).
#   StringList Wardrobe (548922)                Armour, Items, TabEffects, TabCompanions, Helm, ...
#   StringList FrontEnd_CharacterCreate (479540), Stable (442526): the other titles.
#   World Preview_Scene (2063867)               the room: its scene's Game layer has the spot
#       (the marker of the actor MrHardpoint) and nested marker sets Wardrobe_Cameras_<class>;
#       the class record (PlayerClassDefinition) names its cameras there: szWardrobeCameraName
#       (the whole hero), szWardrobeHeadCameraName (the bust: the appearance tab), one for each slot (CAMERAS)
#   What can be worn: native wardrobe(actor) (five armour lists), wardrobe_gear(actor) (main hand,
#       off hand, back), mount_gear() (mounts, their armour, trophies, pets), dyes(); the looks of
#       the appearance tab: hero_custom.gd's lists (hair styles, facial hair, hair colours, ...).
#
# OURS (the game keeps these on its server or in its code; marked where used):
#   which slots a category has (the record's template holds five unnamed ones; the game's code
#   shows 5 / 3 / 2 / 1 and 3: as its pictures do); what the hero owns (everything the records
#   list for his class); the chosen looks kept in the saved game's part "looks" and what the account
#   has unlocked in its part "looks_known" (both at to_save below); the list of a
#   slot's choices shown in the page's own panel with the slot template (the game's own second
#   panel, CONTENT_Customization_Slot_Modification with its filters, is not drawn yet); the shop's
#   banner (rule wardrobe.shop_callout); the mount's camera (the hero's, moved back to fit).
#
# Use: a child of a CanvasLayer; setup(storage, ui, {...}) once, then open(tab) / close().
# As a scene of its own (DevTools: wardrobe.tscn) it opens the game itself. For checks:
#   -- --class=<0-7> [--male] [--tab=<0-2>] [--styles=h,c,g,l,b] [--gear=<main>,<off>,<back>]
#   [--dye=<SNO>] [--yaw=<degrees>] [--shot=<file.png>] [--export] [--export-dir=<dir>]
#   [--dump=<file.txt>] (the shown controls with their places, without a window; then quits)
#   [--slot=<slot>] (opens that slot's choices first)  [--no-area-centre]
extends Control

signal opened
signal closed
signal confirmed(result: Dictionary)   # {"style": the hero's look, "wardrobe": the chosen things}

const HeroBody := preload("res://viewer/hero_body.gd")
const HeroCustom := preload("res://viewer/hero_custom.gd")
const UiDialog := preload("res://viewer/ui_dialog.gd")
const GameText := preload("res://viewer/game_text.gd")
const Rules := preload("res://viewer/rules.gd")
const SaveGame := preload("res://viewer/save_game.gd")
const PoseFollowerScript := preload("res://viewer/pose_follower.gd")
const ClipAnim := preload("res://viewer/clip_anim.gd")
const ItemsScript := preload("res://viewer/items.gd")
const InventoryScript := preload("res://viewer/inventory.gd")

# The playable classes' actors (as menu.gd CLASSES): female, male.
const CLASSES := [
	["Barbarzyńca", 232657, 176832], ["Druid", 421560, 338122], ["Nekromanta", 502576, 430081],
	["Łotr", 223602, 486910], ["Czarodziej", 72908, 220940], ["Spirytysta", 1241729, 1256872],
	["Paladyn", 2131351, 2081670], ["Czarnoksiężnik", 2257570, 2212714],
]
const DIALOG := 2083837             # Customization
const TEMPLATES := 2083838          # Customization_Templates
const WARDROBE_DIALOG := 548477     # Wardrobe: Stepper_Control_Template
const TEXTS := 548922               # StringList Wardrobe
const CC_TEXTS := 479540            # StringList FrontEnd_CharacterCreate
const STABLE_TEXTS := 442526
const KEY_TEXTS := 53324            # the legend's texts ("{icon:..} Przybliż")
const PREVIEW_WORLD := 2063867      # Preview_Scene
const SPOT_ACTOR := "MrHardpoint"
const ITEM_IMAGE_FIELD := "unk_75d565b"   # ItemDefinition: the item's picture handle (its name is not in the definitions)
const PREVIEW_GLOBAL := "preview"   # the globals' record with the preview framings (GlobalPreview)
const TABS := ["Wardrobe_Tab", "Stable_Tab", "Appearance_Tab"]
const PAGES := ["Customization_Wardrobe", "Customization_Stable", "Customization_Appearance"]
# A slot category of the record, its title's text, and OURS (see the head): its slots.
const CATEGORIES := [
	{"node": "Wardrobe_Slot_Category_Armor", "list": TEXTS, "label": "Armour", "slots": ["helm", "chest", "gloves", "legs", "boots"]},
	{"node": "Wardrobe_Slot_Category_Items", "list": TEXTS, "label": "Items", "slots": ["main", "off", "back"]},
	{"node": "Wardrobe_Slot_Category_Effects", "list": TEXTS, "label": "TabEffects", "slots": ["effect1", "effect2"]},
	{"node": "Wardrobe_Slot_Category_Pets", "list": TEXTS, "label": "TabCompanions", "slots": ["pet"]},
	{"node": "Stable_Slot_Category_Mount", "list": STABLE_TEXTS, "label": "MountItem", "slots": ["mount", "mount_armour", "mount_trophy"]},
]
const ARMOUR := ["helm", "chest", "gloves", "legs", "boots"]      # native wardrobe()'s order
# The class record's camera of each slot (PlayerClassDefinition): the wheel goes nearer to the one of the slot that is open.
const CAMERAS := {"body": "szWardrobeCameraName", "head": "szWardrobeHeadCameraName", "helm": "szWardrobeHeadCameraName", "chest": "szWardrobeTorsoCameraName",
	"gloves": "szWardrobeHandsCameraName", "legs": "szWardrobeLegsCameraName", "boots": "szWardrobeFeetCameraName", "main": "szWardrobeMainHandCameraName",
	"off": "szWardrobeOffHandCameraName", "back": "szWardrobeCosmeticBackCameraName"}
const GEAR := ["main", "off", "back"]                             # native wardrobe_gear()'s order
const MOUNT := ["mount", "mount_armour", "mount_trophy", "pet"]   # native mount_gear()'s order
const GEAR_HARDPOINTS := [["hp_rightweapon", "hp_righthand"], ["hp_leftweapon", "hp_lefthand"], ["hp_chestback", "hp_chest"]]
# The appearance tab's parts: the record's content window, hero_custom.gd's list, its sub tab.
const LOOKS := [
	{"node": "HairStyle_Content", "kind": "hair_style", "sub": 0}, {"node": "FacialHair_Content", "kind": "facial", "sub": 0},
	{"node": "HairColor_Content", "kind": "hair", "sub": 0}, {"node": "MakeUp_Content", "kind": "makeup", "sub": 1},
	{"node": "Jewelry_Content", "kind": "jewelry", "sub": 1}, {"node": "Markings_Content", "kind": "marking", "sub": 1},
]
# A slot's states the game's code shows one at a time (locks, previews, marks): not drawn until
# the state is ours to show.
const HIDDEN := ["Transmog_PreviewedLook_BG", "Transmog_Locked", "Transmog_PreviewOnly", "Transmog_ReactiveCosmetic",
	"Transmog_Origin_Icon", "Transmog_Remove_BG", "TransmogIcon", "Transmog_Unequipped_BG", "Transmog_Pigment_Container",
	"Transmog_RadioButton_Selected", "NewIndicator", "Transmog_Hidden_Icon", "Transmog_Currently_Equipped_Indicator",
	"Transmog_DefaultLook_Overlay", "Transmog_EquippedLook_BG", "Customization_SlotSelection_LimitedAccess",
	"Customization_ClickEaters", "Rotate", "PremiumDye_Origin_Icon", "Variant_Item_Selected",
	"Template_Pigment_Icon", "Transmog_Sub_Tab_New_PurchasedItem_Icon", "Pip"]
# The hero stands in the class choice's pose when the wardrobe has none for what he holds.
const POSE_KEYS := ["AnimKey_FrontEnd_Select_idle", "AnimKey_Neutral"]
const MOUNT_POSES := ["AnimKey_Neutral", "AI_Idle", "AnimKey_Mount_ReinsDroppedIdle"]

var storage
var ui                                  # SwUi with its frames built
var items = null                        # items.gd (the icons); made when the caller gives none
var dlg: UiDialog = null
var root: Control = null
var room: Control = null                # scenes.tscn in backdrop mode: the preview room
var world: Node3D = null                # the room's world once it stands
var actor := 0
var class_sno := 0
var pclass := 0                         # ePlayerClass
var female := false
var tab := 0
var slot := ""                          # the slot whose choices are shown ("": the categories)
var sub_tab := 0                        # the appearance tab's: 0 hair, 1 accessories
var helm_shown := true
var custom: HeroCustom = null           # the appearance lists and picks (never in the tree)
var choices := {}                       # slot -> [{id, item, name}], the first "none" or "default"
var picked := {}                        # slot -> the chosen id
var dye := 0
var title := 0                          # the player's title (its record; 0: none). Nothing here sets it yet
var pet_names := {}                     # a pet's item record -> the name the player gave it
var _items := {}                        # slot -> the saved choice's item record, until `choices` are read (_settle)
var cameras := {}                       # "body", "head": [x, y, z, qx, qy, qz, qw, fov in degrees]
var lights := {}                        # the room's lighting layer ("Lighting", "Lighting_Mount", ...) -> its lights' places
var area_left := 0.0                    # the preview area's left edge in design pixels (see _aim)
var spot := Vector3.ZERO                # the hero's place in the room (scene space)
var scene_id := 0
var zoom := 0.0                         # 0 the whole hero, 1 the bust
var yaw := 0.0                          # the model turned by the player
var model: Node3D = null                # the hero or the mount, a child of `holder`
var holder: Node3D = null
var last_parts: Array = []
var last_glbs: Array = []
var _item_images := {}                  # item -> the picture handle of its ITEM_IMAGE_FIELD
var _icons_owed := false                # a cell was filled while the worker read: fill again
var changed := false
var _built := false
var _building := false
var _jobs: Array = []                   # [work, done] waiting for the game's worker
var _model_job := false
var _model_again := false
var _slot_nodes := {}                   # slot -> its control
var _own_scene := false
var _drag := false
var _list_box: Control = null           # the choices of `slot`
var _saved := {}                        # what the screen opened with (close without confirm)
var export_dir := "user://export"
var shot_path := ""
var auto_export := false
var preview := {}                       # the game's GlobalPreview record: {"mount_angle", "types": [{camera, shift, turn}]} (the angle is used by _aim; the table is read and dumped only, see _read_room)
var last_cam: Array = []                # the camera _aim set last (checks)
var no_area_centre := false             # --no-area-centre: the camera's middle on the screen's
var dump_path := ""
var auto_slot := ""


func _r(n: String, v: float) -> float:
	return Rules.num("wardrobe." + n, v)


# ---- as a scene of its own (DevTools, checks) ----

func _ready() -> void:
	if get_tree().current_scene != self:
		return
	_own_scene = true
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var cls := 0
	var male := false
	var want_tab := 0
	var opts := {}
	for a in OS.get_cmdline_user_args() + Game.extra_args:
		if a.begins_with("--class="):
			cls = clampi(int(a.trim_prefix("--class=")), 0, CLASSES.size() - 1)
		elif a == "--male":
			male = true
		elif a.begins_with("--tab="):
			want_tab = clampi(int(a.trim_prefix("--tab=")), 0, 2)
		elif a.begins_with("--styles="):
			opts["styles"] = Array(a.trim_prefix("--styles=").split(",")).map(func(x): return int(x))
		elif a.begins_with("--gear="):
			opts["gear"] = Array(a.trim_prefix("--gear=").split(",")).map(func(x): return int(x))
		elif a.begins_with("--dye="):
			opts["dye"] = int(a.trim_prefix("--dye="))
		elif a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a.begins_with("--yaw="):
			yaw = deg_to_rad(float(a.trim_prefix("--yaw=")))
		elif a == "--export":
			auto_export = true
		elif a.begins_with("--dump="):
			dump_path = a.trim_prefix("--dump=")
		elif a == "--no-area-centre":
			no_area_centre = true
		elif a.begins_with("--slot="):
			auto_slot = a.trim_prefix("--slot=")
		elif a.begins_with("--export-dir="):
			export_dir = a.trim_prefix("--export-dir=")
	opts["actor"] = int(CLASSES[cls][2] if male else CLASSES[cls][1])
	opts["female"] = not male
	if Game.native_missing():
		push_warning("wardrobe: the native module is not built")
		return
	var go := func(ok: bool, _message: String):
		if not ok or not Game.has_definitions:
			print("wardrobe: the game is not open (or no definitions)")
			return
		Game.run(func(): return UiDialog.shared_reader(Game.storage), func(u):   # the one reader of the picture frames
			if setup(Game.storage, u, opts):
				open(want_tab))
	Game.opened.connect(go, CONNECT_ONE_SHOT)
	if Game.is_open:
		Game.opened.disconnect(go)
		go.call(true, "")
	elif Game.game_dir != "":
		Game.open(Game.game_dir)


# ---- the interface ----

## `opts`: actor (the hero's), female, class_sno (else found by the actor), style (the hero's look
## as hero_custom.gd saves it; else the saved game's), items (items.gd, for the icons), styles /
## gear / dye (what he wears now: five armour styles, three item SNOs, a dye; else the saved).
func setup(p_storage, p_ui, opts := {}) -> bool:
	storage = p_storage
	ui = p_ui
	if storage == null or ui == null:
		return false
	actor = int(opts.get("actor", 0))
	female = bool(opts.get("female", false))
	class_sno = int(opts.get("class_sno", 0))
	items = opts.get("items")
	var hero: Dictionary = SaveGame.part("hero")
	if actor <= 0:
		actor = int(hero.get("actor", 0))
		female = bool(hero.get("female", female))
	_saved = {"style": opts.get("style", HeroCustom.style_of(hero))}
	# nothing chosen
	for k in ARMOUR + GEAR + MOUNT + ["effect1", "effect2"]:
		picked[k] = 0
	dye = 0
	# the saved choices first (from_save), over them what the caller says he wears now
	SaveGame.attach("looks", self)
	for i in ARMOUR.size():
		var st: Array = opts.get("styles", [])
		if i < st.size():
			picked[ARMOUR[i]] = int(st[i])
			_items.erase(ARMOUR[i])
	for i in GEAR.size():
		var g: Array = opts.get("gear", [])
		if i < g.size():
			picked[GEAR[i]] = int(g[i])
			_items.erase(GEAR[i])
	if opts.has("dye"):
		dye = int(opts.dye)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	return actor > 0


func is_open() -> bool:
	return visible


func open(p_tab := 0) -> void:
	tab = clampi(p_tab, 0, 2)
	visible = true
	changed = false
	if _built:
		_show_tab(tab)
		_show_model()
	elif not _building:
		_building = true
		_ask(_read_all, _on_read)
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()
	if _own_scene:
		get_tree().change_scene_to_file("res://viewer/menu.tscn")


# ---- the save parts ----
# The hero's part "looks" (opisy/zapis_gry.md 2.8; the names are ours): what he chose on this screen.
#   slots        {slot: {look, item, dye}} for the armour and the held things (the slots' names as
#                ARMOUR and GEAR). `item` is the record of the item whose look it is (0: none);
#                `look` the choice's id as this screen holds it (an armour's style, 0 the class's
#                own, -1 nothing shown), which tells the choices without an item apart. `dye` is
#                the dye's record. OURS: the screen holds one dye for the whole armour, so every
#                armour slot carries the same and the first one's is read
#   helm_shown   the helm switch of the appearance tab
#   effects      [look, look] the two effect slots
#   title        the player's title (its record, 0: none)
#   pet          {look, item} the pet that follows the hero
#   pet_names    {pet's item record: name} the names the player gave
#   mount        {look, item, armour: {look, item}, trophy: {look, item}}
# When read, a choice is found again by its item once the lists are read (_settle): a look whose
# item the game no longer lists goes back to none.

static func _whole(v, otherwise := 0) -> int:
	return int(v) if v is int or v is float else otherwise


# The item record of a slot's choice: the list's, or the saved one while the lists are not read.
func _item_of(k: String) -> int:
	if choices.has(k):
		return int(_choice(k, int(picked.get(k, 0))).get("item", 0))
	return int(_items.get(k, 0))


func _pick_saved(k: String) -> Dictionary:
	return {"look": int(picked.get(k, 0)), "item": _item_of(k)}


func _take_pick(k: String, e) -> void:
	picked[k] = _whole(e.get("look")) if e is Dictionary else 0
	_items[k] = _whole(e.get("item")) if e is Dictionary else 0


# The saved choices found in the lists by their items (the lists are read after the save).
func _settle() -> void:
	for k in _items:
		var item := int(_items[k])
		if item <= 0 or not choices.has(k) or int(_choice(k, int(picked.get(k, 0))).get("item", 0)) == item:
			continue
		picked[k] = 0
		for e in choices[k]:
			if int(e.item) == item:
				picked[k] = int(e.id)
				break
	_items = {}


func to_save() -> Dictionary:
	var slots := {}
	for k in ARMOUR + GEAR:
		var e := _pick_saved(k)
		e["dye"] = dye if k in ARMOUR else 0
		slots[k] = e
	var names := {}
	var pets := pet_names.keys()
	pets.sort()
	for id in pets:
		names[int(id)] = String(pet_names[id])
	var mount := _pick_saved("mount")
	mount["armour"] = _pick_saved("mount_armour")
	mount["trophy"] = _pick_saved("mount_trophy")
	return {"slots": slots, "helm_shown": helm_shown,
		"effects": [int(picked.get("effect1", 0)), int(picked.get("effect2", 0))],
		"title": title, "pet": _pick_saved("pet"), "pet_names": names, "mount": mount}


## Takes the part: a missing field is a new hero's (nothing chosen). The file's numbers are made
## whole (JSON gives fractions, and texts for the pets' records in pet_names).
func from_save(d: Dictionary) -> void:
	var slots: Dictionary = d.get("slots") if d.get("slots") is Dictionary else {}
	dye = 0
	for k in ARMOUR + GEAR:
		var e = slots.get(k)
		_take_pick(k, e)
		if k in ARMOUR and dye == 0 and e is Dictionary:
			dye = _whole(e.get("dye"))
	helm_shown = bool(d.get("helm_shown")) if d.get("helm_shown") is bool else true
	var fx: Array = d.get("effects") if d.get("effects") is Array else []
	for i in 2:
		picked["effect%d" % (i + 1)] = _whole(fx[i]) if i < fx.size() else 0
	title = _whole(d.get("title"))
	_take_pick("pet", d.get("pet"))
	var names := {}
	if d.get("pet_names") is Dictionary:
		for k in d.pet_names:
			if str(k).is_valid_int() and d.pet_names[k] is String and String(d.pet_names[k]) != "":
				names[str(k).to_int()] = String(d.pet_names[k])
	pet_names = {}
	var pets := names.keys()
	pets.sort()
	for id in pets:
		pet_names[id] = names[id]
	var m = d.get("mount")
	_take_pick("mount", m)
	_take_pick("mount_armour", m.get("armour") if m is Dictionary else null)
	_take_pick("mount_trophy", m.get("trophy") if m is Dictionary else null)
	if _built:
		_settle()
		_refresh_slots()
		_show_model()


## The player names a pet (its item's record); "" takes the name away. True when it changed.
## OURS: the name is cut at wardrobe.companion_name_limit letters (the game's limit is in its code).
func name_companion(item: int, given: String) -> bool:
	given = given.strip_edges().left(Rules.whole("wardrobe.companion_name_limit", 12))
	if item <= 0 or String(pet_names.get(item, "")) == given:
		return false
	if given == "":
		pet_names.erase(item)
	else:
		pet_names[item] = given
	return true


# The account's part "looks_known" (opisy/zapis_gry.md 3): what every hero of the account may
# choose here. {looks: [item record], pets: [item record], mounts: [item record]}, each in rising
# order. One for the program (account_part()): who loads a game attaches it to the account's file
# (save_game.gd attach_account) and tells it what is unlocked (unlock_look, own_companion, own_mount).
class Known extends RefCounted:
	const FIELDS := ["looks", "pets", "mounts"]
	var held := {"looks": [], "pets": [], "mounts": []}

	func to_save() -> Dictionary:
		if (held.looks as Array).is_empty() and (held.pets as Array).is_empty() and (held.mounts as Array).is_empty():
			return {}   # nothing to keep: the file's field stays as it is
		return held.duplicate(true)

	func from_save(d: Dictionary) -> void:
		for f in FIELDS:
			var out := []
			for x in d.get(f) if d.get(f) is Array else []:
				if (x is int or x is float) and int(x) > 0 and not out.has(int(x)):
					out.append(int(x))
			out.sort()
			held[f] = out

	func add(f: String, item: int) -> bool:
		if item <= 0 or (held[f] as Array).has(item):
			return false
		held[f].append(item)
		held[f].sort()
		return true


static var _known: Known = null


## The account's part "looks_known" (to_save / from_save), for save_game.gd attach_account.
static func account_part() -> Known:
	if _known == null:
		_known = Known.new()
	return _known


## Whether the account has unlocked the look of the item (its record).
static func look_unlocked(item: int) -> bool:
	return (account_part().held.looks as Array).has(item)


## Whether the account has the pet (its item's record).
static func companion_owned(item: int) -> bool:
	return (account_part().held.pets as Array).has(item)


## Whether the account has the mount (its item's record).
static func mount_owned(item: int) -> bool:
	return (account_part().held.mounts as Array).has(item)


## The account gets an item's look, a pet, a mount. True when it did not have it.
static func unlock_look(item: int) -> bool:
	return account_part().add("looks", item)


static func own_companion(item: int) -> bool:
	return account_part().add("pets", item)


static func own_mount(item: int) -> bool:
	return account_part().add("mounts", item)


# Whether a slot's choice is offered: "none" and the class's own look always; a look of an item
# when the account has unlocked it; a pet or a mount when the account has it. Which mounts, armour
# of theirs and trophies a hero has is not in the game's records: OURS, the starting mount (rule
# wardrobe.start_mount_item), the account's own and, with rule wardrobe.owns_everything, all of them.
func _offered(k: String, e: Dictionary) -> bool:
	var item := int(e.get("item", 0))
	if item <= 0 or SaveGame.current == "" or Rules.flag("wardrobe.owns_everything", false):
		return true
	if k in ARMOUR or k in GEAR:
		return look_unlocked(item)
	if k == "pet":
		return companion_owned(item)
	if k == "mount":
		return item == Rules.whole("wardrobe.start_mount_item", 623168) or mount_owned(item) or int(e.id) == int(picked.get(k, 0))
	return int(e.id) == int(picked.get(k, 0))


# ---- the worker ----

# A job for the game's one worker (game.gd run()): done now, or as soon as the worker is free.
func _ask(work: Callable, done: Callable) -> void:
	_jobs.append([work, done])
	set_process(true)


func _process(_dt: float) -> void:
	if _icons_owed and not Game.busy:
		_icons_owed = false
		_refresh_slots()
	if not _jobs.is_empty() and not Game.busy:
		var j: Array = _jobs.pop_front()
		Game.run(j[0], j[1])
	if world != null and holder != null and not cameras.is_empty():
		_aim()


func _exit_tree() -> void:
	if not _jobs.is_empty() or _building or _model_job:
		Game.wait_worker()   # the job in flight runs this screen's code


# On the worker: the window, the room's spot and cameras, what can be worn, the appearance lists.
func _read_all() -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var out := {}
	var d := UiDialog.new(storage, ui)
	d.linked = true
	for n in HIDDEN:
		d.hidden[n] = true
	out["dlg"] = d
	out["root"] = d.build(DIALOG)
	var t1 := Time.get_ticks_msec()
	if items == null:
		items = ItemsScript.new(storage, ui)
	if class_sno <= 0:
		class_sno = int(InventoryScript.class_of_actor(storage, actor))
	var arec = _json(actor)
	var pd = arec.get("ptPlayerData", [])
	out["pclass"] = int(pd[0].get("ePlayerClass", 0)) if pd is Array and not pd.is_empty() and pd[0] is Dictionary else 0
	out.merge(_read_room())
	# what can be worn (OURS: the hero owns all of it)
	var lists := {}
	var w: Array = storage.wardrobe(actor)
	for i in ARMOUR.size():
		var l := [{"id": 0, "item": 0, "name": ""}] if i > 0 else []   # the class's own set has no helm
		l.append({"id": -1, "item": 0, "name": ""})
		for e in (w[i] if i < w.size() else []):
			l.append({"id": int(e.style), "item": int(e.item), "name": _item_name(int(e.item), String(e.name))})
		lists[ARMOUR[i]] = l
	var g: Array = storage.wardrobe_gear(actor)
	for i in GEAR.size():
		var l := [{"id": 0, "item": 0, "name": ""}]
		for e in (g[i] if i < g.size() else []):
			l.append({"id": int(e.item), "item": int(e.item), "name": _item_name(int(e.item), String(e.name))})
		lists[GEAR[i]] = l
	var m: Array = storage.mount_gear()
	for i in MOUNT.size():
		var l := [{"id": 0, "item": 0, "name": "", "body": ""}]
		for e in (m[i] if i < m.size() else []):
			l.append({"id": int(e.target), "item": int(e.item), "name": _item_name(int(e.item), String(e.name)), "body": String(e.get("body", ""))})
		lists[MOUNT[i]] = l
	for k in ["effect1", "effect2"]:
		lists[k] = [{"id": 0, "item": 0, "name": ""}]   # the effects' records are not read yet
	out["choices"] = lists
	var c := HeroCustom.new()
	c.texts = func(label: String, fallback: String) -> String:
		var t: String = storage.text(CC_TEXTS, label)
		return GameText.plain(t) if t != "" else fallback
	c.setup(storage, int(out.pclass), actor, female)
	c.picks_from_style(_saved.style)
	c.armour = true
	out["custom"] = c
	out["texts"] = {}
	for cat in CATEGORIES:
		out.texts[cat.node] = GameText.plain(String(storage.text(int(cat.list), String(cat.label))))
	out.texts["Helm"] = GameText.plain(String(storage.text(TEXTS, "Helm")))
	out.texts["StepIndicator"] = String(storage.text(CC_TEXTS, "StepIndicator"))
	print("wardrobe: read in %d ms (the window %d ms)" % [Time.get_ticks_msec() - t0, t1 - t0])
	return out


func _json(id: int) -> Dictionary:
	var v = JSON.parse_string(storage.record_json(id)) if id > 0 else null
	return v if v is Dictionary else {}


func _item_name(item: int, fallback: String) -> String:
	var t: String = GameText.plain(String(storage.text(item, "Name")), {"female": female})
	return t if t != "" else fallback


# The room's scene, the hero's spot and the class's cameras (see the head). A camera of a nested
# set stands in the set's own frame (the nesting marker's transform).
func _read_room() -> Dictionary:
	var out := {"scene": 0, "spot": Vector3.ZERO, "cameras": {}, "lights": {}, "preview": {}}
	# the game's table of preview framings (the globals' record "preview", GlobalPreview): one
	# entry for each kind of thing previewed, with the room camera it stands on and the camera's
	# shift. Which entry is which kind the record does not say (the game's code does). TRIED AND
	# NOT USED: entry 0's shift moves the hero away from where the game's pictures show him
	# (either way round), entries 17 and 18 are a view from above and a close-up, not the
	# stable; so the table is only read and written by --dump, and _aim frames as before.
	for en in storage.toc_entries(ItemsScript.GROUP_GLOBALS):
		if String(en.name) == PREVIEW_GLOBAL:
			var g = _json(int(en.id)).get("ptContent")
			if g is Array and not g.is_empty() and g[0] is Dictionary:
				var types := []
				for k in g[0]:
					var list = g[0][k]
					# the table is the array whose entries name a base camera (its own name
					# is not in the definitions)
					if list is Array and not list.is_empty() and list[0] is Dictionary and list[0].has("szBaseCamera") and types.is_empty():
						for e in list:
							var f := _frame(e.get("tShiftCameraOffset"))
							types.append({"camera": int(e.get("szBaseCamera", 0)), "shift": f.origin, "turn": f.basis.get_rotation_quaternion()})
				out.preview = {"mount_angle": float(g[0].get("flMountAngle", 0.0)), "types": types}
	var cls := _json(class_sno)
	var want := {}
	for k in CAMERAS:
		want[k] = int(cls.get(CAMERAS[k], 0))
	var wrec := _json(PREVIEW_WORLD)
	for sd in wrec.get("ptServerData", []):
		for ch in (sd.get("ptSceneChunks", []) if sd is Dictionary else []):
			if int(out.scene) == 0 and ch is Dictionary and ch.get("snoname") is Dictionary:
				out.scene = int(ch.snoname.get("sno", 0))
	var found_spot := false
	for layer in _json(int(out.scene)).get("arLayers", []):
		var ls = layer.get("snoLayerMarkerset") if layer is Dictionary else null
		if not (ls is Dictionary):
			continue
		var lname := String(ls.get("name", ""))
		if lname.contains("(Lighting"):
			# the room's alternate lightings ("Preview_Scene (Lighting_Mount)", ...): where each
			# one's lights stand, to show one lighting at a time (_pick_lights)
			var at := []
			for mk in _json(int(ls.get("sno", 0))).get("tMarkerSet", []):
				var lb: Array = mk.get("ptBase", []) if mk is Dictionary and mk.get("ptBase") is Array else []
				if not lb.is_empty() and lb[0] is Dictionary and String(lb[0].get("__type", "")) == "MarkerLightData":
					at.append(_point(mk.transform.get("wp", [])))
			out.lights[lname.get_slice("(", 1).trim_suffix(")")] = at
			continue
		if not lname.ends_with("(Game)"):
			continue
		for mk in _json(int(ls.get("sno", 0))).get("tMarkerSet", []):
			if not (mk is Dictionary):
				continue
			var who = mk.get("snoname")
			var base: Array = mk.get("ptBase", []) if mk.get("ptBase") is Array else []
			var kind := String(base[0].get("__type", "")) if not base.is_empty() and base[0] is Dictionary else ""
			if not found_spot and who is Dictionary and String(who.get("name", "")) == SPOT_ACTOR:
				out.spot = _point(mk.transform.get("wp", []))
				found_spot = true
			elif kind == "MarkerPrefabData" and who is Dictionary and int(who.get("group", 0)) == 24:
				var frame := _frame(mk.transform)
				for cm in _json(int(who.get("sno", 0))).get("tMarkerSet", []):
					_take_camera(cm, frame, want, out.cameras)
			else:
				_take_camera(mk, Transform3D.IDENTITY, want, out.cameras)
	return out


func _take_camera(mk, frame: Transform3D, want: Dictionary, into: Dictionary) -> void:
	if not (mk is Dictionary) or not (mk.get("ptBase") is Array) or (mk.ptBase as Array).is_empty():
		return
	var base = mk.ptBase[0]
	if not (base is Dictionary) or String(base.get("__type", "")) != "MarkerCameraData":
		return
	var t := frame * _frame(mk.transform)
	var q := t.basis.get_rotation_quaternion()
	var c := [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w, rad_to_deg(float(base.get("aFOV", 0.4)))]
	# every camera of the room by its name's hash too (the preview table names them so)
	var hk := "#%d" % (int(mk.get("dwHash", 0)) & 0xFFFFFFFF)
	if not into.has(hk):
		into[hk] = c
	for k in want:
		if int(want[k]) != 0 and int(mk.get("dwHash", 0)) == int(want[k]) and not into.has(k):
			into[k] = c


func _point(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() >= 3 else Vector3.ZERO


func _frame(t) -> Transform3D:
	if not (t is Dictionary):
		return Transform3D.IDENTITY
	var q: Dictionary = t.get("q", {})
	return Transform3D(Basis(Quaternion(float(q.get("x", 0)), float(q.get("y", 0)), float(q.get("z", 0)), float(q.get("w", 1))).normalized()), _point(t.get("wp", [])))


# ---- the window ----

func _on_read(r) -> void:
	_building = false
	if not (r is Dictionary) or r.get("root") == null:
		return
	dlg = r.dlg
	root = r.root
	custom = r.custom
	pclass = int(r.pclass)
	choices = r.choices
	scene_id = int(r.scene)
	spot = r.spot
	cameras = r.cameras
	preview = r.get("preview", {})
	lights = r.get("lights", {})
	_built = true
	_settle()   # a saved game's choices, found in the lists by their items
	# the mount a hero has before he chooses one (OURS: the game's server gives the first horse
	# at its quest; rule wardrobe.start_mount_item, the item MountReins_OldNellHorse)
	if int(picked.get("mount", 0)) == 0:
		for e in choices.get("mount", []):
			if int(e.item) == Rules.whole("wardrobe.start_mount_item", 623168):
				picked["mount"] = int(e.id)
	# the record's preview area: Customization_Preview_Display_Area is nWidth wide in the
	# 1920 design and reaches the right edge (HYPOTHESIS: so it starts 1920 - nWidth from the left)
	var pa := root.find_child("Customization_Preview_Display_Area", true, false)
	if pa != null and pa.has_meta("ui_style"):
		var pw := float((pa.get_meta("ui_style") as Dictionary).num.get("nWidth", 0))
		area_left = UiDialog.DESIGN.x - pw if pw > 0.0 else 0.0
	# the room behind the window
	var ground := ColorRect.new()
	ground.color = Color.BLACK
	ground.set_anchors_preset(Control.PRESET_FULL_RECT)
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ground)
	if scene_id > 0 and cameras.has("body"):
		room = load("res://viewer/scenes.tscn").instantiate()
		var c: Array = cameras.body
		room.backdrop = {"scene": scene_id, "camera": c.slice(0, 7), "fov": float(c[7])}
		room.set_anchors_preset(Control.PRESET_FULL_RECT)
		room.backdrop_ready.connect(func(w: Node3D):
			world = w
			holder = Node3D.new()
			world.add_child(holder)
			if model != null:
				holder.add_child(model)
			_aim()
			_room_light()
			if shot_path != "" and model != null and dump_path == "":
				_auto_shot())
		add_child(room)
	else:
		print("wardrobe: no room (scene %d, cameras %s)" % [scene_id, str(cameras.keys())])
	add_child(root)
	dlg.wire_sounds()
	dlg.main.visible = true
	dlg.on_click = _clicked
	# the titles, the slots of each category
	for cat in CATEGORIES:
		var box := root.find_child(String(cat.node), true, false) as Control
		if box == null:
			continue
		var title := box.find_child("ListTitle_Text", true, false) as Label
		if title != null:
			title.text = String(r.texts.get(cat.node, ""))
		var slots := box.find_child("Customization_Slots", true, false)
		var names: Array = cat.slots
		for i in (slots.get_child_count() if slots != null else 0):
			var s := slots.get_child(i) as Control
			s.visible = i < names.size()
			if i < names.size():
				s.set_meta("slot", String(names[i]))
				_slot_nodes[String(names[i])] = s
	# the shop: the server's (rule wardrobe.shop_callout: its banner drawn, without a use, or not)
	var banner := Rules.flag("wardrobe.shop_callout", true)
	for n in root.find_children("ContentStack_Bottom_Row", "", true, false):
		(n as Control).visible = banner and n.find_parent("Customization_Appearance") == null
	for n in root.find_children("Customization_Callout_Button", "", true, false):
		(n as BaseButton).disabled = true
	# each page's own emblem over its panel
	for p in PAGES.size():
		var page := root.find_child(PAGES[p], true, false)
		for n in ["Panel_HeaderIcon", "Panel_HeaderIcon_Stable"]:
			var icon := page.find_child(n, true, false) as Control if page != null else null
			if icon != null:
				icon.visible = (p == 0 and n == "Panel_HeaderIcon") or (p == 1 and n == "Panel_HeaderIcon_Stable")
	_wire_looks(r.texts)
	var toggle := root.find_child("ToggleHelm", true, false) as Button
	if toggle != null:
		toggle.text = GameText.plain(String(storage.text(TEXTS, "ToggleArmor")), {"values": {"s1": String(r.texts.get("Helm", ""))}})
	for n in ["ZoomInOut", "ReturnToSlotModification"]:
		var l := root.find_child(n, true, false) as Label
		if l != null and String((l.get_meta("ui_style") as Dictionary).get("text", "")).contains("{"):
			dlg.rich_text(l, String(l.get_meta("ui_style").text))
	var turn := root.find_child("Armour_3D_Rotate_Region", true, false) as Control
	if turn != null:
		turn.mouse_filter = Control.MOUSE_FILTER_STOP
		turn.gui_input.connect(_turn_input)
	# the record's scroll boxes (the hair colours: 340 high) cut their content and scroll it
	for n in root.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var st = n.get_meta("ui_style")
		if st is Dictionary and String(st.get("type", "")) == "ScrollBox":
			var box := n as Control
			box.clip_contents = true
			box.mouse_filter = Control.MOUSE_FILTER_STOP
			box.gui_input.connect(_scroll_input.bind(box))
	_fit()
	if not get_viewport().size_changed.is_connected(_fit):
		get_viewport().size_changed.connect(_fit)
	_show_tab(tab)
	_refresh_slots()
	_show_model()


# The window scaled to the view's height, as wide as the view (the design is 1200 high).
func _fit() -> void:
	if root == null:
		return
	var s := maxf(size.y, 1.0) / UiDialog.DESIGN.y
	root.scale = Vector2(s, s)
	dlg.relayout(root, Vector2(size.x / s, UiDialog.DESIGN.y))


func _relayout() -> void:
	if root != null:
		dlg.relayout(root, root.size)


func _show_tab(t: int) -> void:
	tab = t
	slot = ""
	if _list_box != null:
		_list_box.queue_free()
		_list_box = null
	for i in TABS.size():
		var b := root.find_child(TABS[i], true, false).find_child("Wardrobe_RadioTab", true, false) as BaseButton
		if b != null:
			b.set_pressed_no_signal(i == t)
		var page := root.find_child(PAGES[i], true, false) as Control
		if page != null:
			page.visible = i == t
			var content := page.find_child("_ContentSlot_CustomizationPanel", true, false) as Control
			if content != null and i < 2:
				content.visible = true
	# the bottom bar: the wardrobe's ensembles, the appearance's helm switch, the zoom of a hero
	_legend("Ensembles", t == 0)
	_legend("AppearancePrompts", t == 2)
	_legend("ZoomInOut", t != 1)
	_legend("ReturnToSlotModification", false)
	_pick_lights()
	var ok := root.find_child("Confirm_Button", true, false) as BaseButton
	if ok != null:
		ok.disabled = not changed
	var ens := root.find_child("Ensembles", true, false) as BaseButton
	if ens != null:
		ens.disabled = true   # the saved sets of looks are the server's: not kept yet
	zoom = 1.0 if t == 2 else 0.0
	if t == 2:
		_show_looks()
	_relayout()
	_show_model()


func _legend(n: String, on: bool) -> void:
	var c := root.find_child(n, true, false) as Control
	if c != null:
		c.visible = on


# ---- clicks and keys ----

func _clicked(n: String, c: Control) -> void:
	match n:
		"CloseButton":
			close()
		"Wardrobe_RadioTab":
			var at := c.get_parent()
			for i in TABS.size():
				if at != null and String(at.name) == TABS[i]:
					_show_tab(i)
		"Confirm_Button":
			_confirm()
		"ToggleHelm":
			helm_shown = not helm_shown
			_show_model()
		"Transmog_RadioButton":
			(c as BaseButton).set_pressed_no_signal(false)
			var at: Node = c
			while at != null and not at.has_meta("slot") and not at.has_meta("choice"):
				at = at.get_parent()
			if at != null and at.has_meta("choice"):
				_choose(int(at.get_meta("choice")))
			elif at != null:
				_open_slot(String(at.get_meta("slot")))
		"Tab1_Radio", "Tab2_Radio":
			sub_tab = 0 if n == "Tab1_Radio" else 1
			_show_looks()
			_relayout()
		"KBM_Left_Button", "KBM_Right_Button":
			var at: Node = c
			while at != null and not at.has_meta("look"):
				at = at.get_parent()
			if at != null:
				_step(String(at.get_meta("look")), -1 if n == "KBM_Left_Button" else 1)


func _unhandled_input(e: InputEvent) -> void:
	if not visible or not _built:
		return
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
		if slot != "":
			_close_slot()
		else:
			close()
		get_viewport().set_input_as_handled()


# A scroll box moved by the wheel (OURS: rule wardrobe.scroll_step, design pixels a notch).
func _scroll_input(e: InputEvent, box: Control) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]):
		return
	for k in box.get_children():
		if k is Control and k.has_meta("ui_style"):
			var c := k as Control
			var by := _r("scroll_step", 90.0) * (1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
			c.position.y = clampf(c.position.y + by, minf(box.size.y - c.size.y, 0.0), 0.0)
	box.accept_event()


# The model turned by a drag, moved nearer by the wheel (between the class's two cameras).
func _turn_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_drag = e.pressed
		elif e.pressed and tab != 1 and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom + (1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0) * _r("zoom_step", 0.2), 0.0, 1.0)
	elif e is InputEventMouseMotion and _drag:
		yaw += e.relative.x * deg_to_rad(_r("turn_degrees_per_pixel", 0.4))


func _confirm() -> void:
	if not changed:
		return
	changed = false
	var st := custom.style()
	st.armour = true
	_saved = {"style": st}
	var ok := root.find_child("Confirm_Button", true, false) as BaseButton
	if ok != null:
		ok.disabled = true
	confirmed.emit({"style": st, "wardrobe": to_save()})


func _touch() -> void:
	changed = true
	var ok := root.find_child("Confirm_Button", true, false) as BaseButton
	if ok != null:
		ok.disabled = false


# ---- the slots ----

# A slot's choice by its id.
func _choice(k: String, id: int) -> Dictionary:
	for e in choices.get(k, []):
		if int(e.id) == id:
			return e
	return {}


func _icon(item: int) -> Texture2D:
	if item <= 0 or items == null:
		return null
	if Game.busy:
		_icons_owed = true     # the worker reads (the room loads): the cells are filled again after
		return null
	var d: Dictionary = items.icon_for(item, class_sno, female)
	var tex: Texture2D = items.icon_texture(d)
	if tex == null and int(d.get("handle", 0)) != 0 and dlg != null:
		tex = dlg.image(int(d.handle))   # a picture the items' index does not hold: by the game's table
	if tex == null and dlg != null:
		# A mount's item names no picture in tInvImages and its actor is a placeholder: its
		# picture is the handle in the item's field ITEM_IMAGE_FIELD (found in the records: the
		# handle of MountReins_OldNellHorse is frame 15 of the sheet 2DInventory_MountItem in
		# the game's image table). A handle the table does not hold gives nothing.
		if not _item_images.has(item):
			_item_images[item] = int(_json(item).get(ITEM_IMAGE_FIELD, 0))
		if int(_item_images[item]) != 0:
			tex = dlg.image(int(_item_images[item]))
	return tex


# A slot's cell showing a choice: its picture, or the empty look.
func _fill_cell(cell: Control, e: Dictionary) -> void:
	var tex := _icon(int(e.get("item", 0)))
	var at := cell.find_child("Transmog_Item", true, false) as Control
	if at != null:
		var pic := at.get_node_or_null("Picture") as TextureRect
		if pic == null:
			pic = TextureRect.new()
			pic.name = "Picture"
			pic.set_meta("ui_piece", true)
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			at.add_child(pic)
		pic.texture = tex
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var empty := cell.find_child("Transmog_Empty_BG", true, false) as Control
	if empty != null:
		empty.visible = tex == null
	cell.tooltip_text = String(e.get("name", ""))


func _refresh_slots() -> void:
	for k in _slot_nodes:
		_fill_cell(_slot_nodes[k], _shown(k))


# What a slot shows: its chosen look; with none chosen, the look the hero wears there anyway
# (the list's own entry of the same style: the class's first set).
func _shown(k: String) -> Dictionary:
	var e := _choice(k, int(picked.get(k, 0)))
	if int(e.get("item", 0)) > 0 or not (k in ARMOUR):
		return e
	for o in choices.get(k, []):
		if int(o.id) == int(picked.get(k, 0)) and int(o.item) > 0:
			return o
	return e


# OURS (see the head): the slot's choices in the page's panel, each in the slot template.
func _open_slot(k: String) -> void:
	var page := root.find_child(PAGES[tab], true, false)
	var content := page.find_child("_ContentSlot_CustomizationPanel", true, false) as Control if page != null else null
	if content == null or not choices.has(k):
		return
	slot = k
	content.visible = false
	_legend("ReturnToSlotModification", true)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", int(_r("list_gap", 20)))
	flow.add_theme_constant_override("v_separation", int(_r("list_gap", 20)))
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(flow)
	var list: Array = choices[k]
	var body := ""
	if k == "mount_armour":
		body = String(_choice("mount", int(picked.get("mount", 0))).get("body", ""))
	var most := int(_r("list_most", 300))
	for i in list.size():
		if flow.get_child_count() >= most:
			break
		var e: Dictionary = list[i]
		if body != "" and String(e.get("body", "")) != "" and String(e.body) != body:
			continue   # armour fits one kind of mount
		if not _offered(k, e):
			continue
		var cell := dlg.instance_template("Armour_Equipment_Slot_Button_Template", "Choice_%d" % i, TEMPLATES)
		if cell == null:
			break
		var st: Dictionary = cell.get_meta("ui_style")
		var sz := Vector2(float(st.num.get("nWidth", 80)), float(st.num.get("nHeight", 120)))
		var wrap := Control.new()
		wrap.custom_minimum_size = sz
		wrap.set_meta("choice", i)
		wrap.add_child(cell)
		flow.add_child(wrap)
		dlg._place(cell, {}, sz)
		cell.visible = true
		_fill_cell(cell, e)
		var mark := cell.find_child("Transmog_EquippedLook_BG", true, false) as Control
		if mark != null:
			mark.visible = int(e.id) == int(picked.get(k, 0))
	var panel := content.get_parent() as Control
	panel.add_child(scroll)
	# where the categories stood (a short panel, as the stable's, scrolls its list)
	scroll.position = content.position + Vector2(_r("list_inset", 40), 0)
	scroll.size = Vector2(content.size.x - 2 * _r("list_inset", 40), content.size.y)
	_list_box = scroll


func _close_slot() -> void:
	_show_tab(tab)


func _choose(i: int) -> void:
	var list: Array = choices.get(slot, [])
	if i < 0 or i >= list.size():
		return
	picked[slot] = int(list[i].id)
	if slot == "mount":
		picked["mount_armour"] = 0   # the armour of another kind of mount does not fit
	_touch()
	_refresh_slots()
	for w in (_list_box.get_child(0).get_children() if _list_box != null else []):
		var mark := w.find_child("Transmog_EquippedLook_BG", true, false) as Control
		if mark != null:
			mark.visible = int(w.get_meta("choice")) == i
	_show_model()


# ---- the appearance tab ----

func _wire_looks(texts: Dictionary) -> void:
	var page := root.find_child(PAGES[2], true, false)
	if page == null:
		return
	for l in LOOKS:
		var box := page.find_child(String(l.node), true, false) as Control
		if box == null:
			continue
		box.set_meta("look", String(l.kind))
		# the record's own stepper (arrows and the text's field); its grid of all choices
		# (the GridSelect control) is not drawn yet
		for n in box.find_children("*_Stepper", "", true, false):
			(n as Control).visible = true
		for n in box.find_children("*_GridSelect", "", true, false):
			(n as Control).visible = false
	set_meta("step_text", String(texts.get("StepIndicator", "")))


func _list_of(kind: String) -> Array:
	if kind == "hair":
		return custom.hairs
	return custom.lists.get(kind, [])


func _pick_of(kind: String) -> int:
	if kind == "hair":
		for i in custom.hairs.size():
			if int(custom.hairs[i].id) == int(custom.picks.hair):
				return i
		return 0
	return int(custom.picks.get(kind, 0))


func _show_looks() -> void:
	var page := root.find_child(PAGES[2], true, false)
	if page == null or custom == null:
		return
	for i in 2:
		var b := page.find_child("Tab%d_Radio" % (i + 1), true, false) as BaseButton
		if b != null:
			b.set_pressed_no_signal(i == sub_tab)
	var count: String = get_meta("step_text", "")
	for l in LOOKS:
		var box := page.find_child(String(l.node), true, false) as Control
		if box == null:
			continue
		var list := _list_of(String(l.kind))
		box.visible = int(l.sub) == sub_tab and not list.is_empty()
		if not box.visible:
			continue
		var at := _pick_of(String(l.kind))
		var field := box.find_child("Text_Field", true, false) as Button
		if field != null and at < list.size():
			# the game's own "{s1}/{s2}" (FrontEnd_CharacterCreate: StepIndicator) before the name
			var n := GameText.plain(count, {"values": {"s1": str(at + 1), "s2": str(list.size())}}) if count != "" else "%d/%d" % [at + 1, list.size()]
			field.text = "%s %s" % [n, String(list[at].get("name", ""))]
		var wrap := box.find_child("*_WrapPanel", true, false) as Control
		if wrap != null:
			_fill_colours(wrap, String(l.kind), list, at)


# The circles of a colour list (the record's Template_PigmentOption in its wrap panel).
func _fill_colours(wrap: Control, kind: String, list: Array, at: int) -> void:
	if wrap.get_meta("filled", "") != kind:
		wrap.set_meta("filled", kind)
		for i in list.size():
			var c := dlg.instance_template("Marking_Variant_Button_Template", "Colour_%d" % i, TEMPLATES)
			if c == null:
				return
			c.set_meta("colour", i)
			c.mouse_filter = Control.MOUSE_FILTER_PASS   # the wheel goes on to the scroll box
			c.tooltip_text = String(list[i].get("name", ""))
			var paint := c.find_child("Variant_Item_Display", true, false) as Control
			if paint != null:
				paint.modulate = list[i].get("color", Color(0.5, 0.5, 0.5))
			c.gui_input.connect(func(e: InputEvent):
				if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
					_set_look(kind, i))
			wrap.add_child(c)
	for c in wrap.get_children():
		if c.has_meta("colour"):
			var ring := c.find_child("Variant_Item_Selected", true, false) as Control
			if ring != null:
				ring.visible = int(c.get_meta("colour")) == at


func _step(kind: String, by: int) -> void:
	var list := _list_of(kind)
	if list.is_empty():
		return
	_set_look(kind, posmod(_pick_of(kind) + by, list.size()))


func _set_look(kind: String, i: int) -> void:
	if kind == "hair":
		custom.picks.hair = int(custom.hairs[i].id)
	else:
		custom.picks[kind] = i
	_touch()
	_show_looks()
	_relayout()
	_show_model()


# ---- the model ----

func _show_model() -> void:
	if not _built:
		return
	if _model_job:
		_model_again = true
		return
	_model_job = true
	var mount := tab == 1
	_ask(_read_mount if mount else _read_hero, func(r):
		_model_job = false
		if _model_again:
			_model_again = false
			_show_model()
			return
		if model != null:
			model.queue_free()
			model = null
		model = _make_mount(r) if mount else _make_hero(r)
		if model != null and holder != null:
			holder.add_child(model)
		_refresh_slots()   # the icons wait for the worker too
		if auto_export:
			auto_export = false
			_export()
		if auto_slot != "":
			var k := auto_slot
			auto_slot = ""
			_open_slot(k)
		if dump_path != "":
			_dump()
		elif shot_path != "" and world != null:
			_auto_shot())


# On the worker: the hero in the chosen armour, look and dye, and what he holds.
func _read_hero() -> Array:
	var st := custom.style()
	var styles := PackedInt32Array()
	for k in ARMOUR:
		styles.append(int(picked.get(k, 0)))
	if not helm_shown:
		styles[0] = -1
	var gear: Array = GEAR.map(func(k): return int(picked.get(k, 0)))
	storage.set_skin_color(actor, int(st.skin))
	storage.set_hair_color(int(st.hair_color))
	storage.set_hero_style(int(st.face), int(st.hair), true, int(st.get("beard", -1)), int(st.get("jewelry", -1)))
	storage.set_hero_looks(int(st.get("eye", -1)), int(st.get("makeup", -1)), int(st.get("marking", -1)), int(st.get("marking_color", -1)))
	storage.set_hero_armour(styles)
	storage.set_dye(dye)
	var info: Dictionary = storage.actor_animations(actor)
	var parts: Array = info.get("hero_parts", [])
	var glbs := HeroBody.load_glbs(storage, parts)
	info["cloth_parts"] = HeroBody.load_cloth(storage, parts, HeroBody.FINE)
	var clip := {}
	# the game's own wardrobe pose for what is held: its keys put the weapon bones in the hands
	var wp: Dictionary = storage.wardrobe_pose(actor, int(gear[0]), int(gear[1]))
	if int(wp.get("anim", -1)) > 0:
		clip = storage.animation_clip(int(wp.anim), int(info.get("appearance", -1)))
	var keyed := not clip.is_empty()
	var keys: Dictionary = info.get("animations", {})
	for k in POSE_KEYS:
		if clip.is_empty() and keys.has(k):
			clip = storage.animation_clip(int(keys[k]), int(info.get("appearance", -1)))
	var hps: Array = storage.model_info(int(info.get("appearance", -1))).get("hardpoints", [])
	var held := []
	for item in gear:
		var g := {}
		if item > 0:
			var look: Dictionary = storage.item_look(item)
			g = {"look": look, "glb": storage.model_glb(int(look.get("appearance", -1)), 0, 0) if int(look.get("appearance", -1)) > 0 else PackedByteArray()}
		held.append(g)
	storage.set_hero_armour(PackedInt32Array())
	storage.set_dye(0)
	return [info, parts, glbs, hps, held, clip, keyed]


func _make_hero(r) -> Node3D:
	if not (r is Array) or (r[2] as Array).size() < 2:
		return null
	last_parts = r[1]
	last_glbs = r[2]
	var body := HeroBody.assemble(last_glbs, r[0])
	_pose(body, r[5])
	_hold(body, r[3], r[4], bool(r[6]))
	return body


# On the worker: the chosen mount standing, its armour and trophy (mounts.gd).
func _read_mount() -> Dictionary:
	var id := int(picked.get("mount", 0))
	var all: Array = choices.get("mount", [])
	if id <= 0 and all.size() > 1:
		id = int(all[1].id)   # none chosen: the records' first mount is shown
	return load("res://viewer/mounts.gd").read_standing(storage, id, int(picked.get("mount_armour", 0)), int(picked.get("mount_trophy", 0)), MOUNT_POSES)


func _make_mount(r) -> Node3D:
	return load("res://viewer/mounts.gd").make_standing(r) if r is Dictionary else null


func _pose(body: Node3D, clip: Dictionary) -> void:
	var skels := body.find_children("*", "Skeleton3D", true, false)
	if clip.is_empty() or skels.is_empty():
		return
	var player := AnimationPlayer.new()
	body.add_child(player)
	var anim: Animation = ClipAnim.build(clip, body, skels[0])[0]
	anim.loop_mode = Animation.LOOP_LINEAR
	var lib := AnimationLibrary.new()
	lib.add_animation("pose", anim)
	player.add_animation_library("", lib)
	player.play("pose")
	player.advance(0)


## Weapons and the back item on the hero. A model with its own skeleton follows the hero's pose
## by bone names (as the armour parts); one without is held at the slot's hardpoint, its root's
## Z-up turn undone (as the model viewer's weapons, 07 A13b).
func _hold(body: Node3D, hardpoints: Array, held: Array, keyed := false) -> void:
	var skels := body.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skeleton: Skeleton3D = skels[0]
	for k in held.size():
		var g: Dictionary = held[k]
		if g.is_empty() or (g.glb as PackedByteArray).is_empty():
			continue
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_buffer(g.glb, "", state) != OK:
			continue
		var scene := doc.generate_scene(state)
		var own := scene.find_children("*", "Skeleton3D", true, false)
		if not own.is_empty() and (own[0] as Skeleton3D).get_bone_count() > 3 and PoseFollowerScript.shares(skeleton, own[0]):
			body.add_child(scene)
			var follow = PoseFollowerScript.new()
			scene.add_child(follow)
			follow.setup(skeleton, own[0])
			continue
		var hp := {}
		var order: Array = GEAR_HARDPOINTS[k]
		# a bow is held in the left hand (its wardrobe pose keys the left weapon bone)
		if k == 0 and keyed and String(g.look.get("type_name", "")) == "Bow":
			order = GEAR_HARDPOINTS[1]
		if k == 1 and String(g.look.get("type_name", "")).to_lower().contains("shield"):
			order = ["hp_shield"] + order
		for want in order:
			for h in hardpoints:
				if h.name == want and hp.is_empty():
					hp = h
		if hp.is_empty():
			scene.queue_free()
			continue
		for c in scene.get_children():
			if c is Node3D:
				(c as Node3D).transform = Transform3D.IDENTITY
		var at := Transform3D(Basis(hp.rotation), hp.position)
		var b := skeleton.find_bone(hp.bone) if hp.bone != "" else -1
		var inner := Node3D.new()
		# A hero's weapon bones (under the hands) rest at the model's origin, and how the game turns
		# them in the hand is not read yet: the item hangs from the hand, blade (its +X) down and
		# a little forward, for this standing picture.
		if not keyed and b >= 0 and skeleton.get_bone_global_rest(b).origin.length() < 0.001 and skeleton.get_bone_parent(b) >= 0:
			var hand := skeleton.get_bone_parent(b)
			var att := BoneAttachment3D.new()
			att.bone_name = skeleton.get_bone_name(hand)
			skeleton.add_child(att)
			var hand_g := skeleton.get_bone_global_pose(hand)
			var x := Vector3(0, -1, 0.35).normalized()
			var y := Vector3(1, 0, 0) if k == 0 else Vector3(-1, 0, 0)
			var basis := Basis(x, y, x.cross(y)).orthonormalized()
			if String(g.look.get("type_name", "")).to_lower().contains("shield"):
				# a shield (its X the height, Z its face) upright, its face away from the body
				var out := hand_g.origin
				out.y = 0
				var z := out.normalized() if out.length() > 0.01 else Vector3(-1, 0, 0)
				basis = Basis(Vector3.UP, z.cross(Vector3.UP), z)
			inner.transform = hand_g.affine_inverse() * Transform3D(basis, hand_g.origin)
			att.add_child(inner)
		elif b >= 0:
			var att := BoneAttachment3D.new()
			att.bone_name = hp.bone
			skeleton.add_child(att)
			inner.transform = skeleton.get_bone_global_rest(b).affine_inverse() * at
			att.add_child(inner)
		else:
			inner.transform = at
			skeleton.add_child(inner)
		inner.add_child(scene)


# The room's light. The scene viewer's backdrop lights its scenes with a sun and an ambient of
# its own; this room is closed and lit by its own lamps (the world has no weather): OURS, rules
# wardrobe.room_sun and wardrobe.room_ambient.
func _room_light() -> void:
	if room == null:
		return
	var sun = room.get("sun")
	if sun is Light3D:
		(sun as Light3D).light_energy = _r("room_sun", 0.0)
	var en = room.get("env_node")
	if en is WorldEnvironment and (en as WorldEnvironment).environment != null:
		var a := _r("room_ambient", 0.12)
		(en as WorldEnvironment).environment.ambient_light_color = Color(a, a, a)
	_pick_lights()


# One of the room's lightings at a time: the lamps of the layer for the shown tab stay, the
# other layers' go dark. Which layer goes with which tab is OURS: the
# stable takes "Lighting_Mount", the hero's tabs "Lighting". A lamp is known by its place.
func _pick_lights() -> void:
	if world == null or lights.size() < 2:
		return
	var want: Array = lights.get("Lighting_Mount" if tab == 1 else "Lighting", [])
	if want.is_empty():
		return
	var to_scene := world.global_transform.affine_inverse()
	var lamps := []
	var hits := 0
	for l in world.find_children("*", "Light3D", true, false):
		if l is DirectionalLight3D or (holder != null and holder.is_ancestor_of(l)):
			continue
		var p: Vector3 = to_scene * (l as Light3D).global_position
		var mine := false
		var known := false
		for k in lights:
			for q: Vector3 in lights[k]:
				if p.distance_to(q) < 0.05:
					known = true
					if lights[k] == want:
						mine = true
		if known:
			lamps.append([l, mine])
			if mine:
				hits += 1
	if hits == 0:
		print("wardrobe: no lamp of the room matched its lighting layer; all stay lit")
		return
	for e in lamps:
		(e[0] as Light3D).visible = bool(e[1])


# The model on the room's spot, turned as the player turned it, and the room's camera: the
# class's wardrobe camera, towards its head camera (or the open slot's) by `zoom`; for a mount (OURS: no record names
# its camera) the wardrobe camera moved back along its own line until the mount fits.
func _aim() -> void:
	if world == null or holder == null or not cameras.has("body"):
		return
	# the models are Y up and face +X: the yaw about the room's Z, the Y-up model turned back
	# by the world's own turn (as menu.gd's heroes)
	var c: Array = cameras.body
	var face := Vector2(float(c[0]) - spot.x, float(c[1]) - spot.y).angle()
	# (only the world's turn is undone: the place is the spot itself, wherever the world stands)
	# a mount stands turned from the camera by the game's own angle (the globals' record
	# "preview": flMountAngle, degrees). Which way the record does not say: OURS, rule
	# wardrobe.mount_angle_way (1 or -1; 0: facing the camera).
	var turn := deg_to_rad(float(preview.get("mount_angle", 0.0))) * _r("mount_angle_way", 1.0) if tab == 1 else 0.0
	holder.transform = Transform3D(Basis(Vector3(0, 0, 1), face + yaw + turn), spot) * Transform3D(world.transform.basis.inverse(), Vector3.ZERO)
	var cam: Array = c.duplicate()
	if tab != 1 and cameras.has("head") and zoom > 0.0:
		var h: Array = cameras.get(slot, cameras.head)      # (the open slot's own)
		var qa := Quaternion(c[3], c[4], c[5], c[6]).normalized()
		var qb := Quaternion(h[3], h[4], h[5], h[6]).normalized()
		var q := qa.slerp(qb, zoom)
		var p := Vector3(c[0], c[1], c[2]).lerp(Vector3(h[0], h[1], h[2]), zoom)
		cam = [p.x, p.y, p.z, q.x, q.y, q.z, q.w, lerpf(float(c[7]), float(h[7]), zoom)]
	elif tab == 1:
		var q := Quaternion(c[3], c[4], c[5], c[6]).normalized()
		var p := Vector3(c[0], c[1], c[2]) - (q * Vector3(1, 0, 0)) * _r("mount_camera_back", 4.0)
		cam[0] = p.x
		cam[1] = p.y
		cam[2] = p.z
	last_cam = cam
	if room != null:
		room.backdrop_view(cam.slice(0, 7), float(cam[7]))
		# the picture's middle on the middle of the record's preview area, not of the screen
		# (the panel covers the left): the camera's frustum moved sideways
		var c3 = room.get("_backdrop_cam")
		if c3 is Camera3D and area_left > 0.0 and root != null and Rules.flag("wardrobe.centre_on_preview_area", true) and not no_area_centre:
			var s := root.scale.x
			var shift := (area_left * s + size.x) / 2.0 - size.x / 2.0
			var near: float = (c3 as Camera3D).near
			var h := 2.0 * near * tan(deg_to_rad(float(cam[7])) / 2.0)
			(c3 as Camera3D).set_frustum(h, Vector2(-shift / maxf(size.y, 1.0) * h, 0.0), near, (c3 as Camera3D).far)


## Each part of the shown hero as its own GLB (the parts share the base's skeleton by bone names)
## in <export dir>/wardrobe/<hero>/.
func _export() -> void:
	if last_glbs.is_empty():
		return
	var hero := String(last_parts[0].name).validate_filename() if not last_parts.is_empty() else "hero"
	var dir := ProjectSettings.globalize_path(export_dir).path_join("wardrobe").path_join(hero)
	DirAccess.make_dir_recursive_absolute(dir)
	var n := 0
	for i in last_glbs.size():
		var glb: PackedByteArray = last_glbs[i]
		if glb.is_empty():
			continue
		var f := FileAccess.open(dir.path_join("%s.glb" % String(last_parts[i].name).validate_filename()), FileAccess.WRITE)
		if f:
			f.store_buffer(glb)
			n += 1
	print("wardrobe: saved %d parts in %s" % [n, dir])


# For checks without a window: every shown control with its place in the window's design pixels.
func _dump() -> void:
	var f := FileAccess.open(dump_path, FileAccess.WRITE)
	dump_path = ""
	f.store_line("cameras %s spot %s scene %d model %s" % [str(cameras), str(spot), scene_id, str(model)])
	for k in choices:
		f.store_line("choices %s: %d, picked %d" % [k, (choices[k] as Array).size(), int(picked.get(k, 0))])
	for l in LOOKS:
		f.store_line("looks %s: %d, pick %d" % [l.kind, _list_of(String(l.kind)).size(), _pick_of(String(l.kind))])
	f.store_line("preview: mount angle %s, types %d, camera set %s" % [str(preview.get("mount_angle")), (preview.get("types", []) as Array).size(), str(last_cam)])
	for i in (preview.get("types", []) as Array).size():
		var pe: Dictionary = preview.types[i]
		f.store_line("  type %d: camera %d (%s), shift %s" % [i, int(pe.camera), "in the room" if cameras.has("#%d" % int(pe.camera)) else "not in the room", str(pe.shift)])
	var pc = room.get("_backdrop_cam") if room != null else null
	if pc is Camera3D and holder != null:
		# where the model stands in the picture, in the window's pixels (to compare with the game's pictures)
		var feet: Vector3 = holder.global_position
		f.store_line("on screen (window %s): feet %s, 1.8 m above %s" % [str(size), str((pc as Camera3D).unproject_position(feet)), str((pc as Camera3D).unproject_position(feet + Vector3(0, 1.8, 0)))])
		for ln in lights:
			for lp in lights[ln]:
				f.store_line("  light %s at %s -> %s" % [ln, str(lp), str((pc as Camera3D).unproject_position(world.to_global(lp)) if world is Node3D else null)])
	f.store_line("lights %s area_left %s" % [str(lights.keys().map(func(k): return "%s:%d" % [k, (lights[k] as Array).size()])), str(area_left)])
	for k in _slot_nodes:
		var e := _shown(k)
		var ids := (choices.get(k, []) as Array).slice(0, 6).map(func(o): return "%d/%d" % [int(o.id), int(o.item)])
		var ic = items.icon_for(int(e.get("item", 0)), class_sno, female) if items != null and int(e.get("item", 0)) > 0 else null
		var cellat: Control = (_slot_nodes[k] as Control).find_child("Transmog_Item", true, false) as Control
		f.store_line("slot %s cell: item holder %s" % [k, "none" if cellat == null else "%s visible %s size %s picture %s" % [cellat.name, str(cellat.is_visible_in_tree()), str(cellat.size), str(cellat.get_node_or_null("Picture").texture if cellat.get_node_or_null("Picture") != null else null)]])
		f.store_line("slot %s: shown %s, first %s, icon_for %s, texture %s" % [k, str(e), str(ids), str(ic), str(_icon(int(e.get("item", 0))))])
	for id in [483703, 592526]:
		var td: Dictionary = ui.tiled_style(storage, id)
		f.store_line("tiled %d: type %s, images %s, arrays %s, num %s, box %s" % [id, str(td.get("type")), str(td.get("images")), str(td.get("arrays")), str(td.get("num")), str(dlg.tiled_stylebox(id))])
		for k in (td.get("images", {}) as Dictionary):
			f.store_line("  image %s -> %s, frame %s" % [k, str(dlg.image(int(td.images[k]))), str(ui.frame(int(td.images[k])))])
	for t in TABS:
		var tb := root.find_child(t, true, false).find_child("Wardrobe_RadioTab", true, false) as Button
		if tb != null:
			f.store_line("tab %s: icon %s %s, pressed look %s, pressed %s, size %s, min %s" % [t, str(tb.icon), str(tb.icon.get_size() if tb.icon != null else Vector2.ZERO), str(tb.get_theme_stylebox("pressed")), str(tb.button_pressed), str(tb.size), str(tb.get_combined_minimum_size())])
	var walk := func(n: Node, depth: int, me: Callable) -> void:
		if not (n is Control) or not (n as Control).visible:
			return
		var c := n as Control
		var text := ""
		if c is Label or c is Button:
			text = " \"%s\"" % String(c.text)
		var p := c.get_global_transform().origin / maxf(root.scale.x, 0.001)
		f.store_line("%s%s [%s] %d,%d %dx%d%s" % ["  ".repeat(depth), c.name, c.get_class(), int(p.x), int(p.y), int(c.size.x), int(c.size.y), text])
		for k in c.get_children():
			me.call(k, depth + 1, me)
	walk.call(root, 0, walk)
	for e in GameText.sweep(self):
		f.store_line("markup left: %s" % str(e))
	f.close()
	print("wardrobe: dumped")
	get_tree().quit()


func _auto_shot() -> void:
	var path := shot_path
	shot_path = ""
	for i in 90:
		await get_tree().process_frame
	# what the window still shows of the game's markup (GameText.sweep)
	for e in GameText.sweep(self):
		print("wardrobe: markup left: %s" % str(e))
	get_viewport().get_texture().get_image().save_png(path)
	print("wardrobe: shot " + path)
	get_tree().quit()
