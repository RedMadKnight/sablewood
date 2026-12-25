# A check of viewer/inventory.gd and viewer/ui_inventory.gd.
#   godot [--headless] --path . --script res://viewer/inventory_check.gd -- <game> <defs> [L<locale>] [class sno]
# Printed for every class (or the one given): its slots, its starting items worn, then the rules
# tried on them (take off, wear again, a second weapon, the bag's stacks, a move, a sort).
# With a window (not --headless) the screen is opened for the class and saved as
# res://scratch/inventory_<class sno>.png.
extends SceneTree

var InventoryScript = null
var UiInventoryScript = null
var InventoryLook = null
var HeroBody = null

var failed := 0


# The windows name Game, which stands only after _initialize: the scripts are loaded in _run.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	InventoryScript = load("res://viewer/inventory.gd")
	UiInventoryScript = load("res://viewer/ui_inventory.gd")
	InventoryLook = load("res://viewer/inventory_look.gd")
	HeroBody = load("res://viewer/hero_body.gd")
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if a.size() < 2 or s == null or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("inventory_check: <game> <defs> [L<locale>] [class sno]")
		quit(1)
		return
	var from := 2
	if a.size() > 2 and a[2].begins_with("L"):
		s.set_locale(a[2].substr(1))
		from = 3
	var only := int(a[from]) if a.size() > from else 0
	var items = load("res://viewer/items.gd").new(s)
	var shown_class := 0
	var shown_inv = null
	for en in s.toc_entries(74):
		var cls := int(en.id)
		if items.class_index(cls) < 0 or (only != 0 and cls != only):
			continue
		if "pages" in a:
			# the main pages alone (the strip of tabs, each page built and filled): `... <class> pages`
			print("\n===== %s (%d): the main pages" % [items.class_name_of(cls), cls])
			_main_pages(s, items, cls)
			continue
		var inv = InventoryScript.new(s, items, cls, 1)
		print("\n===== %s (%d): slots %s; arsenal %s" % [items.class_name_of(cls), cls, str(inv.slots()), str(inv.has_arsenal())])
		inv.fill_starting(1)
		for slot in inv.slots():
			if inv.equipped.has(slot):
				var it: Dictionary = inv.equipped[slot]
				print("  %-16s %s (%d) body %s tab %d" % [slot, it.name, int(it.sno), str(inv.body_slots(it)), inv.tab_of(it)])
		print("  weapon damage %s, speed %.2f, armour %d" % [str(inv.weapon_damage()), inv.weapon_speed(), inv.armor()])
		# the panel's numbers (inventory.gd: what of them is the records' and what is ours)
		var core := []
		for attr in inv.CORE_STATS:
			core.append("%s %d" % [attr, inv.core_stat(attr)])
		print("  panel: weapon damage a second %.1f, life %.0f, armour takes %.3f, toughness %.0f; %s (benefit 1 from %d, 2 from %d)" % [
			inv.weapon_dps(), inv.base_life(), inv.armor_reduction(), inv.toughness(), ", ".join(core), inv.core_stat_of_benefit(1), inv.core_stat_of_benefit(2)])
		var main: int = inv.core_stat_of_benefit(1)
		_expect("the class's main core number is the largest", main >= 0 and inv.core_stat(inv.CORE_STATS[main]) == inv.CORE_MAIN + roundi(inv.attribute(inv.CORE_STATS[main])))
		inv.level = 5
		_expect("four levels add four to each core number", inv.core_stat(inv.CORE_STATS[main]) == inv.CORE_MAIN + 4 * inv.CORE_PER_LEVEL + roundi(inv.attribute(inv.CORE_STATS[main])) and inv.base_life() > 0.0)
		inv.level = 1
		_rules(inv, items, s)
		_hands(s, items, cls)
		_counted(s, items, cls)
		_look(inv, s, cls)
		await _screen_rules(s, items, cls)
		if shown_inv == null:
			shown_class = cls
			shown_inv = inv
	print("\ninventory_check: %d failed" % failed)
	if DisplayServer.get_name() == "headless" or shown_inv == null:
		quit(1 if failed > 0 else 0)
		return
	# the screen, with a few things in the bag to look at
	var ui = _ui
	root.size = Vector2i(1600, 1000)
	# the hero's model for the doll: the class's male actor in what the inventory has worn
	# (inventory_look.gd), unposed
	var model: Node3D = null
	var actor := _actor_of(s, shown_class)
	if actor > 0:
		var data = InventoryLook.read(s, actor, shown_inv)
		var built = InventoryLook.make(data)
		if built != null:
			# as the play holds it (scenes.gd): under a node of its own, turned into a Z up space
			model = Node3D.new()
			built.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
			model.add_child(built)
		print("model: actor %d, %d parts, styles %s, built %s" % [actor, (data.parts as Array).size(), str(data.styles), str(model != null)])
	var bg := ColorRect.new()
	bg.color = Color(0.22, 0.25, 0.27)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var screen = UiInventoryScript.new()
	root.add_child(screen)
	var ok: bool = screen.setup(s, ui, items, shown_inv, {"name": "Sablewood"})
	print("screen: setup %s, image lookups that found nothing %d (counted by call), slot cells %d, bag tabs %d, tab buttons %d" % [
		str(ok), screen.dlg.missing_images, screen._slot_cells.size(), screen._bag_cells.size(), screen._tab_buttons.size()])
	screen.set_model(model)
	screen.open()
	print("tab names: %s; model shown %s" % [str(screen._tab_names), str(screen._model_view != null and screen._model_view.visible)])
	# the pictures the panel names that no frame is found for: control, field, handle
	var lost := {}
	for n in screen.panel.find_children("*", "Control", true, false):
		if not n.has_meta("ui_style"):
			continue
		var imgs: Dictionary = (n.get_meta("ui_style") as Dictionary).get("images", {})
		for k in imgs:
			if screen.dlg.ui.frame(int(imgs[k])).is_empty() and screen.dlg._table_frame(int(imgs[k])).is_empty():
				lost[int(imgs[k])] = "%s.%s" % [n.name, k]
	print("pictures not found: %d handles" % lost.size())
	for h in lost:
		print("  %d %s" % [h, lost[h]])
	for i in 30:
		await process_frame
	var f := FileAccess.open("res://scratch/inventory_%d.txt" % shown_class, FileAccess.WRITE)
	_dump(screen, 0, f)
	root.get_texture().get_image().save_png("res://scratch/inventory_%d.png" % shown_class)
	# the mouse: a press on the consumables' tab, a drag over the model, then back to the gear
	if screen._tab_buttons.has(2):
		var b: Control = screen._tab_buttons[2]
		var at: Vector2 = b.get_global_transform() * Vector2(20, 20)
		for down in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = down
			e.position = at
			e.global_position = at
			root.push_input(e)
			await process_frame
		_expect("a press on the tab at %s shows tab 2 (shown %d, name '%s')" % [str(at.round()), screen.tab, str(screen._tab_names.get(screen.tab, ""))], screen.tab == 2)
		root.get_texture().get_image().save_png("res://scratch/inventory_%d_tab.png" % shown_class)
		screen.show_tab(0)
		for i in 3:
			await process_frame
		var xs := []
		for k in screen._tab_buttons:
			xs.append("%d: x %.0f w %.0f" % [k, (screen._tab_buttons[k] as Control).position.x, (screen._tab_buttons[k] as Control).size.x])
		print("  tabs laid out again: %s" % ", ".join(xs))
	if screen._model_view != null and screen._model_view.visible:
		var mid: Vector2 = screen._model_view.get_global_transform() * (screen._model_view.size * 0.5)
		var was: float = screen._model_turn
		var m := InputEventMouseMotion.new()
		m.position = mid
		m.global_position = mid
		m.relative = Vector2(60, 0)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(m)
		await process_frame
		_expect("a drag over the model turns it (%.2f -> %.2f)" % [was, screen._model_turn], not is_equal_approx(was, screen._model_turn))
		for i in 5:
			await process_frame
		root.get_texture().get_image().save_png("res://scratch/inventory_%d_turned.png" % shown_class)
	# the tooltip of the first worn item
	for slot in screen._slot_cells:
		if shown_inv.equipped.has(slot):
			screen._hovered(screen._slot_cells[slot])
			break
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png("res://scratch/inventory_%d_tip.png" % shown_class)
	if model != null:
		model.free()
	quit(1 if failed > 0 else 0)


func _actor_of(s, cls: int) -> int:
	var cj = JSON.parse_string(s.record_json(cls))
	if cj is Dictionary and cj.get("snoActorMale") is Dictionary:
		return int(cj.snoActorMale.get("sno", 0))
	return 0


# The look of what is worn: which worn armour the class's male actor has a part for.
func _look(inv, s, cls: int) -> void:
	var actor := _actor_of(s, cls)
	if actor <= 0:
		return
	# the starting things are weapons, so armour of the class's own looks is put on for this:
	# PlayerClassDefinition.arItemTiers[0] (snoTorso, snoLegs, ...: inventory.gd TIER_FIELDS)
	var cj = JSON.parse_string(s.record_json(cls))
	var tiers: Array = cj.get("arItemTiers", []) if cj is Dictionary else []
	var put := []
	if not tiers.is_empty() and tiers[0] is Dictionary:
		for f in tiers[0]:
			var ref = tiers[0][f]
			if not (ref is Dictionary) or int(ref.get("sno", 0)) <= 0:
				continue
			var piece: Dictionary = inv.items.roll(int(ref.sno), 1, 3)
			if not piece.is_empty() and not inv.slots_for(piece).is_empty() and String(inv.slots_for(piece)[0]) in InventoryLook.SLOTS and inv.equip(piece):
				put.append("%s %s" % [f, ref.get("name", "?")])
	print("  look: put on %s" % ", ".join(put))
	var st = InventoryLook.styles(s, actor, inv)
	print("  look: actor %d styles %s, parts found for %s, none for %s" % [actor, str(st.styles), str(st.found), str(st.missing)])
	var worn_armour := 0
	for slot in InventoryLook.SLOTS:
		if inv.equipped.has(slot):
			worn_armour += 1
	# told, not failed: a piece the native wardrobe(actor) does not list keeps the default part
	# (inventory_look.gd: ours); which items it lists is the native module's
	print("  look: %d of %d worn pieces of armour have a part to show" % [(st.found as Dictionary).size(), worn_armour])
	_expect("every worn piece of armour has a style its actor has a part for (%d of %d)" % [(st.found as Dictionary).size(), worn_armour], (st.missing as Dictionary).is_empty())
	# the body in play: made bare (as scenes.gd makes it, no keys), then dressed in what is worn
	# with the base part and its skeleton kept
	var bare = InventoryScript.new(s, inv.items, cls, 1)
	var plain = InventoryLook.read(s, actor, bare)
	if (plain.glbs as Array).size() < 2:
		print("  look: the actor has no parts of its own")
		return
	var holder := Node3D.new()
	root.add_child(holder)
	var first = HeroBody.assemble(plain.glbs, plain.info)
	holder.add_child(first)
	var skeleton = first.find_children("*", "Skeleton3D", true, false)[0]
	var path := holder.get_path_to(skeleton)
	# a clip as the play's (clip_anim.gd): a track on a bone by the skeleton's path under the holder
	var player := AnimationPlayer.new()
	holder.add_child(player)
	var clip := Animation.new()
	clip.track_set_path(clip.add_track(Animation.TYPE_ROTATION_3D), NodePath("%s:%s" % [path, skeleton.get_bone_name(0)]))
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", clip)
	player.add_animation_library("", lib)
	var data = InventoryLook.read(s, actor, inv)
	var body = InventoryLook.redress(holder, data)
	var held := []
	for n in (body.find_children("*", "Node3D", true, false) if body != null else []):
		if n.has_meta(InventoryLook.HELD_META):
			held.append(n.get_class())
	var wanted := 0
	for g in data.held:
		wanted += 0 if (g as Dictionary).is_empty() else 1
	print("  look: parts %s -> %s; held %s" % [str((plain.parts as Array).map(func(q): return String(q.name))), str((data.parts as Array).map(func(q): return String(q.name))),
		str((data.held as Array).map(func(g): return "%s %s" % [g.get("slot", "-"), (g.get("look", {}) as Dictionary).get("name", "")]))])
	_expect("dressed, the body keeps its skeleton and the clip's track still finds it (%s)" % clip.track_get_path(0), body != null and is_instance_valid(skeleton)
		and holder.get_node_or_null(NodePath(clip.track_get_path(0).get_concatenated_names())) == skeleton and body.get_child_count() >= (data.parts as Array).size())
	_expect("the %d things he holds are on the body (%s)" % [wanted, ", ".join(held)], held.size() == wanted)
	# the panel's copy of that hero: its own clip on its own skeleton, the hero's left as it was
	var twin := holder.duplicate() as Node3D
	root.add_child(twin)
	UiInventoryScript.own_clips(holder, twin)
	var twin_player := twin.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var twin_skeleton = twin.find_children("*", "Skeleton3D", true, false)[0]
	var twin_clip: Animation = twin_player.get_animation("idle") if twin_player.has_animation("idle") else null
	_expect("the panel's copy plays its own clip on its own skeleton (%s), the hero's is untouched" % (twin_clip.track_get_path(0) if twin_clip != null else NodePath()),
		twin_clip != null and twin_clip != clip and twin.get_node_or_null(NodePath(twin_clip.track_get_path(0).get_concatenated_names())) == twin_skeleton
		and holder.get_node_or_null(NodePath(clip.track_get_path(0).get_concatenated_names())) == skeleton)
	twin.free()
	# taken off again: the same body bare, nothing held
	var again = InventoryLook.redress(holder, plain)
	var left := 0
	for n in (again.find_children("*", "Node3D", true, false) if again != null else []):
		left += 1 if n.has_meta(InventoryLook.HELD_META) else 0
	_expect("undressed, the skeleton is still the same and the hands are empty", again != null and holder.get_node_or_null(NodePath(clip.track_get_path(0).get_concatenated_names())) == skeleton and left == 0)
	holder.free()
	_expect("five styles, one for each of the body's parts", (st.styles as PackedInt32Array).size() == InventoryLook.SLOTS.size())


# The two hands (a class without the arsenal): a thing that takes both (items.gd two_handed:
# the item type's label "2-Hand") and a thing of the other hand push one another to the bag.
# The things come from the class's own held items (native wardrobe_gear: main hand, off hand).
func _hands(s, items, cls: int) -> void:
	var inv = InventoryScript.new(s, items, cls, 1)
	if inv.has_arsenal():
		print("  hands: the class has the arsenal, each weapon its own slot")
		return
	var gear: Array = s.wardrobe_gear(_actor_of(s, cls))
	var both := {}
	var one := {}
	var off := {}
	for k in mini(2, gear.size()):
		var tried := 0
		for e in gear[k]:
			if tried >= 60 or (not both.is_empty() and not one.is_empty() and not off.is_empty()):
				break
			tried += 1
			var inst: Dictionary = items.roll(int(e.item), 1, 7)
			if inst.is_empty():
				continue
			var fits: Array = inv.slots_for(inst)
			if "main_hand" in fits and bool(inst.get("two_handed", false)) and both.is_empty():
				both = inst
			elif "main_hand" in fits and not bool(inst.get("two_handed", false)) and one.is_empty():
				one = inst
			elif "off_hand" in fits and not ("main_hand" in fits) and off.is_empty():
				off = inst
	print("  hands: two-handed %s, one-handed %s, off hand %s" % [both.get("name", "none"), one.get("name", "none"), off.get("name", "none")])
	if both.is_empty() or off.is_empty():
		print("  hands: the class's held items lack one of them, nothing to try")
		return
	var free: int = inv.free_cells(0)
	if not one.is_empty():
		_expect("a one-handed thing and an off hand thing are worn together", inv.equip(one, "main_hand") and inv.equip(off, "off_hand") and inv.equipped.size() == 2)
		_expect("a two-handed thing in the main hand sends both to the bag", inv.equip(both, "main_hand") and inv.equipped.size() == 1 and inv.free_cells(0) == free - 2)
	else:
		_expect("the off hand thing is worn", inv.equip(off, "off_hand"))
		_expect("a two-handed thing in the main hand sends it to the bag", inv.equip(both, "main_hand") and inv.equipped.size() == 1 and inv.free_cells(0) == free - 1)
	var left: int = inv.free_cells(0)
	_expect("an off hand thing then sends the two-handed one to the bag", inv.equip(off.duplicate(true), "off_hand") and not inv.equipped.has("main_hand") and inv.free_cells(0) == left - 1)


# The weapon that is counted (inventory.gd weapon()) in a class with the arsenal: with one of the
# one-handed pair off it is the other, with both off the two-handed one; and the hero's right hand
# (inventory_look.gd held()) holds that very weapon.
func _counted(s, items, cls: int) -> void:
	var inv = InventoryScript.new(s, items, cls, 100)
	if not inv.has_arsenal():
		return
	var main := {}
	var second := {}
	var big := {}
	var big_slot := ""
	for list in s.wardrobe_gear(_actor_of(s, cls)):
		var tried := 0
		for e in list:
			if tried >= 400 or not (main.is_empty() or second.is_empty() or big.is_empty()):
				break
			tried += 1
			var inst: Dictionary = items.roll(int(e.item), 1, 7)
			if inst.is_empty() or not (inst.get("base", {}) as Dictionary).has("damage"):
				continue
			var fits: Array = inv.slots_for(inst)
			if main.is_empty() and "one_hand_main" in fits:
				main = inst
			elif second.is_empty() and "one_hand_off" in fits:
				second = inst
			elif big.is_empty():
				for slot in ["two_hand_ranged", "two_hand_blunt", "two_hand_slash"]:
					if big.is_empty() and slot in fits:
						big = inst
						big_slot = slot
	print("  counted weapon: order %s; %s, %s, %s (%s)" % [str(inv.COUNTED), main.get("name", "none"), second.get("name", "none"), big.get("name", "none"), big_slot])
	_expect("the class has two one-handed weapons and a two-handed one to try", not (main.is_empty() or second.is_empty() or big.is_empty()))
	if main.is_empty() or second.is_empty() or big.is_empty():
		return
	_expect("all three are worn", inv.equip(main, "one_hand_main") and inv.equip(second, "one_hand_off") and inv.equip(big, big_slot))
	_counts(s, inv, "all worn", "one_hand_main", "one_hand_off")
	inv.take_off("one_hand_main")
	_counts(s, inv, "the first one-handed off", "one_hand_off", "")
	var again = InventoryScript.new(s, items, cls, 100)
	again.from_save(inv.to_save())
	_counts(s, again, "the same, read from a save", "one_hand_off", "")
	inv.take_off("one_hand_off")
	_counts(s, inv, "both off", big_slot, "")
	inv.equip(main, "one_hand_main")
	_counts(s, inv, "the first worn again", "one_hand_main", "")
	inv.equip(second, "one_hand_off")
	inv.take_off("one_hand_off")
	_counts(s, inv, "the second off", "one_hand_main", "")


func _counts(s, inv, what: String, slot: String, left: String) -> void:
	_expect("%s: %s is counted" % [what, slot], inv.equipped.has(slot) and is_same(inv.weapon(), inv.equipped[slot]))
	var hands: Array = InventoryLook.held(s, inv)
	var got := [String((hands[0] as Dictionary).get("slot", "")), String((hands[1] as Dictionary).get("slot", ""))]
	_expect("%s: in the hands %s" % [what, str(got)], got == [slot, left])


# The strip of main pages over the panel and the pages behind its tabs (ui_main_tabs.gd,
# ui_panel_page.gd): which tabs the class gets, that choosing one shows its page and hides the
# character's, what each page holds, and how long building them took.
func _main_pages(s, items, cls: int) -> void:
	if _ui == null:
		_ui = ClassDB.instantiate("SwUi")
		_ui.build_frames(s)
	var inv = InventoryScript.new(s, items, cls, 1)
	inv.fill_starting(1)
	var screen = UiInventoryScript.new()
	root.add_child(screen)
	var t0 := Time.get_ticks_msec()
	if not screen.setup(s, _ui, items, inv, {"name": "Sablewood"}):
		_expect("the screen is built", false)
		screen.free()
		return
	print("  screen built in %d ms" % (Time.get_ticks_msec() - t0))
	screen.open()
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = Vector2(1920, 1080)
	screen._layout()
	var tabs = screen.main_tabs
	_expect("the strip of main pages is built", tabs != null and tabs.panel != null)
	if tabs == null:
		screen.free()
		return
	var line := []
	for t in tabs.tabs:
		var b: Button = t.button
		line.append("%s '%s' [%s] at %s %s icon %s" % [t.screen, t.title, t.key, str(b.global_position.round()), str(b.size), str(b.get_node_or_null("KitIcon") != null)])
	print("  tabs: %s" % "; ".join(line))
	print("  strip at %s %s (scale %.3f), title '%s', key '%s'" % [str(tabs.panel.global_position.round()), str(tabs.panel.size), screen.root.scale.x,
		(tabs.kit.node("MenuTitle_Text") as Label).text, (tabs.kit.node("MenuTitle_Prompt") as Label).text])
	_expect("the character's tab is first and chosen", tabs.tabs.size() >= 3 and String(tabs.tabs[0].screen) == "Inventory" and tabs.current == "Inventory")
	_expect("every tab has a name and a picture", tabs.tabs.all(func(t): return String(t.title) != "" and (t.button as Node).get_node_or_null("KitIcon") != null))
	var seen := []
	for n in ["Hero_Name", "Hero_Title", "MaterialsButton", "Wardrobe_Icon_Button", "HeroInfo_Buttons_Stack", "Tab_Name"]:
		var c = screen._node(n)
		seen.append("%s %s" % [n, ("'%s' at %s %s on %s" % [str(c.get("text")), str(c.global_position.round()), str(c.size.round()), str(_on(c, screen))]) if c != null else "none"])
	print("  character page: %s" % "; ".join(seen))
	var plates := []
	for t in tabs.tabs:
		var picked: Dictionary = (t.button as Button).get_meta("kit_picked", {})
		var plain: Dictionary = (t.button as Button).get_meta("kit_plain", {})
		plates.append("%s plain %s picked %s chosen %s" % [t.screen, str(plain.keys()), str(picked.keys()), str((t.button as Button).get_meta("kit_chosen", false))])
	print("  tab plates: %s" % "; ".join(plates))
	_expect("every main tab has a plate of its own for the chosen state", tabs.tabs.all(func(t): return not ((t.button as Button).get_meta("kit_picked", {}) as Dictionary).is_empty()))
	var tall := []
	for np in tabs.find_children("*", "NinePatchRect", true, false):
		tall.append("%s %s min %s" % [np.get_parent().get_parent().name, str((np as Control).size.round()), str((np as Control).get_combined_minimum_size().round())])
	print("  strip plates: %s" % "; ".join(tall))
	_expect("no plate of the strip is higher than the strip", tabs.find_children("*", "NinePatchRect", true, false).all(func(np): return (np as Control).get_combined_minimum_size().y <= tabs.panel.size.y + 1.0))
	for n in ["PlayerProfile_Button", "Wardrobe_Icon_Button"]:
		var hb = screen._node(n)
		_expect("the hero's button %s has its picture" % n, hb != null and hb.get_node_or_null("KitIcon") != null)
	var close_button = screen._node("ClosePanel")
	_expect("the panel has its close button on (%s)" % (str(close_button.global_position.round()) if close_button != null else "none"), close_button != null and _on(close_button, screen))
	for t in tabs.tabs:
		var name := String(t.screen)
		if name == "Inventory":
			continue
		var t1 := Time.get_ticks_msec()
		tabs._clicked(String(t.name), t.button)
		var page = screen._pages.get(name)
		_expect("the page %s is built when its tab is chosen" % name, page != null)
		if page == null:
			continue
		_expect("its tab shows it and hides the character's panel", page.visible and not screen.panel.visible and screen.main_screen == name and tabs.current == name)
		var texts := []
		for l in page.panel.find_children("*", "Label", true, false):
			if _on(l, screen) and (l as Label).text.strip_edges() != "" and texts.size() < 14:
				texts.append((l as Label).text.strip_edges().substr(0, 28))
		var buttons := 0
		var seen_buttons := []
		for b in page.panel.find_children("*", "Button", true, false):
			if _on(b, screen):
				buttons += 1
				seen_buttons.append("%s '%s' %s %s" % [b.name, (b as Button).text.substr(0, 24), str((b as Control).global_position.round()), str((b as Control).size.round())])
		print("  %s buttons: %s" % [name, "; ".join(seen_buttons)])
		_expect("no text of the page shows an unfilled slot", texts.all(func(x): return not String(x).contains("{s")))
		print("  %s: dialog %d, panel at %s %s, %d buttons shown, filled in %d ms; texts: %s" % [name, page.dialog_id, str(page.panel.global_position.round()),
			str(page.panel.size), buttons, Time.get_ticks_msec() - t1, " | ".join(texts)])
		if page.tree != null:
			var with_picture := 0
			for n in page.tree.nodes:
				if n.icon != null:
					with_picture += 1
			print("  %s: tree %d nodes (%d with a picture), %d lines, view %s" % [name, page.tree.nodes.size(), with_picture, page.tree.lines.size(), str(page.tree.size)])
			_expect("the tree's view has a size on the page", page.tree.size.x > 100.0 and page.tree.size.y > 100.0)
			# a class's tree has some 250 nodes, one of the activities' trees under twenty
			var least := 5 if page.plan_count() > 0 else 20
			_expect("the tree has its nodes and their pictures", page.tree.nodes.size() > least and with_picture > least and page.tree.lines.size() > least)
	_expect("the character's tab brings the panel back", screen.show_main("Inventory") and screen.panel.visible and tabs.current == "Inventory")
	# the keys of the pages
	for t in tabs.tabs:
		if String(t.key) == "":
			continue
		var parts := String(t.key).split("+")
		var e := InputEventKey.new()
		e.keycode = OS.find_keycode_from_string(parts[parts.size() - 1])
		e.shift_pressed = parts.size() > 1
		e.pressed = true
		_expect("the key %s is the page %s" % [t.key, t.screen], tabs.screen_of_key(e) == String(t.screen))
	screen.close()
	screen.free()


# Whether a control is shown: itself and everything above it up to `top` (the check's screen
# is not in the scene tree while the script starts, so is_visible_in_tree says no for all).
func _on(c: Node, top: Node) -> bool:
	var at := c
	while at != null:
		if at is CanvasItem and not (at as CanvasItem).visible:
			return false
		if at == top:
			return true
		at = at.get_parent()
	return true


var _ui = null
# The screen for a class, without looking at it: its slots' controls, a drag between a slot and
# the bag, a right press, and the numbers following what is worn.
func _screen_rules(s, items, cls: int) -> void:
	if _ui == null:
		_ui = ClassDB.instantiate("SwUi")
		_ui.build_frames(s)
	var inv = InventoryScript.new(s, items, cls, 1)
	inv.fill_starting(1)
	var screen = UiInventoryScript.new()
	root.add_child(screen)
	if not screen.setup(s, _ui, items, inv, {"name": "Sablewood"}):
		_expect("the screen is built", false)
		screen.free()
		return
	screen.open()
	# every slot of the class has a cell on a control that is on, and no two share one
	var hosts := {}
	var off := []
	for slot in inv.slots():
		var c = screen._slot_cells.get(slot)
		if c == null:
			off.append(slot + " (no control)")
			continue
		hosts[c.get_parent()] = true
		var n: Node = c
		while n != null and n != screen:
			if n is Control and not (n as Control).visible:
				off.append("%s (%s is off)" % [slot, n.name])
				break
			n = n.get_parent()
	_expect("each of the %d slots has its own control that is on%s" % [inv.slots().size(), "" if off.is_empty() else ": " + ", ".join(off)],
		off.is_empty() and hosts.size() == inv.slots().size())
	var names := []
	for slot in inv.slots():
		if screen._slot_cells.has(slot):
			names.append("%s=%s" % [slot, screen._slot_cells[slot].get_parent().name])
	print("  controls: %s" % ", ".join(names))
	# a worn thing dragged to a free cell of the bag and back, the shown numbers following
	var worn: Array = inv.equipped.keys()
	if worn.is_empty():
		screen.free()
		return
	# The thing dragged: the weapon the panel's numbers are counted from (inv.weapon()). A class
	# may hold more than one (the barbarian's two axes, the rogue's two daggers and a bow), and
	# with one of them off the next is counted: so the others are laid aside for the drag, and
	# the numbers must then change.
	var slot := String(worn[0])
	var last := ""         # the last weapon worn: what this case took off before
	var hands: Array = []
	for w in worn:
		if (inv.equipped[w].get("base", {}) as Dictionary).has("damage"):
			last = String(w)
			hands.append(last)
			if is_same(inv.equipped[w], inv.weapon()):
				slot = last
	if hands.size() > 1:
		for hand in ([last, slot] if last != slot else [slot]):
			var held := {}
			for w in hands:
				held[w] = String(inv.equipped[w].name)
			var dps_all: float = inv.weapon_dps()
			var thing: Dictionary = inv.take_off(hand)
			var next: Dictionary = inv.weapon()
			print("  several weapons: held %s; %s taken off, counted now: %s; weapon_dps %.4f -> %.4f" % [
				str(held), hand, String(next.get("name", "none")), dps_all, inv.weapon_dps()])
			_expect("%s is worn again" % hand, inv.equip(thing, hand))
	var aside := {}
	for w in hands:
		if w != slot:
			aside[w] = inv.take_off(w)
	var from = screen._slot_cells[slot]
	var tab: int = inv.tab_of(inv.equipped[slot])
	var to = screen._bag_cells[tab][7]
	var shown := func() -> String:
		var out := []
		for k in ["attack", "armor", "strength", "intelligence", "willpower", "dexterity"]:
			var l = screen._sub(k, "val")
			out.append(str(l.text) if l != null else "?")
		return "/".join(out)
	await _idle()
	var before: String = shown.call()
	var dps: float = inv.weapon_dps()
	_expect("%s may be dragged to cell 7 of its tab" % slot, screen._can_put(from, to))
	screen._put(from, to)
	await _idle()
	var bare: String = shown.call()
	_expect("dropped there it is off (numbers %s -> %s)" % [before, bare], not inv.equipped.has(slot) and not inv.cell(tab, 7).is_empty()
		and (is_zero_approx(dps) or bare != before))
	var other := "helm" if slot != "helm" else "boots"
	_expect("it may not be dropped on %s" % other, not screen._can_put(to, screen._slot_cells[other]))
	_expect("it may be dragged back onto %s" % slot, screen._can_put(to, from))
	screen._put(to, from)
	await _idle()
	_expect("worn again, the numbers are as before (%s)" % shown.call(), inv.equipped.has(slot) and inv.cell(tab, 7).is_empty() and shown.call() == before)
	for w in aside:
		_expect("%s, laid aside for the drag, is worn again" % w, inv.equip(aside[w], w))
	# a right press takes it off into the first free cell, another on that cell wears it
	screen._act(from)
	var at := -1
	for i in inv.cells(tab).size():
		if not inv.cell(tab, i).is_empty() and at < 0:
			at = i
	_expect("a right press takes it off (cell %d)" % at, not inv.equipped.has(slot) and at >= 0)
	if at >= 0:
		# dragged from its cell to another cell of the bag, then worn from there
		var far: int = inv.cells(tab).size() - 1
		_expect("it may be dragged from cell %d to cell %d" % [at, far], screen._can_put(screen._bag_cells[tab][at], screen._bag_cells[tab][far]))
		screen._put(screen._bag_cells[tab][at], screen._bag_cells[tab][far])
		_expect("dropped there it lies in cell %d" % far, inv.cell(tab, at).is_empty() and not inv.cell(tab, far).is_empty())
		at = far
		screen._act(screen._bag_cells[tab][at])
		_expect("a right press on the cell wears it", inv.equipped.has(slot))
	# a thing of the bag against the worn one: a second copy of the worn thing, hovered
	if inv.equipped.has(slot):
		var twin: Dictionary = items.roll(int(inv.equipped[slot].get("sno", 0)), 1, 11)
		var free_at := -1
		if not twin.is_empty() and inv.add(twin) == 0:
			for i in inv.cells(tab).size():
				if free_at < 0 and int(inv.cell(tab, i).get("sno", 0)) == int(twin.get("sno", -1)):
					free_at = i
		if free_at >= 0:
			await _idle()
			screen.refresh()
			await _idle()
			screen._show_tip(screen._bag_cells[tab][free_at])
			var heading := ""
			if screen._tip_worn_box.get_child_count() > 0 and screen._tip_worn_box.get_child(0) is RichTextLabel:
				heading = (screen._tip_worn_box.get_child(0) as RichTextLabel).get_parsed_text()
			_expect("hovered in the bag, it is shown against the worn one under \"%s\" (%d + %d lines)" % [heading, screen._tip_box.get_child_count(), screen._tip_worn_box.get_child_count()],
				screen._tip.visible and screen._tip_worn.visible and heading != "")
			screen._show_tip(from)
			_expect("the worn one itself is shown alone", screen._tip.visible and not screen._tip_worn.visible)
		else:
			print("  no room or no copy for the comparison (add left %s)" % str(twin.is_empty()))
	screen.close()
	screen.free()


# Until the game's worker is free and the screen, which waits for it a frame at a time, has caught up.
func _idle() -> void:
	var game = root.get_node_or_null("Game")
	for i in 2:
		await process_frame
		while game != null and game.busy:
			await process_frame


func _expect(what: String, ok: bool) -> void:
	if not ok:
		failed += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


func _rules(inv, items, s) -> void:
	var worn: Array = inv.equipped.keys()
	if worn.is_empty():
		print("  (no starting items: nothing to try)")
		return
	var slot := String(worn[0])
	var it: Dictionary = inv.equipped[slot]
	_expect("take off %s into the bag" % slot, inv.unequip(slot) and not inv.equipped.has(slot) and inv.free_cells(0) == inv.COLUMNS * inv.ROWS - 1)
	_expect("it may be worn in %s again" % slot, inv.can_equip(inv.cell(0, 0), slot))
	_expect("wear it from the bag", inv.equip_from(0, 0) and inv.equipped.has(slot) and inv.free_cells(0) == inv.COLUMNS * inv.ROWS)
	_expect("not in a slot of another kind", inv.why_not(it, "helm" if slot != "helm" else "boots") == "slot")
	# a second copy displaces the first, which goes to the bag
	var twin: Dictionary = items.roll(int(it.sno), 1, 2)
	var fit: Array = inv.slots_for(twin)
	_expect("a second copy is worn (slots it fits: %s)" % str(fit), inv.equip(twin))
	# a weapon of another class is refused
	for other in s.toc_entries(74):
		if int(other.id) == inv.class_sno or items.class_index(int(other.id)) < 0:
			continue
		for st in items.starting_items(int(other.id)):
			var foreign: Dictionary = items.roll(int(st.sno), 1, 1)
			if not (foreign.classes as Array).has(inv.class_sno):
				_expect("%s of %s is refused: %s" % [foreign.name, items.class_name_of(int(other.id)), inv.why_not(foreign, slot)], not inv.can_equip(foreign))
				break
	# stacks: the globals' potion item, 7 at a time
	var potion := 0
	for p in items._global(items.GLOBAL_POTIONS).get("arHealthPotions", []):
		potion = items._ref(p.get("snoPotionItem"))
	var pi: Dictionary = items.roll(potion, 1, 1)
	if not pi.is_empty():
		var tab: int = inv.tab_of(pi)
		var left: int = inv.add(pi, 7)
		var held := 0
		var used_cells := 0
		for c in inv.cells(tab):
			if not (c as Dictionary).is_empty():
				held += int(c.get("count", 1))
				used_cells += 1
		_expect("7 of %s (stack %d) on tab %d: %d held in %d cells, %d left out" % [pi.name, int(pi.stack), tab, held, used_cells, left], held + left == 7)
		inv.sort_tab(tab)
	inv.add_currency(inv.CURRENCY_GOLD, 1234)
	_expect("gold 1234, spend 234", inv.spend(inv.CURRENCY_GOLD, 234) and inv.gold() == 1000 and not inv.spend(inv.CURRENCY_GOLD, 5000))
	_expect("a healing charge used and given back", inv.use_potion() and inv.add_potions(3) == 1 and inv.potions == inv.potions_max)
	if inv.free_cells(0) < inv.COLUMNS * inv.ROWS:
		var at := -1
		for i in inv.cells(0).size():
			if not inv.cell(0, i).is_empty():
				at = i
		_expect("move cell %d of the gear tab to the last cell" % at, at == inv.cells(0).size() - 1 or inv.move(0, at, inv.cells(0).size() - 1))
	_save(inv, items)


# The bag's part of a save (inventory.gd to_save / from_save; opisy/zapis_gry.md p. 2.3 and 5):
# through the text a file holds and back into a new inventory.
func _save(inv, items) -> void:
	var text := func(v) -> String: return JSON.stringify(v, "", true, true)
	var part: Dictionary = inv.to_save()
	var saved: String = text.call(part)
	_expect("the bag saved twice is the same text (%d worn, %d cells, purse %s, %d bytes)" % [(part.worn as Dictionary).size(), (part.cells as Array).size(), str(part.get("purse")), saved.length()],
		text.call(inv.to_save()) == saved)
	var inv2 = InventoryScript.new(inv.storage, items, inv.class_sno, 1)
	inv2.from_save(JSON.parse_string(saved))
	_expect("saved, read into a new bag and saved again it is the same text", text.call(inv2.to_save()) == saved)
	var alike := true
	for slot in inv.slots():
		if inv.equipped.has(slot) != inv2.equipped.has(slot) or (inv.equipped.has(slot) and items.tooltip_text(inv.equipped[slot]) != items.tooltip_text(inv2.equipped[slot])):
			alike = false
	for tab in InventoryScript.TABS:
		for i in inv.cells(tab).size():
			var a: Dictionary = inv.cell(tab, i)
			var b: Dictionary = inv2.cell(tab, i)
			if a.is_empty() != b.is_empty() or (not a.is_empty() and (items.tooltip_text(a) != items.tooltip_text(b) or int(a.get("count", 1)) != int(b.get("count", 1)))):
				alike = false
	_expect("every worn thing and every cell is the same thing, with its count", alike)
	_expect("gold %d, charges %d of %d, level %d come back" % [inv2.gold(), inv2.potions, inv2.potions_max, inv2.level],
		inv2.gold() == inv.gold() and inv2.potions == inv.potions and inv2.potions_max == inv.potions_max and inv2.level == inv.level)
	_expect("weapon damage and armour the same", is_equal_approx(inv2.weapon_damage().x, inv.weapon_damage().x) and inv2.armor() == inv.armor())
	# a part with nothing in it, and one with things that have no place
	var inv3 = InventoryScript.new(inv.storage, items, inv.class_sno, 3)
	inv3.fill_starting(1)
	inv3.add_currency(inv3.CURRENCY_GOLD, 9)
	inv3.from_save({})
	_expect("an empty part: nothing worn, an empty bag, no gold, the charges full, the level kept", inv3.equipped.is_empty() and inv3.gold() == 0 and inv3.potions == inv3.potions_max
		and inv3.free_cells(0) == inv3.COLUMNS * inv3.ROWS and inv3.level == 3)
	if not (part.worn as Dictionary).is_empty():
		var odd: Dictionary = JSON.parse_string(saved)
		var thing: Dictionary = (odd.worn as Dictionary).values()[0]
		odd.worn["no_such_slot"] = thing.duplicate(true)
		odd.cells.append({"tab": 0, "cell": -5, "item": thing.duplicate(true)})
		odd.cells.append({"tab": 0, "cell": 0, "item": {"item": 1, "seed": 1}})
		odd["new_field"] = [1, 2]
		var inv4 = InventoryScript.new(inv.storage, items, inv.class_sno, 1)
		inv4.from_save(odd)
		_expect("a thing with no slot or cell of its own goes to a free cell, a thing the game lacks is left out, an unknown field is passed over",
			inv4.equipped.size() == inv.equipped.size() and inv4.free_cells(0) == inv.free_cells(0) - 2)
	# the purse: the account's keeper of the currencies
	var inv5 = InventoryScript.new(inv.storage, items, inv.class_sno, 1)
	var coins: Dictionary = inv.purse().to_save()
	_expect("with a purse keeper the bag's part has no currencies, the keeper has them (%s)" % str(coins), not inv.to_save().has("purse") and int(coins.get("0", -1)) == inv.gold())
	var told := [0]
	inv5.currency_changed.connect(func(_currency, _amount): told[0] += 1)
	inv5.purse().from_save(JSON.parse_string(text.call(coins)))
	_expect("the purse read into a new bag: the same gold, the same text, the panel told", inv5.gold() == inv.gold() and text.call(inv5.purse().to_save()) == text.call(coins) and told[0] > 0)


func _dump(n: Node, depth: int, f: FileAccess) -> void:
	var c := n as Control
	f.store_line("%s%s [%s] %s %s%s" % ["  ".repeat(depth), n.name, n.get_class(),
		(str(c.position.round()) + str(c.size.round())) if c else "", "" if (c == null or c.visible) else "HIDDEN",
		(" '" + str(n.get("text")).left(30) + "'") if n.get("text") else ""])
	for ch in n.get_children():
		_dump(ch, depth + 1, f)
