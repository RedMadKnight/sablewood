# The body a hero has in what he wears: the worn armour of viewer/inventory.gd turned into the
# hero's parts, for the play's hero and for the character panel's model (ui_inventory.gd).
#
#   const InventoryLook = preload("res://viewer/inventory_look.gd")
#   var data := InventoryLook.read(storage, actor, inventory)   # on the game's one worker (it reads the storage)
#   var body := InventoryLook.make(data)                        # main thread: a Node3D, Y up
#   InventoryLook.follow(storage, actor, inventory, hero.model, Game.run)   # in play: at every
#                                          # change of what is worn; read on the game's one worker
#
# From the game's records (through the native module, as viewer/wardrobe.gd does):
#   storage.wardrobe(actor)        the armour items this actor can show, five lists in the order
#                                  head, torso, hands, legs, feet: {item, style, part, ...}
#   storage.set_hero_armour(...)   the five styles the next actor_animations() dresses the hero in
#                                  (0: the actor's default part; -1: none)
#   storage.actor_animations()     .hero_parts: the parts' appearances
# Which part an item shows is the item record's dwComponentStyle: the number in the name of the
# actor's part for that slot ("<actor>_<family><nn>_<slot>": the barbarian's chest of style 3 is
# barM_base03_trs). The native wardrobe list keeps ONE item for each style number (the first
# met), so a worn item is looked up by its style and not by its own number.
# KNOWN GAP (native, core/src/game/actor.cpp armour_parts): parts are kept by the number alone,
# so of two families with one number (base03, sets03) one is shown for both; the item's own
# family is in its snoActor's name (TRS_sets54) and is not used yet.
# OURS: a slot with nothing worn shows the actor's default part (style 0), the head none; a worn
# item whose style the actor has no part for leaves the default too (rule
# inventory.default_part_when_unknown; off: the slot is bare).
# NOT DONE HERE: the dyes, the weapons not in the hands (sheathed on the back and the hips).
extends RefCounted

const HeroBody = preload("res://viewer/hero_body.gd")
const Rules = preload("res://viewer/rules.gd")
const MoreEffects = preload("res://viewer/more_effects.gd")
const IgcMat = preload("res://viewer/igc_materials.gd")
const SaveGame = preload("res://viewer/save_game.gd")

# inventory.gd's slot for each of the wardrobe's five lists, in the native call's order.
const SLOTS := ["helm", "chest", "gloves", "legs", "boots"]

# The left hand's slots (inventory.gd), in the order looked at.
const OFF_SLOTS := ["off_hand", "one_hand_off"]
# The base model's hardpoints for a thing in the right and in the left hand, the first it has.
const HAND_HARDPOINTS := [["hp_rightweapon", "hp_righthand"], ["hp_leftweapon", "hp_lefthand"]]
const HELD_META := "held_item"
const PLACES_META := "held_places"       # on a held thing: {"hand": [bone, transform], "sheath": [bone, transform]}
# OURS: where a weapon hangs when it is not in the hand, by its weapon class
# (ItemTypeDefinition.eWeaponClass): "class:right hand's place/left hand's place" (one place: for
# both hands), each place the base model's hardpoints in the order tried ("|"), nothing: hidden.
# No record names the place: ActorItemData.tAttachmentHardpointLink is 0 on every weapon read,
# and the sixteen base models all have the hip, back, staff and shield sheaths. What the records
# do give are corrections on a named hardpoint (ItemTypeDefinition.tHardpointOffsets), from which
# the rows of 1 (the flail: both hips), 13 (two-handed mace and axe: the right of the back),
# 4 and 33 (polearm, glaive: the pole sheath) and 5 (quarterstaff: the staff sheath) are taken;
# 3 and 14-16 go by the hardpoints' names alone; 6, 7 (bow, crossbow) and 31, 32 (focus, totem:
# hidden) are GUESSES.
const SHEATH_PLACES := "1:hp_righthipsheath/hp_lefthipsheath;2:hp_righthipsheath/hp_lefthipsheath;8:hp_righthipsheath/hp_lefthipsheath;13:hp_rightbacksheath;4:hp_polesheath|hp_rightbacksheath;33:hp_polesheath|hp_rightbacksheath;5:hp_staffsheath;3:hp_2hswordsheath|hp_leftbacksheath;14:hp_shieldsheath;15:hp_shieldsheath;16:hp_shieldsheath;6:hp_leftbacksheath;7:hp_leftbacksheath;31:;32:"
const TRACE_TRACKS := false              # for checks: where each clip's tracks point at a dress
const PoseFollowerScript = preload("res://viewer/pose_follower.gd")

static var _wardrobes := {}              # actor -> storage.wardrobe(actor) (read once: it is slow)
static var _styles := {}                 # item -> its dwComponentStyle
static var _lock := Mutex.new()


# ItemDefinition.dwComponentStyle of an item (0: it has none).
static func _style_of(storage, item: int) -> int:
	_lock.lock()
	if not _styles.has(item):
		var r = JSON.parse_string(storage.record_json(item))
		_styles[item] = int(r.get("dwComponentStyle", 0)) if r is Dictionary else 0
	var style: int = _styles[item]
	_lock.unlock()
	return style


## The five styles for what `inventory` has worn, and for the check which slots found a look:
## {"styles": PackedInt32Array, "found": {slot: item SNO}, "missing": {slot: item SNO}}.
static func styles(storage, actor: int, inventory) -> Dictionary:
	_lock.lock()
	if not _wardrobes.has(actor):
		_wardrobes[actor] = storage.wardrobe(actor)
	var lists: Array = _wardrobes[actor]
	_lock.unlock()
	var out := PackedInt32Array()
	var found := {}
	var missing := {}
	for i in SLOTS.size():
		var style := 0
		var inst: Dictionary = inventory.equipped.get(SLOTS[i], {})
		if not inst.is_empty():
			var sno := int(inst.get("sno", 0))
			var want := _style_of(storage, sno)
			var hit := false
			for e in (lists[i] if i < lists.size() else []):
				if int(e.get("style", 0)) == want:
					hit = true
					break
			if hit:
				style = want
				found[SLOTS[i]] = sno
			else:
				missing[SLOTS[i]] = sno
				if not Rules.flag("inventory.default_part_when_unknown", true):
					style = -1
		out.append(style)
	return {"styles": out, "found": found, "missing": missing}


## What make() and redress() need, read from the game's files: the dressed hero's parts as GLB
## bytes, the actor's info, and what he holds. The storage's armour choice is put back to none
## afterwards, as wardrobe.gd does (it is one for the whole storage: do not read another hero's
## parts at the same time).
static func read(storage, actor: int, inventory) -> Dictionary:
	var st := styles(storage, actor, inventory)
	_lock.lock()
	storage.set_hero_armour(st.styles)
	var info: Dictionary = storage.actor_animations(actor)
	var parts: Array = info.get("hero_parts", [])
	var glbs := HeroBody.load_glbs(storage, parts)
	info["cloth_parts"] = HeroBody.load_cloth(storage, parts, HeroBody.FINE)
	storage.set_hero_armour(PackedInt32Array())
	_lock.unlock()
	var keys := []
	for p in parts:
		keys.append(str(int(p.appearance)))
	var hands := held(storage, inventory)
	return {"info": info, "parts": parts, "glbs": glbs, "keys": keys, "styles": st.styles, "found": st.found, "missing": st.missing,
		"fx": _effects(storage, glbs + hands.map(func(h): return h.get("glb", PackedByteArray()))),
		"hardpoints": storage.model_info(int(info.get("appearance", -1))).get("hardpoints", []), "held": hands,
		"class_slot": _class_slot(storage, actor), "female": String(storage.sno_info(actor).get("name", "")).ends_with("F")}


# The glowing blend surfaces of these models (igc_materials.gd effect_kind 2) with their moving
# material, as the world's look gives them (scenes.gd _vat_step): {"ids", "mats"} for vat_pass.
# Without it a thing put on in play kept the model's still picture until the next such look.
# Called where read() is: on the one worker.
static var _fx_ids := {}                 # material record -> effect_kind, read once
static var _fx_mats := {}                # "b<record>" -> its material

static func _effects(storage, glbs: Array) -> Dictionary:
	var out := {"ids": {}, "mats": {}}
	if not Rules.flag("effects.blend_unlit_by_mask", true):
		return out
	for glb: PackedByteArray in glbs:
		for id in IgcMat.glb_materials(glb):
			var key := "b%d" % id
			if not _fx_ids.has(id):
				_fx_ids[id] = IgcMat.effect_kind(storage, id)
				if int(_fx_ids[id]) == 2:
					_fx_mats[key] = IgcMat.blend_unlit_material(storage, id)
			if int(_fx_ids[id]) == 2:
				out.ids[id] = 2
				out.mats[key] = _fx_mats[key]
	return out


static func _show_effects(body: Node3D, data: Dictionary) -> void:
	var fx: Dictionary = data.get("fx", {})
	if not (fx.get("ids", {}) as Dictionary).is_empty():
		IgcMat.vat_pass(null, body, fx.ids, fx.mats, true)


# ActorDefinition.ptPlayerData[0].ePlayerClass of a hero's actor: the class's place in the
# per-class arrays (fUsableByClass, tHardpointOffsets); -1 when it has none.
static func _class_slot(storage, actor: int) -> int:
	var rec = JSON.parse_string(storage.record_json(actor)) if actor > 0 else null
	var pd = rec.get("ptPlayerData") if rec is Dictionary else null
	return int(pd[0].get("ePlayerClass", -1)) if pd is Array and not (pd as Array).is_empty() and pd[0] is Dictionary else -1


# The correction a held thing's type gives on a hardpoint (by its hash) for a class and a sex, as
# a transform in the hardpoint's own axes (_weapon_type's sheath_offsets); identity when none.
# The place in tHardpointOffsets is the class's ePlayerClass: on the item types read, the places
# with corrections are all classes that may use the type (fUsableByClass), e.g. the flail at
# 1, 2, 4, 6, 7 and usable by 1, 2, 4, 6, 7.
# OURS until a picture confirms it, rule "look.hardpoint_offsets": that vecOffset and
# qRotationOffset are applied after the hardpoint's own transform (in its axes).
static func _offset(g: Dictionary, hash: int, class_slot: int, female: bool) -> Transform3D:
	if not Rules.flag("look.hardpoint_offsets", true):
		return Transform3D.IDENTITY
	for o in g.get("sheath_offsets", []):
		if int(o.hash) == hash and int(o.slot) == class_slot and bool(o.female) == female:
			var v = o.get("offset")
			var q = o.get("rotation")
			var at := Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() == 3 else Vector3.ZERO
			var turn := Quaternion(float(q.get("x", 0.0)), float(q.get("y", 0.0)), float(q.get("z", 0.0)), float(q.get("w", 1.0))) if q is Dictionary else Quaternion.IDENTITY
			return Transform3D(Basis(turn.normalized()), at)
	return Transform3D.IDENTITY


## What the hero holds: [right hand, left hand], each {} or {"look": storage.item_look(item),
## "glb": its model, "slot": the inventory's slot}.
## OURS, which of the worn weapons is in the hands (the game shows the weapon of the skill in
## use, and sheathes the others on the back and the hips: neither is read): the right hand has
## the weapon a basic attack swings (inventory.weapon()), the left the off hand's thing when
## that weapon leaves the hand free (not two_handed).
static func held(storage, inventory) -> Array:
	var out := [{}, {}]
	if not Rules.flag("inventory.show_held_weapons", true):
		return out
	var main: Dictionary = inventory.weapon()
	var main_slot := ""
	for slot in inventory.equipped:
		# the very thing, not one equal to it: two of the same axe are two things in two hands
		if is_same(inventory.equipped[slot], main) and not main.is_empty():
			main_slot = String(slot)
	var picks := [[main_slot, main], ["", {}]]
	if not bool(main.get("two_handed", false)):
		for slot in OFF_SLOTS:
			if inventory.equipped.has(slot) and String(slot) != main_slot and (picks[1][1] as Dictionary).is_empty():
				picks[1] = [slot, inventory.equipped[slot]]
	for k in 2:
		var inst: Dictionary = picks[k][1]
		if inst.is_empty():
			continue
		var look: Dictionary = storage.item_look(int(inst.get("sno", 0)))
		var app := int(look.get("appearance", -1))
		if app > 0:
			out[k] = {"look": look, "glb": storage.model_glb(app, 0, 0), "slot": picks[k][0], "points": storage.model_info(app).get("hardpoints", [])}
			(out[k] as Dictionary).merge(_weapon_type(storage, int(inst.get("sno", 0))))
	return out


# Of an item: {"weapon_class": ItemTypeDefinition.eWeaponClass of its ItemDefinition.snoItemType,
# "sheath_offsets": the corrections its type gives on named hardpoints,
# ItemTypeDefinition.tHardpointOffsets[] {arMaleOffsets, arFemaleOffsets}[] {tHardpointLink.tInfo
# .dwHash, vecOffset, qRotationOffset}, as [{"slot": the place in the array, "female", "hash",
# "offset", "rotation"}]}; hold() applies the one of the hero's class and sex (_offset).
static func _weapon_type(storage, item: int) -> Dictionary:
	var out := {"weapon_class": -1, "sheath_offsets": []}
	var rec = JSON.parse_string(storage.record_json(item)) if item > 0 else null
	var type_sno = rec.get("snoItemType") if rec is Dictionary else null
	var type_id := int(type_sno.get("sno", -1)) if type_sno is Dictionary else -1
	var type = JSON.parse_string(storage.record_json(type_id)) if type_id > 0 else null
	if not (type is Dictionary):
		return out
	out.weapon_class = int(type.get("eWeaponClass", -1))
	var per = type.get("tHardpointOffsets")
	for i in (per as Array).size() if per is Array else 0:
		for key in ["arMaleOffsets", "arFemaleOffsets"]:
			var list = per[i].get(key) if per[i] is Dictionary else null
			for o in (list if list is Array else []):
				if o is Dictionary and o.get("tHardpointLink") is Dictionary and o.tHardpointLink.get("tInfo") is Dictionary:
					(out.sheath_offsets as Array).append({"slot": i, "female": key == "arFemaleOffsets", "hash": int(o.tHardpointLink.tInfo.get("dwHash", 0)),
						"offset": o.get("vecOffset"), "rotation": o.get("qRotationOffset")})
	return out


# The base model's hardpoint a weapon of this class hangs on when sheathed, for the hand it is
# held in (0 right, 1 left); {} when the rule names none or the model has none of those named.
static func _sheath_hardpoint(hardpoints: Array, weapon_class: int, hand: int) -> Dictionary:
	for row in Rules.text("look.sheath_places", SHEATH_PLACES).split(";", false):
		var kv := row.split(":")
		if kv.size() != 2 or not kv[0].is_valid_int() or int(kv[0]) != weapon_class:
			continue
		var hands := kv[1].split("/")
		var names := hands[mini(hand, hands.size() - 1)].split("|", false)
		for want in names:
			for h in hardpoints:
				if String(h.name) == want:
					return h
		return {}
	return {}


## The body of read()'s data with what he holds, or null when the actor has no parts of its own.
static func make(data: Dictionary) -> Node3D:
	var glbs: Array = data.get("glbs", [])
	if glbs.size() < 2:
		return null
	var body := HeroBody.assemble(glbs, data.get("info", {}), data.get("keys", []))
	hold(body, data)
	_show_effects(body, data)
	return body


## Dresses a hero that stands in play: `holder` (hero.gd's `model`) has the body made by
## HeroBody.assemble as a child. Its base part (the skeleton the clips move) is kept, so the
## animations, the sounds and whatever else points at that skeleton go on; the parts that stay
## the same are taken over, the others made anew. Returns the new body, or null (nothing done).
static func redress(holder: Node3D, data: Dictionary) -> Node3D:
	var glbs: Array = data.get("glbs", [])
	var keys: Array = data.get("keys", [])
	var old: Node3D = null
	for c in holder.get_children():
		if c is Node3D and old == null and not (c as Node3D).find_children("*", "Skeleton3D", true, false).is_empty():
			old = c
	if old == null or glbs.size() < 2 or keys.size() != glbs.size() or (glbs[0] as PackedByteArray).is_empty():
		return null
	_let_go(old)
	var reuse := {}
	var first := true
	for c in old.get_children():
		if not (c is Node3D):
			continue
		# a body made without keys (scenes.gd): its first part is the base, the same for every dress
		if first and not c.has_meta("part_key"):
			c.set_meta("part_key", keys[0])
		first = false
		if c.has_meta("part_key"):
			reuse[String(c.get_meta("part_key"))] = c
	if not reuse.has(String(keys[0])):
		return null
	var at := old.transform
	var name := old.name
	var skeleton: Skeleton3D = (reuse[String(keys[0])] as Node).find_children("*", "Skeleton3D", true, false)[0]
	var path_before := String(holder.get_path_to(skeleton)) if holder.is_ancestor_of(skeleton) else ""
	var body := HeroBody.assemble(glbs, data.get("info", {}), keys, reuse, data.get("made", {}))
	holder.remove_child(old)
	old.free()
	body.name = name
	body.transform = at
	holder.add_child(body)
	holder.move_child(body, 0)
	hold(body, data)
	_show_effects(body, data)
	# The clips' tracks name the skeleton by its path under the holder (clip_anim.gd). The base
	# part's node may come back under another name (a node with an engine-given name, "@Node3D@12",
	# is named anew when it enters another parent), so the tracks are pointed at where the
	# skeleton is now.
	for p in holder.find_children("*", "AnimationPlayer", true, false):
		var player := p as AnimationPlayer
		var from: Node = player.get_node_or_null(player.root_node)
		if from == null:
			from = holder
		var now := String(from.get_path_to(skeleton))
		for anim_name in player.get_animation_list():
			var anim := player.get_animation(anim_name)
			if TRACE_TRACKS and anim.get_track_count() > 0:
				print("look: clip %s of %s: %d tracks, first on %s (before %s, now %s)" % [anim_name, player.get_path(), anim.get_track_count(),
					anim.track_get_path(0).get_concatenated_names(), path_before, now])
			for t in anim.get_track_count():
				var tp := anim.track_get_path(t)
				var names := String(tp.get_concatenated_names())
				# a track on the skeleton by a path that leads nowhere now (the one before this
				# dress, or an older one)
				if names != now and (names == path_before or (names.get_file() == String(skeleton.name) and from.get_node_or_null(NodePath(names)) == null)):
					anim.track_set_path(t, NodePath("%s:%s" % [now, tp.get_concatenated_subnames()]))
		player.clear_caches()
	return body


# What a body holds is taken away (before another dress).
static func _let_go(body: Node3D) -> void:
	for n in body.find_children("*", "Node3D", true, false):
		if is_instance_valid(n) and n.has_meta(HELD_META):
			n.get_parent().remove_child(n)
			n.free()


## Puts read()'s held things in the hands of `body` (HeroBody.assemble's), as viewer/wardrobe.gd
## `_hold` does for a hero whose pose keys the weapon bones: a thing with a skeleton of its own
## follows the hero's pose by bone names; one without hangs on the bone of the hand's hardpoint
## (the base model's hp_rightweapon / hp_leftweapon, a shield's hp_shield first), placed by the
## hardpoint's own transform. Returns what went where, for a check.
## HYPOTHESES (wardrobe.gd's, not seen in play): the clips of the play key the weapon bones; a
## bow goes to the left hand.
static func hold(body: Node3D, data: Dictionary) -> Array:
	var placed := []
	var skels := body.find_children("*", "Skeleton3D", true, false)
	var hardpoints: Array = data.get("hardpoints", [])
	var things: Array = data.get("held", [])
	if skels.is_empty():
		return placed
	var skeleton: Skeleton3D = skels[0]
	for k in things.size():
		var g: Dictionary = things[k]
		if g.is_empty() or (g.glb as PackedByteArray).is_empty():
			continue
		var scene: Node = g.get("made") if g.get("made") != null else HeroBody.scene_of(g.glb)
		g.erase("made")
		if scene == null:
			continue
		var kind := String(g.look.get("type_name", ""))
		var own := scene.find_children("*", "Skeleton3D", true, false)
		if not own.is_empty() and (own[0] as Skeleton3D).get_bone_count() > 3 and PoseFollowerScript.shares(skeleton, own[0]):
			scene.set_meta(HELD_META, true)
			body.add_child(scene)
			var follow = PoseFollowerScript.new()
			scene.add_child(follow)
			follow.setup(skeleton, own[0])
			_points_on_bones(own[0], g.get("points", []))
			placed.append("%s: %s (its own skeleton)" % [g.slot, g.look.get("name", "?")])
			continue
		var order: Array = HAND_HARDPOINTS[k]
		if k == 0 and kind == "Bow":
			order = HAND_HARDPOINTS[1]
		if k == 1 and kind.to_lower().contains("shield"):
			order = ["hp_shield"] + order
		var hp := {}
		for want in order:
			for h in hardpoints:
				if h.name == want and hp.is_empty():
					hp = h
		if hp.is_empty():
			scene.free()
			continue
		# the thing's own root turn (the exporter's Y up) is undone: the hardpoint is in the
		# model's axes, which are the skeleton's
		for c in scene.get_children():
			if c is Node3D:
				(c as Node3D).transform = Transform3D.IDENTITY
		var slot_of := int(data.get("class_slot", -1))
		var woman := bool(data.get("female", false))
		var at := Transform3D(Basis(hp.rotation as Quaternion), hp.position as Vector3) * _offset(g, int(hp.get("hash", 0)), slot_of, woman)
		var b := skeleton.find_bone(String(hp.bone)) if String(hp.bone) != "" else -1
		var inner := Node3D.new()
		inner.set_meta(MoreEffects.WEAPON_POINTS, MoreEffects.points_of({"hardpoints": g.get("points", [])}))      # (the trails of his blades begin there)
		var top: Node3D = inner
		if b >= 0:
			var att := BoneAttachment3D.new()
			att.bone_name = String(hp.bone)
			inner.transform = skeleton.get_bone_global_rest(b).affine_inverse() * at
			att.add_child(inner)
			top = att
		else:
			inner.transform = at
		top.set_meta(HELD_META, true)
		# where it is in the hand, and where it hangs sheathed (sheathe()): the same reckoning on
		# the sheath's hardpoint
		var places := {"hand": [String(hp.bone) if b >= 0 else "", inner.transform]}
		var sh := _sheath_hardpoint(hardpoints, int(g.get("weapon_class", -1)), k)
		var sb := skeleton.find_bone(String(sh.bone)) if not sh.is_empty() and String(sh.bone) != "" else -1
		if sb >= 0 and b >= 0:
			places["sheath"] = [String(sh.bone), skeleton.get_bone_global_rest(sb).affine_inverse() * Transform3D(Basis(sh.rotation as Quaternion), sh.position as Vector3) * _offset(g, int(sh.get("hash", 0)), slot_of, woman), String(sh.name)]
		top.set_meta(PLACES_META, places)
		skeleton.add_child(top)
		inner.add_child(scene)
		placed.append("%s: %s (%s on %s)" % [g.slot, g.look.get("name", "?"), hp.name, hp.bone])
	return placed


# The hardpoints of a held thing with a skeleton of its own (a bow) go with the bone each is on.
static func _points_on_bones(skel: Skeleton3D, points: Array) -> void:
	var by := {}
	for p in points:
		var b := skel.find_bone(String(p.bone)) if String(p.get("bone", "")) != "" else -1
		if b >= 0:
			(by.get_or_add(b, {}) as Dictionary)[int(p.hash)] = skel.get_bone_global_rest(b).affine_inverse() * (MoreEffects.points_of({"hardpoints": [p]})[int(p.hash)] as Transform3D)
	for b in by:
		var att := BoneAttachment3D.new()
		att.bone_name = skel.get_bone_name(b)
		att.set_meta(MoreEffects.WEAPON_POINTS, by[b])
		skel.add_child(att)


# --- in play: the hero's body follows the inventory ---------------------------------------

static var _work := {}                   # holder's id -> {again, storage, actor, inventory, holder, run}


## Call when what is worn changes (inventory.gd `slot_changed`), and once when the hero is made
## if he wears something: has the new look read and dresses `holder` when it is read. A change
## that comes meanwhile is read after it.
## `run`: the game's ONE worker (game.gd `run(work, done) -> bool`, false while it is busy). The
## native storage is not safe for two threads, so nothing here reads it on a thread of its own
## or on the main thread: the read waits, a frame at a time, until the worker takes it.
## `dressed`: called each time the new look is on (an open character window copies the body anew).
static func follow(storage, actor: int, inventory, holder: Node3D, run: Callable, dressed := Callable()) -> void:
	if holder == null or not is_instance_valid(holder) or not run.is_valid() or not Rules.flag("inventory.hero_changes_clothes", true):
		return
	var id := holder.get_instance_id()
	if _work.has(id):
		_work[id].again = true
		return
	_work[id] = {"again": false, "storage": storage, "actor": actor, "inventory": inventory, "holder": holder, "run": run, "dressed": dressed}
	_ask(id)


# The keys of the parts the holder's body has on.
static func _part_keys(holder: Node) -> Dictionary:
	var out := {}
	for n in holder.find_children("*", "Node3D", true, false):
		if n.has_meta("part_key"):
			out[String(n.get_meta("part_key"))] = true
	return out


# Worker: the nodes of the parts the body has not (`has`) and of the held things, for redress(): made
# on the main thread they held the picture 0.3 to 0.4 s. The base part is always the body's own.
static func _make_ahead(data: Dictionary, has: Dictionary) -> void:
	var made := {}
	for i in range(1, mini((data.keys as Array).size(), (data.glbs as Array).size())):
		var key := String(data.keys[i])
		if not has.has(key) and not made.has(key) and not (data.glbs[i] as PackedByteArray).is_empty():
			var scene := HeroBody.scene_of(data.glbs[i])
			if scene != null:
				made[key] = scene
	data["made"] = made
	for g: Dictionary in data.held:
		if not g.is_empty() and not (g.glb as PackedByteArray).is_empty():
			g["made"] = HeroBody.scene_of(g.glb)


# What _make_ahead made and no body took.
static func _free_made(data) -> void:
	if not (data is Dictionary):
		return
	for scene in (data.get("made", {}) as Dictionary).values():
		scene.free()
	data["made"] = {}
	for g: Dictionary in data.get("held", []):
		if g.get("made") != null:
			g.made.free()
		g.erase("made")


# Hands the read to the worker, or waits a frame and asks again while it is busy.
static func _ask(id: int) -> void:
	var w: Dictionary = _work.get(id, {})
	if w.is_empty():
		return
	var holder = w.holder
	if not is_instance_valid(holder) or not (holder as Node).is_inside_tree():
		_work.erase(id)
		return
	w.again = false
	# what is worn is copied here, on the main thread: the worker must not read the inventory
	# while the play changes it
	var worn := _Worn.new(w.inventory)
	var storage = w.storage
	var actor: int = w.actor
	var has := _part_keys(holder)
	var taken: bool = (w.run as Callable).call(func():
		var data := read(storage, actor, worn)
		_make_ahead(data, has)
		return data,
		func(data): _followed(id, data))
	if not taken:
		(holder as Node).get_tree().process_frame.connect(func(): _ask(id), CONNECT_ONE_SHOT)


## The things in the hero's hands shown or hidden, now and for whatever follow() puts there later.
## A cutscene hides them: its own records say what its people hold (the opening's hero rides
## with empty hands and draws his weapons after it), not what the hero wears.
static func show_held(holder: Node3D, on: bool) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	holder.set_meta("held_shown", on)
	_apply_shown(holder)


## The held things sheathed (on: each hangs on its sheath's hardpoint and is seen there; one with
## no such place, by the rule "look.sheath_places" or the model, is hidden) or in the hands again
## (off: seen as show_held() says). Now and for whatever follow() puts there later.
static func sheathe(holder: Node3D, on: bool) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	holder.set_meta("held_sheathed", on)
	_apply_shown(holder)


static func _apply_shown(holder: Node3D) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	var on := bool(holder.get_meta("held_shown", true))
	var sheathed := bool(holder.get_meta("held_sheathed", false))
	for n in holder.find_children("*", "Node3D", true, false):
		if n.has_meta(HELD_META):
			var places: Dictionary = n.get_meta(PLACES_META, {})
			var to: Array = places.get("sheath" if sheathed and places.has("sheath") else "hand", [])
			if n is BoneAttachment3D and to.size() >= 2 and n.get_child_count() > 0 and n.get_child(0) is Node3D:
				(n as BoneAttachment3D).bone_name = String(to[0])
				(n.get_child(0) as Node3D).transform = to[1]
			(n as Node3D).visible = (places.has("sheath") and n is BoneAttachment3D) if sheathed else on


static func _followed(id: int, data) -> void:
	var w: Dictionary = _work.get(id, {})
	if w.is_empty():
		_free_made(data)
		return
	if not is_instance_valid(w.holder) or not (data is Dictionary):
		_free_made(data)
		_work.erase(id)
		return
	if w.again:
		_free_made(data)
		_ask(id)
		return
	_work.erase(id)
	var ts := Time.get_ticks_usec()
	var body := redress(w.holder, data)
	_free_made(data)
	w.holder.set_meta("in_hands", (data.held as Array).map(func(g): return maxi(0, int(g.get("weapon_class", 0)))))      # (prologue.gd: the clips for them)
	print("look: the hero dressed in %.0f ms" % ((Time.get_ticks_usec() - ts) / 1000.0))
	_apply_shown(w.holder)
	print("look: styles %s, %d parts, held %s, dressed %s; no part for %s" % [str(data.styles), (data.parts as Array).size(),
		str((data.held as Array).map(func(g): return String(g.get("slot", "")))), str(body != null), str(data.missing)])
	if (w.dressed as Callable).is_valid():
		w.dressed.call()


# --- for checks: clothes put on and taken off in play ---------------------------------------

const CHECK_TRIES := 12                  # how many of a slot's wardrobe items are tried (a check's bound)


## For checks (prologue.gd `--dress-check=<png prefix>[,<seconds before>[,<seconds between>]]`):
## in play, a picture as the hero stands (<prefix>_before.png), then a piece of armour on every
## slot the actor's wardrobe has one for that this hero may wear (<prefix>_on.png), then all of
## it off again (<prefix>_off.png). The pictures are taken with the character panel open, so the
## hero in the world and the panel's model are both in them. For any class: the pieces come
## from storage.wardrobe(actor), read and rolled on the game's one worker (`run`).
static func check_in_play(host: Node, storage, actor: int, inventory, items, run: Callable, bag, spec: String) -> void:
	# the check wears things, puts one in the bag and buys ranks: it gives all of it back, but a
	# run cut short would leave it in the save, so only a check's own save folder (--save-dir)
	# takes it, never the player's hero
	if SaveGame.dir == SaveGame.DEFAULT_DIR and SaveGame.current != "":
		print("dress check: left out: it changes the save, and this is the player's own (give --save-dir)")
		return
	var parts := spec.split(",")
	var prefix := String(parts[0])
	var before := float(parts[1]) if parts.size() > 1 else 8.0
	var between := float(parts[2]) if parts.size() > 2 else 4.0
	var tree := host.get_tree()
	await tree.create_timer(before).timeout
	# the play alone, no panel opened: the bar at the bottom as the records lay it out
	host.get_viewport().get_texture().get_image().save_png(prefix + "_hud.png")
	print("dress check: picture saved: %s" % (prefix + "_hud.png"))
	await _check_picture(host, bag, prefix + "_before.png")
	var level := int(inventory.level)
	var got := [null]
	while not bool(run.call(func(): return _check_pieces(storage, actor, items, level), func(r): got[0] = r if r is Array else [])):
		await tree.process_frame
	while got[0] == null:
		await tree.process_frame
	var worn := []
	var names := []
	for i in SLOTS.size():
		for inst in (got[0][i] if i < (got[0] as Array).size() else []):
			if not inventory.equipped.has(SLOTS[i]) and inventory.equip(inst):
				worn.append(SLOTS[i])
				names.append("%s %d" % [SLOTS[i], int(inst.get("sno", 0))])
				break
	print("dress check: put on %s" % ", ".join(names))
	await tree.create_timer(between).timeout
	await _check_picture(host, bag, prefix + "_on.png")
	# a second piece of a worn kind in the bag, the mouse over it: it against the worn one
	if bag != null and is_instance_valid(bag) and not worn.is_empty():
		var at := -1
		var tab := 0
		for i in SLOTS.size():
			if at >= 0 or not (SLOTS[i] in worn):
				continue
			for inst in (got[0][i] as Array):
				if at < 0 and int(inst.get("sno", 0)) != int(inventory.equipped[SLOTS[i]].get("sno", 0)) and inventory.add(inst) == 0:
					tab = inventory.tab_of(inst)
					for c in inventory.cells(tab).size():
						if at < 0 and int(inventory.cell(tab, c).get("sno", 0)) == int(inst.get("sno", 0)):
							at = c
		if at >= 0:
			bag.open()
			for i in 20:
				await tree.process_frame
			var at_once: bool = bag.show_tip_for(tab, at)
			for i in 90:
				await tree.process_frame
			print("dress check: tooltip shown at once %s, after 90 frames %s (tab %d cell %d)" % [str(at_once), str(bag._tip.visible), tab, at])
			host.get_viewport().get_texture().get_image().save_png(prefix + "_tip.png")
			print("dress check: picture saved: %s_tip.png" % prefix)
			bag.close()
			# the check's own piece leaves the bag again: the hero is left as he was
			var back: Dictionary = inventory.remove(tab, at)
			print("dress check: the bag's piece taken back %d" % int(back.get("sno", 0)))
	for slot in worn:
		inventory.take_off(slot)
	print("dress check: taken off %s" % ", ".join(worn))
	await tree.create_timer(between).timeout
	await _check_picture(host, bag, prefix + "_off.png")
	# the HUD alone again, the panel closed: what the first picture was too early for (a
	# continued game's quest enters its phase after it) shows here, the tracker's entry
	for i in 30:
		await tree.process_frame
	host.get_viewport().get_texture().get_image().save_png(prefix + "_hud_after.png")
	print("dress check: picture saved: %s_hud_after.png" % prefix)
	# every main page of the panel (the character's, the class's, abilities, activities)
	if bag != null and is_instance_valid(bag) and bag.has_method("picture_pages"):
		# a fourth number of the spec: the hero's level for the Abilities page's "bought" picture
		# (`--dress-check=<prefix>,<before>,<between>,<level>`)
		await bag.picture_pages(prefix, 1800, int(parts[3]) if parts.size() > 3 else 0)
	print("dress check: done")


# On the worker: for each slot the first CHECK_TRIES items of the actor's wardrobe, rolled.
static func _check_pieces(storage, actor: int, items, level: int) -> Array:
	_lock.lock()
	if not _wardrobes.has(actor):
		_wardrobes[actor] = storage.wardrobe(actor)
	var lists: Array = _wardrobes[actor]
	_lock.unlock()
	var out := []
	for i in SLOTS.size():
		var rolled := []
		for e in (lists[i] if i < lists.size() else []):
			if rolled.size() >= CHECK_TRIES:
				break
			var inst: Dictionary = items.roll(int(e.get("item", 0)), level, 3)
			if not inst.is_empty():
				rolled.append(inst)
		out.append(rolled)
	return out


static func _check_picture(host: Node, bag, path: String) -> void:
	var tree := host.get_tree()
	if bag != null and is_instance_valid(bag):
		bag.open()
	for i in 40:
		await tree.process_frame
	host.get_viewport().get_texture().get_image().save_png(path)
	print("dress check: picture saved: %s" % path)
	if bag != null and is_instance_valid(bag) and bag.has_method("model_clip_state"):
		print("dress check: the panel's model: %s" % bag.model_clip_state())
	if bag != null and is_instance_valid(bag):
		bag.close()


# What styles() and held() ask of an inventory, as it was at one moment.
class _Worn:
	var equipped := {}
	var _weapon := {}
	func _init(inventory) -> void:
		equipped = inventory.equipped.duplicate()
		_weapon = inventory.weapon()
	func weapon(_slot := "") -> Dictionary:
		return _weapon
