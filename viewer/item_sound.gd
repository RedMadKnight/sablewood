# The sounds of things: put on, taken into the bag, dropped, used, bought, sold, made, repaired;
# a person's own sound when their service opens; and the hero's blow by the weapon he holds.
# From the game's records alone; nothing here names an item, a person or a sound.
#
# THE RECORDS (read with swprobe on 1HSword_Normal_Generic_Crafted_5_Barb 440996, a helm 448025
# and a health potion 946301):
#   ItemDefinition.snoActor -> ActorDefinition.ptItemData[0]:
#     snoItemInventorySound      the thing moved in the inventory (sword: Play_UI_INV_Sword)
#     snoPickupOverrideSound     taken from the ground (Play_UI_INV_Sword_Pickup)
#     snoFlippyLandingSound      landing on the ground (Play_UI_INV_Sword_Landing)
#     snoCraftedSound, snoRepairSound, snoSalvageSound   at a craftsman
#   ItemDefinition.snoItemUseActivationSound   the thing used (none on the potion read)
#   the item's actor also holds eWeaponHitsound (the sword's 1, "Blade"): the row of the hit-by
#     table of what it strikes (clip_sound.gd).
#   A person: ActorDefinition.ptMonsterData[0].snoNPCOperateSound, when the player operates them.
#   The shop window's own opening and closing sounds are its dialog's (ui_sound.gd).
#
# OURS / HYPOTHESIS (which of a thing's sounds goes with which act is read from the fields' names):
#   - put on, taken off, bought, sold: snoItemInventorySound (the records give buying and selling
#     no sound of their own; the thing moves between the shop and the bag);
#   - a kill's thing goes straight to the bag here (loot.gd), so it sounds as picked up:
#     snoPickupOverrideSound, else snoItemInventorySound; gold has no sound yet (not found);
#   - dropped from the bag: snoFlippyLandingSound; used: snoItemUseActivationSound, else
#     snoItemInventorySound;
#   - the hero's weapon hit sound is the main hand's; none held: his actor's own.
extends Node

const UiSound = preload("res://viewer/ui_sound.gd")
const WwiseMusic = preload("res://viewer/wwise_music.gd")   # storage_busy()
const ClipSound = preload("res://viewer/clip_sound.gd")
# items.gd's slots whose thing gives the hero's rustle, in the order of the four tables of an
# arFoleyOverrides entry (clip_sound.gd worn_foley: torso, helm, legs; HYPOTHESIS)
const FOLEY_SLOTS := ["chest", "helm", "legs"]
const Rules = preload("res://viewer/rules.gd")
const GROUP_ITEM_TYPES := 98     # ItemTypeDefinition
const GROUP_GLOBALS := 21        # GlobalDefinition records; "av" holds GlobalAVData

var storage
var inventory = null
var fight_of := Callable()       # -> combat.gd (made anew with each world), or null
var _charges := 0
var clip_sound_of := Callable()  # -> clip_sound.gd (scenes.gd makes it anew with each world), or null
var report := true

var _items := {}                 # ItemDefinition -> {inventory, pickup, landing, crafted, repair, salvage, use, hit_sound}
var _people := {}                # ActorDefinition -> snoNPCOperateSound
var _quiet_until := 0            # ms: the starting things are put on in silence


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1))
	if v is float or v is int:
		return int(v)
	return -1


static func _find(v, key: String, depth := 0):
	if depth > 6:
		return null
	if v is Dictionary:
		if v.has(key):
			return v[key]
		for k in v:
			var r = _find(v[k], key, depth + 1)
			if r != null:
				return r
	elif v is Array:
		for x in v:
			var r = _find(x, key, depth + 1)
			if r != null:
				return r
	return null


# An item's sounds: {inventory, pickup, landing, crafted, repair, salvage, use, hit_sound}.
static func read(p_storage, item: int) -> Dictionary:
	var out := {"inventory": -1, "pickup": -1, "landing": -1, "crafted": -1, "repair": -1, "salvage": -1, "use": -1, "hit_sound": 0, "foley_tag": 0}
	var r = JSON.parse_string(p_storage.record_json(item)) if item > 0 else null
	if not (r is Dictionary):
		return out
	out.use = _sno(r.get("snoItemUseActivationSound"))
	var a = JSON.parse_string(p_storage.record_json(_sno(r.get("snoActor")))) if _sno(r.get("snoActor")) > 0 else null
	if not (a is Dictionary):
		return out
	var d = a.get("ptItemData")
	if d is Array and not (d as Array).is_empty() and d[0] is Dictionary:
		for k in [["inventory", "snoItemInventorySound"], ["pickup", "snoPickupOverrideSound"], ["landing", "snoFlippyLandingSound"],
				["crafted", "snoCraftedSound"], ["repair", "snoRepairSound"], ["salvage", "snoSalvageSound"]]:
			out[k[0]] = _sno(d[0].get(k[1]))
	var ft = _find(a, "arFoleyMaterialTags")   # the thing's material, for the wearer's rustle
	if ft is Array and not (ft as Array).is_empty() and ft[0] is Dictionary:
		out.foley_tag = int(ft[0].get("szTag", 0))
	var h = _find(a, "eWeaponHitsound")
	out.hit_sound = int(h) if h is float or h is int else 0
	return out


# The sound of an act on an item, by the order in the header; -1: none.
static func sound_for(info: Dictionary, act: String) -> int:
	var order: Array = {"equip": ["inventory"], "buy": ["inventory"], "sell": ["inventory"], "pickup": ["pickup", "inventory"],
		"drop": ["landing"], "use": ["use", "inventory"], "craft": ["crafted"], "repair": ["repair"], "repair_all": ["repair"], "salvage": ["salvage"],
		"land": ["landing"], "stash_put": ["inventory"], "stash_take": ["inventory"], "socket": ["inventory"], "unsocket": ["inventory"], "imprint": ["crafted", "inventory"]}.get(act, [])
	for k in order:
		if int(info.get(k, -1)) > 0:
			return int(info[k])
	return -1


# A person's snoNPCOperateSound; -1: none.
static func operate_sound(p_storage, actor: int) -> int:
	var a = JSON.parse_string(p_storage.record_json(actor)) if actor > 0 else null
	var md = a.get("ptMonsterData") if a is Dictionary else null
	return _sno(md[0].get("snoNPCOperateSound")) if md is Array and not (md as Array).is_empty() and md[0] is Dictionary else -1


# ---------------------------------------------------------------- in play

# `bag`: ui_inventory.gd, `shop`: ui_vendor.gd, `loot`: loot.gd (any may be null).
func setup(p_storage, p_inventory, bag, shop, loot) -> void:
	storage = p_storage
	inventory = p_inventory
	_quiet_until = Time.get_ticks_msec() + 1500
	if inventory != null:
		inventory.slot_changed.connect(func(slot, instance):
			if not (instance as Dictionary).is_empty():
				act(instance, "equip")
			var cs = clip_sound_of.call() if clip_sound_of.is_valid() else null
			if cs != null and is_instance_valid(cs) and (_is_weapon_slot(String(slot)) or FOLEY_SLOTS.has(String(slot))):
				cs.remove_meta("weapon_told")   # told again in _process, once the worker is free
			)
	if inventory != null and inventory.has_signal("potions_changed"):
		_charges = int(inventory.get("potions"))
		inventory.potions_changed.connect(func(count, _most):
			if Time.get_ticks_msec() >= _quiet_until and int(count) != _charges:
				if int(count) > _charges:
					effect("sound.effect_potion_taken", "player_global_potionPickup")
				else:
					effect("sound.effect_potion_drunk", "player_global_gainedHealth")
			_charges = int(count))
	if bag != null:
		bag.dropped.connect(func(instance): act(instance, "drop"))
		bag.used.connect(func(instance): act(instance, "use"))
	if shop != null:
		add_shop(shop)
	if loot != null:
		loot.dropped.connect(func(_actor, gold, item): _loot(loot, int(gold), item))


func add_shop(shop) -> void:
	shop.bought.connect(func(instance): act(instance, "buy"))
	shop.sold.connect(func(instance): act(instance, "sell"))
	shop.crafted.connect(func(res): act(res.get("made", {}) if res is Dictionary else {}, "craft"))   # vendors.gd craft: {made, cost, left}
	shop.opened.connect(_operated)
	if shop.has_signal("did"):
		shop.did.connect(func(what, instance): act(instance, String(what)))
	# the chest's own window sounds: the game's dialog Stash (group 46), the control whose style
	# holds snoOnOpenSound / snoOnCloseSound (Play_UI_Menu_Stash_Open / _Close). OURS: our chest
	# is the shop's window, so the dialog and the control are named here (sound.stash_dialog,
	# sound.stash_control); the shop's own dialog sounds through ui_dialog.gd.
	var chest := func(kind: String, actor: int):
		if shop.get("vendors") != null and String(shop.vendors.category(actor)) == "stash":
			UiSound.play(storage, int(Rules.whole("sound.stash_dialog", 4044)), UiSound.name_hash(Rules.text("sound.stash_control", "StashContainer_Default")), kind)
	shop.opened.connect(func(actor): chest.call("open", actor))
	shop.closed.connect(func(actor): chest.call("close", actor))


# A kill's loot: it lands (snoFlippyLandingSound) and, as it goes straight to the purse and the
# bag here, is picked up a moment later (snoPickupOverrideSound; ours: sound.loot_pickup_after s).
# Gold sounds as the gold item does: the first item whose type is the one named "Gold" (group 98).
var _gold = null
func _loot(loot, gold: int, item) -> void:
	var things := []
	# (gold from the ground was heard as it fell and as it was taken: ground_loot.gd)
	if gold > 0 and (loot.get("ground") == null or Rules.flag("loot.gold_to_purse", false)) and not WwiseMusic.storage_busy():
		if _gold == null:
			_gold = {}
			var items = loot.get("items")
			if items != null and bool(items.get("_index_ready")):
				var type := -1
				for x in storage.toc_entries(GROUP_ITEM_TYPES):
					if String(x.name) == "Gold":
						type = int(x.id)
				for e in items._index:
					if int(e[1]) == type:
						_gold = {"sno": int(e[0])}
						break
			else:
				_gold = null   # the list of items is still being read: asked again at the next gold
		if _gold is Dictionary and not (_gold as Dictionary).is_empty():
			things.append(_gold)
	if item is Dictionary and not (item as Dictionary).is_empty():
		things.append(item)
	for t in things:
		if not (loot.get("ground") != null and is_same(t, item)):      # (it was heard as it fell: ground_loot.gd)
			act(t, "land")
	if things.is_empty() or not is_inside_tree():
		return
	await get_tree().create_timer(Rules.num("sound.loot_pickup_after", 0.4)).timeout
	for t in things:
		act(t, "pickup")


# The sounds of an effect group the game's code starts by itself (no record read points at it):
# its TriggerEventSpawnObject sounds, the hero's own version (clip_sound.gd's dwConditionFlags).
# OURS: which group goes with which happening, by the group's name (rules sound.effect_*):
#   level up      global_levelUp 337418 (Play_UI_Prog_LevelUp_1P and its two side sounds)
#   back to life  resurrection_backToLife 393237 (Play_Global_HERO_DeathSpirit_Resurrection)
#   a healing charge taken   player_global_potionPickup 1006680 (Play_UI_INV_HealthPotion_Pickup)
#   a healing charge drunk   player_global_gainedHealth 43999 (Play_OBJ_HealthPotion_Consume; found
#                            as one of the nine effect groups that point at that sound)
const GROUP_EFFECTS := 14
var _effects := {}               # name -> [sounds]
func effect(rule: String, default_name: String) -> void:
	var name := Rules.text(rule, default_name)
	if name == "":
		return
	if not _effects.has(name):
		if WwiseMusic.storage_busy():
			return
		var g := -1
		for x in storage.toc_entries(GROUP_EFFECTS):
			if String(x.name) == name:
				g = int(x.id)
				break
		var sounds := []
		var evs := []
		ClipSound._group_events(storage, g, 0.0, 0, evs)
		for e in evs:
			if String(e.kind) == "sound" and (int(e.who) == 0 or (int(e.who) & ClipSound.WHO_OWN) != 0):
				sounds.append(int(e.sound))
		_effects[name] = sounds
		if report:
			print("item sound: effect group \"%s\" (%d): sounds %s" % [name, g, str(sounds)])
	for s in _effects[name]:
		UiSound.play_sound(storage, int(s), "effect group %s" % name)


# `fight`: combat.gd (made anew with each world): the hero's level and his return to life.
func add_fight(fight) -> void:
	if fight == null or fight.has_meta("item_sound"):
		return
	fight.set_meta("item_sound", true)
	fight.levelled.connect(func(_level): effect("sound.effect_level_up", "global_levelUp"))
	fight.hero_revived.connect(func(): effect("sound.effect_revived", "resurrection_backToLife"))


func info_of(instance) -> Dictionary:
	var item := int(instance.get("sno", -1)) if instance is Dictionary else -1
	if item <= 0:
		return {}
	if not _items.has(item) and WwiseMusic.storage_busy():
		return {}   # the worker reads the storage: the records are not read now (this act stays silent)
	if not _items.has(item):
		_items[item] = read(storage, item)
	return _items[item]


func act(instance, what: String) -> void:
	if Time.get_ticks_msec() < _quiet_until:
		return
	var info := info_of(instance)
	if info.is_empty():
		return
	var sound := sound_for(info, what)
	if sound > 0:
		UiSound.play_sound(storage, sound, "%s of item %d" % [what, int(instance.sno)])
	elif report:
		print("item sound: item %d has no sound for \"%s\"" % [int(instance.sno), what])


func _operated(actor: int) -> void:
	if not _people.has(actor):
		if WwiseMusic.storage_busy():
			return
		_people[actor] = operate_sound(storage, actor)
	if int(_people[actor]) > 0:
		UiSound.play_sound(storage, int(_people[actor]), "operating person %d" % actor)


# Whether a slot is one a weapon is held in: the two hands, or a class's arsenal (inventory.gd).
func _is_weapon_slot(slot: String) -> bool:
	return inventory.COUNTED.has(inventory.BODY_SLOTS.find_key(slot))


# The weapon held gives the hero's blows their sound (clip_sound.gd hero_hit_sound): the one
# that is counted (inventory.gd weapon()), as in the fight's numbers and the hero's right hand.
func _weapon() -> void:
	var cs = clip_sound_of.call() if clip_sound_of.is_valid() else null
	if cs == null or not is_instance_valid(cs) or inventory == null:
		return
	var held: Dictionary = inventory.weapon()
	cs.hero_hit_sound = int(info_of(held).get("hit_sound", 0))
	_worn(cs)
	if report:
		print("item sound: the hero's weapon hit sound is %s" % ("his actor's own (nothing held)" if int(cs.hero_hit_sound) <= 0 else "%d (item %d)" % [int(cs.hero_hit_sound), int(held.get("sno", -1))]))


# material tag -> its default foley table: GlobalAVData.arFoleyMaterialTags[] {szTag, snoDefaultSoundTable}
static func foley_defaults(p_storage) -> Dictionary:
	var out := {}
	for x in p_storage.toc_entries(GROUP_GLOBALS):
		if String(x.name) == "av":
			var r = JSON.parse_string(p_storage.record_json(int(x.id)))
			var tags = _find(r, "arFoleyMaterialTags")   # (at ptContent[0])
			for t in (tags if tags is Array else []):
				if t is Dictionary:
					out[int(t.get("szTag", 0))] = _sno(t.get("snoDefaultSoundTable"))
			break
	return out


# What the hero wears gives his rustle (clip_sound.gd hero_foley).
var _defaults = null
func _worn(cs) -> void:
	var worn := []
	for i in FOLEY_SLOTS.size():
		var tag := int(info_of((inventory.equipped as Dictionary).get(FOLEY_SLOTS[i], {})).get("foley_tag", 0))
		if tag != 0:
			worn.append([i, tag])
	if _defaults == null:
		_defaults = foley_defaults(storage)
	cs.hero_foley = ClipSound.worn_foley(storage, int(cs.hero_actor), worn, _defaults) if not worn.is_empty() else {}
	if report:
		print("item sound: the hero's rustle by %d worn things: foley tables %s" % [worn.size(), str(cs.hero_foley.get("foley", []))])


func _process(_dt: float) -> void:
	var fight = fight_of.call() if fight_of.is_valid() else null
	if fight != null and is_instance_valid(fight):
		add_fight(fight)
	# a new world's clip_sound.gd starts without the weapon: told again
	var cs = clip_sound_of.call() if clip_sound_of.is_valid() else null
	if cs != null and is_instance_valid(cs) and not cs.has_meta("weapon_told") and not WwiseMusic.storage_busy():
		cs.set_meta("weapon_told", true)
		_weapon()
