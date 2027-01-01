# The craftsmen's tabs whose works are crafting.gd's, drawn from the game's own templates by
# ui_dialog.gd: tempering (TemperItems_Template of the dialog 1820307), masterworking
# (MasterworkItems_Template of 1857933) and the cube (Template_Cube of 344673). Which template a
# tab has is told by its record (CrafterTabDefinition.hPanelTemplate); ui_vendor.gd keeps the
# thing chosen, the window and the payment.
#
# Read from the records:
#   tempering     the categories are the rows of the balance table TemperedItemLabelGroups
#                 (temperingData.gbidItemLabelGroup): hIcon, and the name in the list 1841404
#                 under "<szName>_Name"; a category is an AffixSlot_Template in AffixSlot_Container;
#                 its recipes stand in Template_COP_Tempering_Panel of 1856315, each a
#                 Template_TemperingRecipeEntry
#   masterworking the range of a raise and the cap: GlobalData.tMasterworkData
#   the cube      a recipe's picture hHoradricCubeRecipeIcon, its words (Name, Description), and the
#                 bundle it is in (arBundledRecipes) as the heading over it
# HYPOTHESIS, by the labels' names: which of the texts of the lists Crafting (270735) and
# HoradricCube (2317129) stands where and when. The records do not say; the templates name only the
# first text of each control.
# The cube's effects are played as storyboards without their particles (ui_storyboard.gd).
extends RefCounted

const UiDialog := preload("res://viewer/ui_dialog.gd")
const Rules := preload("res://viewer/rules.gd")
const GameText := preload("res://viewer/game_text.gd")
const Storyboards := preload("res://viewer/ui_storyboard.gd")
const CRAFT_TEXTS := 270735
const CUBE_TEXTS := 2317129
const GROUP_TEXTS := 1841404               # ItemLabelGroups: "Offensive_Name" ...
const ROWS_A_FRAME := 2                    # a row of a list takes some 15 ms to make: no more in one frame
const TEMPER_PARTS := 1856315              # the dialog with the recipes' panel and their rows

var v                                      # ui_vendor.gd
var d: UiDialog
var kind := ""
var root: Control = null                   # the tab's template
var works: Array = []                      # crafting.works of the thing
var chosen := 0                            # the recipe chosen (its record)
var group := ""                            # the tempering category chosen
var sheet: Control = null                  # the recipes' panel over the tab
var player = null
var _thing := {}
var _icons := {}                           # a slot's control -> the picture in it
var _area := Vector2.ZERO
var _lines_of := {}                        # [recipe, the thing's type, its power] -> the lines it may give
var _closed := {}                          # the cube's headings that are shut


func _init(vendor, p_kind: String) -> void:
	v = vendor
	kind = p_kind


## Builds the tab in `panel`, `size` large; false when its template cannot be made.
func make(panel: Control, size: Vector2, uid: int, template: String) -> bool:
	d = UiDialog.new(v.storage, v.dlg.ui)
	d.linked = true
	d.templates_by_hash = true
	d.dialog = d._dialog_of(uid)
	d.dialog_id = uid
	root = d.instance_template(template)
	if root == null:
		return false
	root.visible = true                        # MasterworkItems_Template is made off (bActive 0): the tab turns it on
	_area = size
	panel.add_child(root)
	player = Storyboards.new(d, v.storage)
	panel.add_child(player)
	match kind:
		"temper":
			_slot("Item_BG")
			_press("ResetTempering_Button", func(): _do(_work_of("temper_reset")))
		"masterwork":
			_slot("MasterworkItem_BG")
		"cube":
			_press("Cube_Btn_ClearCube", func(): _empty())
			_press("Cube_Btn_Transmute", func(): _do(_work()))
			_press("Cube_Btn_RecipePanel", func(): _shut() if sheet != null else _open_recipes())
	_lay()
	return true


func close() -> void:
	_shut()
	root = null


# ---- small helpers ----

func _c(name: String, from: Control = null) -> Control:
	var at := from if from != null else root
	return at.find_child(name, true, false) as Control if at != null else null


func _show(name: String, on: bool, from: Control = null) -> void:
	var c := _c(name, from)
	if c != null:
		c.visible = on


func _raw(label: String, values := {}, list := CRAFT_TEXTS) -> String:
	var t := String(v.storage.text(list, label)).replace("\r", "")
	for k in values:
		t = t.replace("{%s}" % k, str(values[k]))
	return t


func _say(name: String, markup: String, from: Control = null) -> void:
	var l := _c(name, from) as Label
	if l != null:
		l.visible = markup != ""
		d.rich_text(l, markup)


# The picture of a control, in place of the one its template names.
func _face(c: Control, handle: int) -> void:
	if c == null:
		return
	var pic: TextureRect = null
	for k in c.get_children():
		if k is TextureRect and k.has_meta("ui_piece"):
			pic = k
	if pic == null:
		pic = TextureRect.new()
		pic.set_meta("ui_piece", true)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(pic)
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = d.image(handle) if handle != 0 else null


func _press(name: String, what: Callable, from: Control = null) -> void:
	var b := _c(name, from) as Button
	if b != null:
		b.pressed.connect(what)


func _lay() -> void:
	if root != null and is_instance_valid(root):
		d._place(root, {}, _area)


# The slot of the thing: its picture, its tip, and a click that takes it out (the rule
# "vendors.slot_click_empties", as the other tabs' slots).
func _slot(name: String) -> void:
	var box := _c(name)
	if box == null:
		return
	var pic := TextureRect.new()
	pic.set_meta("ui_piece", true)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(pic)
	_icons[name] = pic
	v._slot_tips(pic, func(): return _thing)
	pic.gui_input.connect(func(e: InputEvent):
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and Rules.flag("vendors.slot_click_empties", true):
			_empty())


func _empty() -> void:
	v._work_on = {}
	_again()


func _again() -> void:
	v._tip.visible = false
	v._refresh_money()
	v._fill_things()
	v._layout()


func _work() -> Dictionary:
	for w in works:
		if int(w.recipe.sno) == chosen:
			return w
	return {}


func _work_of(k: String) -> Dictionary:
	for w in works:
		if String(w.kind) == k:
			return w
	return {}


func _do(w: Dictionary) -> void:
	if w.is_empty() or String(w.why) != "":
		return
	var was := String(_thing.get("name", ""))
	var res = v._do_work(w)
	_again()
	if kind == "cube":
		if res is Dictionary and not res.has("error"):
			_summary(was, res.thing)
			_play("Cube_VFX_SuccessAnim")
		else:
			_play("Cube_VFX_FailureAnim")


# A storyboard of the template; what it moved goes back to its rest when it ends.
func _play(name: String) -> void:
	for e in d.storyboards:
		if String(e.name) == name and is_instance_valid(e.control) and player.play(int(e.sno), (e.control as Control).get_parent()):
			var dur := float(player.running[-1].dur)
			var now = player
			await v.get_tree().create_timer(dur + 0.1).timeout
			if is_instance_valid(now) and now.running.is_empty():
				now.restore()
			return


## Writes the tab for the thing chosen in the window.
func fill() -> void:
	if root == null or not is_instance_valid(root):
		return
	if not is_same(_thing, v._work_on):
		chosen = 0
		group = ""
		_shut()
	_thing = v._work_on
	works = v.vendors.crafting.works(v._service, v.inventory, _thing) if not _thing.is_empty() else []
	_write()


# The tab written anew with the works as they were listed: a choice changes none of them.
func _write() -> void:
	for n in _icons:
		var pic: TextureRect = _icons[n]
		pic.texture = v._icon(_thing) if not _thing.is_empty() else null
		pic.size = (pic.get_parent() as Control).size - Vector2(20, 20)     # 10 a side, as the other tabs' slots
		pic.position = Vector2(10, 10)
	match kind:
		"temper": _fill_temper()
		"masterwork": _fill_masterwork()
		"cube": _fill_cube()
	_lay()


# ---- tempering ----

func _group_of(recipe_sno: int) -> Dictionary:
	return v.items._formula_row((v.items._record(recipe_sno).get("temperingData", {}) as Dictionary).get("gbidItemLabelGroup"))


func _group_name(g: String) -> String:
	return _raw(g + "_Name", {}, GROUP_TEXTS)


func _fill_temper() -> void:
	var on := not _thing.is_empty()
	var lim: Dictionary = v.items.temper_limits(_thing) if on else {"affixes": 0, "uses": 0}
	var left := maxi(0, int(lim.uses) - int(_thing.get("temper_count", 0)))
	var held := (_thing.get("affixes", []) as Array).filter(func(e): return String(e.get("kind", "")) == "tempered").size()
	var w := _work()
	_show("Item_Text", not on)
	var info := _raw("TemperItemInfo_SelectItem")
	if on:
		info = _raw("TemperItemInfo_SelectCategory", {"s1": held, "s2": int(lim.affixes)})
		if left <= 0:
			info = _raw("TemperingComplete")
		elif not w.is_empty():
			info = _raw("TemperItemInfo_TemperReady", {"s1": w.name, "s2": held, "s3": int(lim.affixes)})
	_say("Instruction_ItemTemperInfo", info)
	_say("Instruction_ItemTemperCount", "" if not on else _raw("TemperRerollsRemaining" if int(_thing.get("temper_count", 0)) > 0 else "TemperItemCount", {"s1": left}))
	_show("Conditional_Warning_Text", not w.is_empty() and held >= int(lim.affixes))
	_show("Conditional_Warning_Text2", not w.is_empty() and held < int(lim.affixes))
	var reset := _work_of("temper_reset")
	_show("ResetTemperingContainer", not reset.is_empty())
	var rb := _c("ResetTempering_Button") as Button
	if rb != null:
		rb.disabled = reset.is_empty() or String(reset.why) != ""
	# the categories this thing has recipes of, in the table's order
	var box := _c("AffixSlot_Container")
	var groups := {}
	for x in works:
		if String(x.kind) == "temper":
			var row := _group_of(int(x.recipe.sno))
			var n := String((row.get("tHeader", {}) as Dictionary).get("szName", ""))
			if not groups.has(n):
				groups[n] = {"icon": int(row.get("hIcon", 0)), "at": _group_place(n)}
	var names: Array = groups.keys()
	names.sort_custom(func(a, b): return groups[a].at < groups[b].at)
	if box.get_meta("names", []) != names:
		box.set_meta("names", names)
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		for n in names:
			var s: Control = d.instance_template("AffixSlot_Template", "AffixSlot_" + String(n))
			box.add_child(s)
			_face(_c("Category_Icon", s), int(groups[n].icon))
			_say("AffixSlot_Text", _group_name(n), s)
			_press("AffixSlot_RadioButton", func(): _open_group(n), s)
	for n in names:
		var s: Control = box.get_node("AffixSlot_" + String(n))
		_show("AffixSlot_Selected_Overlay", n == group, s)
		_show("Icon_Plus_Corner", held < int(lim.affixes), s)
		_show("Icon_Reroll_Corner", held >= int(lim.affixes), s)
		var b := _c("AffixSlot_RadioButton", s) as Button
		if b != null:
			b.set_pressed_no_signal(n == group)
	var recipe: Dictionary = w.recipe if not w.is_empty() else {}
	v._pay_write(recipe, _thing if not w.is_empty() else {}, not w.is_empty(), "CostGeneric", "TemperItemCost")


# The place of a category in its table, as the recipes name them.
func _group_place(name: String) -> int:
	return ["Weapons", "Offensive", "Defensive", "Utility", "Mobility", "Resource"].find(name)


func _open_group(n: String) -> void:
	group = n
	_shut()
	sheet = _veil()
	var panel: Control = d.instance_template("Template_COP_Tempering_Panel", "", TEMPER_PARTS)
	if panel == null:
		_shut()
		return
	sheet.add_child(panel)
	_say("HeaderText", _group_name(n), panel)
	d._place(panel, {}, sheet.size)
	var shut := _c("CloseBtn", panel) as Button
	if shut != null:
		shut.pressed.connect(_shut)
	var stack := _c("CategoryStack", panel)
	var hold := _scroll(_c("Category_Button_Container", panel), stack)
	if hold == null:
		_shut()
		return
	_write()
	var mine := sheet
	var made := 0
	for w in works:
		if String(w.kind) != "temper" or String((_group_of(int(w.recipe.sno)).get("tHeader", {}) as Dictionary).get("szName", "")) != n:
			continue
		stack.add_child(_recipe_row(w, hold.get_parent().size.x))
		made += 1
		if made % ROWS_A_FRAME == 0:
			_settle_scroll(hold, stack)
			await v.get_tree().process_frame
			if not is_same(mine, sheet) or not is_instance_valid(hold):
				return                                   # shut, or another category opened
	_settle_scroll(hold, stack)


# A recipe: its name and under it the lines it may give (HYPOTHESIS: RecipeInfo_Text is theirs);
# the row grows by them.
func _recipe_row(w: Dictionary, wide: float) -> Control:
	var r: Control = d.instance_template("Template_TemperingRecipeEntry", "Recipe_%d" % int(w.recipe.sno), TEMPER_PARTS)
	_say("RecipeName_Text", String(w.name), r)
	_face(_c("Recipe_Icon", r), int(_group_of(int(w.recipe.sno)).get("hIcon", 0)))
	var key := [int(w.recipe.sno), int(_thing.get("type", 0)), int(_thing.get("power", 0))]
	if not _lines_of.has(key):
		_lines_of[key] = v.items.temper_lines(_thing, int(w.recipe.sno))
	var lines: Array = _lines_of[key]
	_say("RecipeInfo_Text", "\n".join(lines), r)
	var info := _c("RecipeInfo_Text", r) as Label
	var text_w := wide - 130.0
	var high := 0.0
	if info != null:
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		high = d.label_size(info, text_w).y
		_num(info, "nHeight", high)
		_num(info, "nWidth", text_w)
	_num(_c("RecipeName_Text", r), "nHeight", 32.0)
	_num(_c("RecipeNameValue_Container_Stack", r), "nWidth", text_w)
	_num(_c("RecipeNameValue_Container_Stack", r), "nHeight", 50.0 + high)
	_num(r, "nWidth", wide)
	_num(r, "nHeight", maxf(67.0, 56.0 + high))
	var b := _c("Recipe_RadioButton", r) as Button
	if b != null:
		_num(b, "nHeight", maxf(67.0, 56.0 + high))
		b.set_pressed_no_signal(int(w.recipe.sno) == chosen)
		b.pressed.connect(func(): _choose(int(w.recipe.sno)))
	return r


func _choose(recipe_sno: int) -> void:
	chosen = recipe_sno
	if kind == "temper":
		_shut()
	_write()


# ---- masterworking ----

func _fill_masterwork() -> void:
	var on := not _thing.is_empty()
	var m: Dictionary = v.items._content.get("tMasterworkData", {})
	var at := int(_thing.get("item_refinement", 0))
	var cap := int(m.get("nRefinementCap", 0))
	var w: Dictionary = works[0] if not works.is_empty() else {}
	chosen = int(w.recipe.sno) if not w.is_empty() else 0
	_show("MasterworkItem_Text", not on)
	_say("Masterwork_Info_Text", "" if on else _raw("Masterwork_Quality"))
	_show("Masterwork_Insert_Stack", on)
	_show("Success_Chance_Label", false)                    # a refinement never fails: the records have no chance
	if on:
		_show("NextRank_Text", at < cap)
		_say("Rank_Text", _raw("Masterwork_QualityCounter_Progress" if at < cap else "Masterwork_QualityCounter_Final", {"s1": at, "s2": cap}))
		var info := _raw("Masterwork_QualityMax")
		match String(w.get("kind", "")):
			"refine":
				var span: Array = m.get("tRefinementRange", [1, 1])
				info = _raw("Masterwork_QualityRange", {"s1": int(span[0]), "s2": int(span[-1]), "s3": ""})
			"perfect": info = _raw("Masterwork_New")
			"recapstone":
				var i: int = v.vendors.crafting._capstone(_thing)
				var line: Dictionary = _thing.affixes[i]
				info = _raw("Masterwork_Current") + "\n" + String(line.get("markup", line.get("text", "")))
		_say("NextRank_Info_Text", info)
		_say("QualityInfo_Text", _raw("Masterwork_Reroll" if String(w.get("kind", "")) == "recapstone" else "Masterwork_QualityInfo"))
		# the plates have a width and their texts none: the texts wrap inside them
		for n in ["Rank_Text", "NextRank_Info_Text"]:
			var l := _c(n) as Label
			if l != null:
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				_num(l, "nWidth", d._num((l.get_parent() as Control).get_meta("ui_style"), "nWidth", 290.0) - 20.0)
	v._pay_write(w.recipe if not w.is_empty() else {}, _thing if not w.is_empty() else {}, not w.is_empty(), "CostGeneric", "EmpowerItem_Cost")


# ---- the cube ----

func _fill_cube() -> void:
	var w := _work()
	var on := not _thing.is_empty()
	_show("Cube_Text_Intitial_Prompt", w.is_empty())
	_show("Cube_PromptText_RecipeDetails", not w.is_empty())
	_show("Cube_Summary", false)
	if not w.is_empty():
		_say("Cube_Text_RecipeName", String(w.name))
		_say("Cube_Text_RecipeDetails", _details(int(w.recipe.sno)))
	# what lies in the cube: the thing, the other things the recipe takes, then the materials
	var in_it: Array = []
	if on:
		in_it.append({"thing": _thing})
	if not w.is_empty():
		var taken = v.vendors.crafting._spent(w.recipe, String(w.kind), _thing, v.inventory)
		if taken is Array:
			for t in taken:
				var other: Dictionary = v.inventory.cell(int(t[0]), int(t[1]))
				if not is_same(other, _thing):
					in_it.append({"thing": other, "count": int(t[2])})
		for n in v.vendors.needs(w.recipe, v.inventory, int(_thing.get("power", 0)), _thing):
			if int(n.item) > 0:
				in_it.append({"material": int(n.item), "count": int(n.need), "short": int(n.have) < int(n.need)})
	for i in 12:
		_fill_grid(_c("GridSlot_%02d" % i), in_it[i] if i < in_it.size() else {})
	var clear := _c("Cube_Btn_ClearCube") as Button
	if clear != null:
		clear.disabled = not on
	var go := _c("Cube_Btn_Transmute") as Button
	if go != null:
		go.disabled = w.is_empty() or String(w.why) != ""
	var word := ""
	if not w.is_empty():
		word = _raw("Purchase_MaterialsMissing" if String(w.why) != "" else "Purchase_MaterialsAvailable")
		var cost: int = v.vendors.recipe_cost(w.recipe, int(_thing.get("power", 0)))
		if cost > 0:
			word += "\n%s %s" % [_raw("CostGeneric"), v._number(cost)]
	_say("Cube_Text_Intitial_SecondaryPrompt", word)
	if sheet != null:
		_mark_recipes()


func _fill_grid(s: Control, e: Dictionary) -> void:
	if s == null:
		return
	var pic: TextureRect = s.get_meta("pic") if s.has_meta("pic") else null
	if pic == null:
		pic = TextureRect.new()
		pic.set_meta("ui_piece", true)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		s.add_child(pic)
		s.set_meta("pic", pic)
		v._slot_tips(pic, func(): return s.get_meta("holds", {}))
		pic.gui_input.connect(func(ev: InputEvent):
			var mb := ev as InputEventMouseButton
			if mb != null and mb.pressed and is_same(s.get_meta("holds", {}), _thing) and not _thing.is_empty():
				_empty())
	s.set_meta("holds", e.get("thing", {"sno": e.material} if e.has("material") else {}))
	pic.texture = v._icon(e.thing if e.has("thing") else {"sno": e.material}) if not e.is_empty() else null
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE if e.is_empty() else Control.MOUSE_FILTER_PASS
	_show("NonItem", int(e.get("count", 1)) > 1, s)
	_show("Rarity Color", false, s)
	_show("Material", false, s)
	_say("Quantity", str(int(e.get("count", 1))), s)
	var q := _c("Quantity", s)
	if q != null:
		q.modulate = v.LACK_COLOR if bool(e.get("short", false)) else Color.WHITE
	s.move_child(pic, 0)


# A recipe's own description, else its bundle's.
func _details(recipe_sno: int) -> String:
	var up: Dictionary = v.vendors.crafting._bundles(int(v._service.crafter))
	var at := recipe_sno
	for hop in 8:
		var t := String(v.storage.text(at, "Description")).replace("\r", "").strip_edges()
		if t != "" or not up.has(at):
			return t
		at = int(up[at].sno)
	return ""


# The heading a recipe stands under: the outermost bundle it is in that has a name.
func _heading(recipe_sno: int) -> Array:
	var up: Dictionary = v.vendors.crafting._bundles(int(v._service.crafter))
	var out := [0, _raw("HoradricCube_Recipe_Header", {}, CUBE_TEXTS)]
	var at := recipe_sno
	for hop in 8:
		if not up.has(at):
			break
		at = int(up[at].sno)
		var t := GameText.plain(String(v.storage.text(at, "Name")))
		if t != "":
			out = [at, t]
	return out


# The list of recipes: with a thing in the cube what may be done to it, else everything the cube
# knows, which cannot be chosen yet (OURS: here the thing comes first).
# Where it stands: FlyoutAnchor of Crafting_All, at the window's right edge. OURS: inside the
# window, at that edge.
func _open_recipes() -> void:
	_shut()
	var S = v._stash
	sheet = Control.new()
	sheet.name = "Recipes"
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	var wide: float = S._num(S._s(d.dialog_id, "Template_Cube_RecipesFlyOutModal"), "nWidth", 380.0)
	var content: Rect2 = v._at.content
	sheet.position = Vector2(content.end.x - wide, content.position.y)
	sheet.size = Vector2(wide, content.size.y)
	v._panel.add_child(sheet)
	var modal: Control = d.instance_template("Template_Cube_RecipesFlyOutModal")
	if modal == null:
		_shut()
		return
	sheet.add_child(modal)
	d._place(modal, {}, sheet.size)
	var stack := _c("CubeRecipes_Stack", modal)
	var hold := _scroll(_c("CubeRecipes_Scrollbox", modal), stack)
	if hold == null:
		_shut()
		return
	var list: Array = works.map(func(w): return [w.recipe, String(w.name)])
	if _thing.is_empty():
		for r in v.vendors._crafter_recipes(int(v._service.crafter)):
			var n: String = v.vendors.crafting._cube_name(int(v._service.crafter), r)
			if n != "" and (r.get("bundle", []) as Array).is_empty():
				list.append([r, n])
	var heads := {}
	var mine := sheet
	var made := 0
	for e in list:
		var h := _heading(int(e[0].sno))
		if not heads.has(h[0]):
			var head: Control = d.instance_template("Template_Cube_RecipeTypeHeader", "Head_%d" % int(h[0]))
			stack.add_child(head)
			var box := _c("RecipeTypeHeader_StackPanel", head)
			heads[h[0]] = box
			var tick := _c("RecipeTypeHeader_Checkbox", head) as Button
			box.visible = not _closed.has(h[0])
			if tick != null:
				tick.text = String(h[1])
				tick.set_pressed_no_signal(box.visible)
				tick.toggled.connect(func(down: bool):
					box.visible = down
					if down:
						_closed.erase(h[0])
					else:
						_closed[h[0]] = true
					_settle_scroll(hold, stack))
		var row := d.instance_template("Template_CubeRecipe_Row", "Row_%d" % int(e[0].sno)) as Button
		if row == null:
			continue
		row.text = String(e[1])
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.set_meta("recipe", int(e[0].sno))
		_face(_c("CubeRecipe_Icon", row), int(v.items._record(int(e[0].sno)).get("hHoradricCubeRecipeIcon", 0)))
		row.pressed.connect(func(): _choose(int(e[0].sno)))
		(heads[h[0]] as Control).add_child(row)
		_mark_recipes([row])
		made += 1
		if made % (4 * ROWS_A_FRAME) == 0:
			_settle_scroll(hold, stack)
			await v.get_tree().process_frame
			if not is_same(mine, sheet) or not is_instance_valid(hold):
				return
	_settle_scroll(hold, stack)


func _mark_recipes(rows := []) -> void:
	var why := {}
	for w in works:
		why[int(w.recipe.sno)] = String(w.why)
	for row in (rows if not rows.is_empty() else sheet.find_children("Row_*", "Button", true, false)):
		var sno := int(row.get_meta("recipe", 0))
		(row as Button).disabled = not why.has(sno)
		(row as Button).set_pressed_no_signal(sno == chosen)
		(row as Control).modulate.a = 1.0 if why.get(sno, "no") == "" else Rules.num("vendors.cube_short_alpha", 0.6)


# What came of it (Template_Summary), for the rule's seconds or until the next choice.
func _summary(was: String, made: Dictionary) -> void:
	var place := _c("Cube_Summary")
	if place == null:
		return
	for c in place.get_children():
		if c.has_meta("ui_style"):
			place.remove_child(c)
			c.queue_free()
	var s: Control = d.instance_template("Template_Summary")
	if s == null:
		return
	place.add_child(s)
	_say("Summary_Result", _raw("HoradricCube_Summary_Result", {"s1": was, "s2": String(made.get("name", ""))}, CUBE_TEXTS), s)
	_say("Summary_Unmodifiable", _raw("UnmodifiableWarning", {}, CUBE_TEXTS) if v.vendors.crafting.is_fixed(made) else "", s)
	place.visible = true
	_lay()
	_play("Cube_Summary_Anim")
	await v.get_tree().create_timer(Rules.num("vendors.cube_summary_seconds", 4.0)).timeout
	if is_instance_valid(s) and is_instance_valid(place):
		place.visible = false


# ---- a panel over the tab ----

func _shut() -> void:
	if sheet != null and is_instance_valid(sheet):
		sheet.get_parent().remove_child(sheet)
		sheet.queue_free()
	sheet = null


func _veil() -> Control:
	var c := Control.new()
	c.name = "Recipes"
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.size = v._panel.size
	v._panel.add_child(c)
	c.gui_input.connect(func(e: InputEvent):
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_shut())
	return c


# A ScrollBox's place taken by a scroll container with `stack` in it; what holds the stack.
func _scroll(box: Control, stack: Control) -> Control:
	if box == null or stack == null:
		return null
	var sc := ScrollContainer.new()
	sc.set_meta("ui_piece", true)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(sc)
	# no higher than what holds it: the cube's CubeRecipes_Scrollbox has nBottom -649 and stands in a
	# stack 845 high (HYPOTHESIS: the stack cuts it)
	sc.size = Vector2(box.size.x, minf(box.size.y, (box.get_parent() as Control).size.y - box.position.y))
	var hold := Control.new()
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sc.add_child(hold)
	stack.get_parent().remove_child(stack)
	hold.add_child(stack)
	sc.set_meta("bar", v._dress_scroll(sc, box.get_meta("ui_style").get("num", {})))
	return hold


func _settle_scroll(hold: Control, stack: Control) -> void:
	var sc := hold.get_parent() as ScrollContainer
	var wide: float = sc.size.x - maxf(12.0, float(sc.get_meta("bar", 0.0)))
	var high: float = d._content_size(stack, stack.get_meta("ui_style"), Vector2(wide, 0)).y
	d._place(stack, {}, Vector2(wide, high))
	hold.custom_minimum_size = Vector2(wide, stack.position.y + maxf(high, stack.size.y))


# A number of one control's own style, changed before it is laid out.
func _num(c: Control, field: String, value: float) -> void:
	if c == null:
		return
	var s: Dictionary = (c.get_meta("ui_style") as Dictionary).duplicate()
	s["num"] = (s.num as Dictionary).duplicate()
	s.num[field] = value
	c.set_meta("ui_style", s)
