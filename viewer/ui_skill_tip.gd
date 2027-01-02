# The tooltip of a skill: over a node of the skill tree and over a picture on the bar.
#
# From the game: the dialog ToolTip (4046), its template "skills" with its own fields: skills_name, skill_rank and
#   skill_rank_items (SkillsUI RankLabel, RankLabelBonus, RankGainItem), skill_icon, stats (the description),
#   rank_nextHeader and rank_nextDescDifference (UIToolTips SkillRank_Next), not_learned, level_required, skill_requirement (UIToolTips RequiresItemType with the weapons
#   the power's snoSkillRequirement asks).
# The words and numbers: skill_text.gd.
# OURS: its place (left of the window the tree is in, as a thing's tooltip; over the bar; never on the bar), the wait
#   before it shows, and that the bar's pictures have one too.
# It listens to nobody: each frame it asks what the mouse is on. A tree's node is a control with the meta "node" whose
# parent has `nodes` (ui_panel_page.gd TreeView); the bar's pictures are hud.gd's _skill_icons.
extends Control

const Stats = preload("res://viewer/stats.gd")
const SkillText = preload("res://viewer/skill_text.gd")
const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const DIALOG := 4046
const TEMPLATE := "skills"
const SKILLS_UI := 4276
const TOOLTIPS := 4280
const SHOWN := ["skills_name", "skill_rank", "skill_rank_items", "stats", "rank_nextHeader", "rank_nextDescDifference", "not_learned", "level_required", "locked_warning", "skill_requirement"]
# what a skill of ours has nothing for
const LEFT_OUT := ["type_name", "skill_tags", "statsheader", "skill_rank_info", "skill_modifiers_stack", "corestat", "enchant", "exclusive_choice_warning",
	"no_cost_warning", "warlock_stack", "rank_nextDescMod", "properties", "cannot_learn", "reqs", "bonuses", "arsenal_binding",
	"necro_mechanic1", "necro_mechanic2", "ScrollUp", "ScrollDown", "InstructionStack", "skill_label_category", "keyword_stack"]

var play = null                # the play scene (prologue.gd): its view, hud, skills and ui
var view:                      # scenes.gd: its hero and combat
	get: return play.view if play != null and is_instance_valid(play.view) else null
var hud:
	get: return play.hud if play != null and is_instance_valid(play.hud) else null
var skills:                    # skills.gd
	get: return play.skills if play != null else null
var ui:
	get: return hud.ui if hud != null else null
var kit = null
var tip: Control = null
var _words := {}               # label -> the game's text
var _read := {}                # what was asked -> skill_text.gd read()
var _pictures := {}
var _run := false
var _on := []                  # what the mouse is on: [power, upgrade, node id]
var _since := 0.0
var _shown := []


func setup(p_play) -> void:
	play = p_play
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# [what, its rectangle, the control, what the page says of it]; [] when the mouse is on no skill.
var _mouse := Vector2(-1, -1)      # where the last event had it
func _input(e: InputEvent) -> void:
	if e is InputEventMouse:
		_mouse = (e as InputEventMouse).position


var held := []       # for the checks: shown as if the mouse were there
func _under() -> Array:
	if not held.is_empty():
		return held
	var over := get_viewport().gui_get_hovered_control()
	if over != null and over.has_meta("node") and over.get_parent() != null and "nodes" in over.get_parent():
		var n: Dictionary = over.get_parent().nodes[int(over.get_meta("node"))]
		var node: Dictionary = skills.node(int(n.get("id", 0))) if skills != null else {}
		var r: Dictionary = node.get("reward", {})
		if int(r.get("power", 0)) <= 0:
			return []
		if over.tooltip_text != "":      # the engine's own tooltip (a name, and why a click did nothing) gives way to this one
			over.set_meta("said", over.tooltip_text.get_slice("\n", 1) if over.tooltip_text.contains("\n") else "")
			over.tooltip_text = ""
		return [[int(r.power), int(r.mod) if int(r.type) == 1 else 0, int(n.id)], over.get_global_rect(), over, String(over.get_meta("said", ""))]
	if over != null and over.has_meta("boon"):      # (ui_boons.gd)
		return [[int(over.get_meta("boon")), 0, 0], over.get_global_rect(), over, ""]
	if hud != null and (over == null or over is SubViewportContainer or over == hud or hud.is_ancestor_of(over)) and view != null and view.get("hero") != null and hud.is_visible_in_tree():
		var at := _mouse if _mouse.x >= 0.0 else get_viewport().get_mouse_position()
		for i in hud._skill_icons:
			var pic = hud._skill_icons[i]
			if i >= 0 and i < view.hero.skills.size() and is_instance_valid(pic) and (pic as Control).is_visible_in_tree() and (pic as Control).get_global_rect().has_point(at):
				var pw := int((view.hero.skills[i] as Dictionary).get("power", 0))
				if pw > 0:
					return [[pw, 0, skills.node_of_power(pw) if skills != null else 0], (pic as Control).get_global_rect(), pic, ""]
	return []


func _process(dt: float) -> void:
	var on := _under() if view != null and view.get("hero") != null else []
	if on.is_empty():
		_on = []
		if tip != null:
			tip.visible = false
		return
	if _on != on[0]:
		_on = on[0]
		_since = 0.0
		if tip != null:
			tip.visible = false
	_since += dt
	if _since < Rules.num("skills.tip_wait", 0.15):
		return
	var asked := _asked(_on)
	if not _read.has(asked):
		_ask(asked)
		return
	if (_read[asked] as Dictionary).is_empty():
		return
	if not tip.visible or _shown != [asked, on[3]]:
		_shown = [asked, on[3]]
		_fill(_read[asked], on[3])
	_place(on[1], on[2])


# What the words depend on: read again when any of it changes.
func _asked(on: Array) -> Array:
	var most: int = skills.max_rank(on[2]) if skills != null and on[2] != 0 else 0
	return [int(view.play_actor), on[0], on[1], int(view.hero.level), skills.rank_of(on[2]) if skills != null else 0, most, Stats.rank_key, Stats.worn_times, Stats.weapon_hit,
		Rules.flag("skills.tip_advanced", false)]


func _turn(on: bool) -> void:
	if on:
		return
	Game.busy_changed.disconnect(_turn)
	if not _on.is_empty() and view != null and view.get("hero") != null and not _read.has(_asked(_on)):
		_ask(_asked(_on))


func _ask(asked: Array) -> void:
	if _run:
		return
	if Game.busy:      # its turn comes as that job ends: looked at once a frame, the worker is hardly ever free while a world streams in
		if not Game.busy_changed.is_connected(_turn):
			Game.busy_changed.connect(_turn)
		return
	var made := [kit, tip, _words]
	_run = Game.run(func():
			var t0 := Time.get_ticks_msec()
			if made[1] == null:
				_build(made)
			var got := SkillText.read(Stats.new(Game.storage), asked[0], asked[1], asked[3], asked[4], asked[5], asked[2])
			if not got.is_empty() and int(got.icon) != 0 and made[0] != null:
				got["picture"] = made[0].dlg.image(int(got.icon))
			got["ms"] = Time.get_ticks_msec() - t0
			return got,
		func(got):
			_run = false
			if tip == null and made[1] != null:
				kit = made[0]
				tip = made[1]
				_words = made[2]
				tip.visible = false
				add_child(tip)
			if _read.size() > 200:
				_read.clear()
			var ms := int(got.get("ms", 0)) if got is Dictionary else 0
			if got is Dictionary:
				got.erase("ms")
			_read[asked] = got if got is Dictionary and tip != null else {}
			print("skill tip: %s read in %d ms%s" % [got.get("name", "nothing of %s" % [asked]) if got is Dictionary else "nothing", ms,
				", no number for %s" % [got.missing] if got is Dictionary and not (got.get("missing", []) as Array).is_empty() else ""]))


# On the worker: the game's tooltip, off the tree, its fonts and the marks' pictures read.
func _build(made: Array) -> void:
	var k = PanelKit.new(Game.storage, ui, DIALOG)
	var p: Control = k.panel(TEMPLATE, "skill_tip") if k.ok() else null
	if p == null:
		print("skill tip: the game's tooltip is not read")
		return
	for l in ["RankLabel", "RankLabelBonus", "RankGainItem"]:
		made[2][l] = String(Game.storage.text(SKILLS_UI, l))
	for l in ["SkillRank_Next", "SkillRank_Unknown", "SkillsInstructionsLocked", "RequiresItemType"]:
		made[2][l] = String(Game.storage.text(TOOLTIPS, l))
	for n in SHOWN:
		var c = p.find_child(n, true, false)
		if c is Label:
			k.dlg.rich_text(c, "{icon:bullet,1.2}{icon:arrow,1.2}{b}x{/b}{i}x{/i}")
	for c in p.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		if String(c.name) in LEFT_OUT:
			(c as Control).visible = false
	_widths(p, 0.0)
	made[0] = k
	made[1] = p


# The record's own widths, told to the layout: a stack's children stand inside its side margins (main_stack 475 wide with 11
# at each side, SkillContentStack 25), and a stretched text is as wide as that leaves, not its nWidth (290, the editor's:
# its height was counted for that width, and a gap was left under it). `room`: the parent's width, 0 not known.
static func _widths(c: Control, room: float) -> void:
	var s: Dictionary = c.get_meta("ui_style", {})
	if s.is_empty():
		return
	s = s.duplicate()
	s["num"] = (s.num as Dictionary).duplicate()
	c.set_meta("ui_style", s)
	var n: Dictionary = s.num
	var at := int(n.get("eHorizontalAnchoring", 0))
	var wide := float(n.get("nWidth", 0.0))
	if at == 3 and room > 0.0:
		wide = maxf(1.0, room - float(n.get("nLeft", 0.0)) - float(n.get("nRight", 0.0)))
		n["nWidth"] = wide
	var stack: bool = String(s.type) == "StackPanel" and float(n.get("bHorizontal", 0.0)) == 0.0
	var left := float(n.get("tMargins.flLeft", 0.0)) if stack else 0.0
	var right := float(n.get("tMargins.flRight", 0.0)) if stack else 0.0
	for k in c.get_children():
		if not (k is Control) or not k.has_meta("ui_style") or k.has_meta("ui_piece"):
			continue
		if left != 0.0 or right != 0.0:
			var ks: Dictionary = (k.get_meta("ui_style") as Dictionary).duplicate()
			ks["num"] = (ks.num as Dictionary).duplicate()
			var side := int(ks.num.get("eHorizontalAnchoring", 0))
			if side == 0 or side == 3:
				ks.num["nLeft"] = float(ks.num.get("nLeft", 0.0)) + left
			if side == 2 or side == 3:
				ks.num["nRight"] = float(ks.num.get("nRight", 0.0)) + right
			k.set_meta("ui_style", ks)
		_widths(k, wide)


func _put(control: String, text: String) -> void:
	var c = tip.find_child(control, true, false)
	if c is Label:
		c.visible = text != ""
		if text != "":
			c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			kit.dlg.rich_text(c, text)


func _fill(d: Dictionary, said: String) -> void:
	var node_power: bool = String(d.of) == ""
	var owned: bool = int(d.bought) > 0 or (skills != null and skills.granted_powers.has(int(d.power)))
	_put("skills_name", String(d.name))
	_put("skill_rank", String(_words["RankLabelBonus" if int(d.more) > 0 else "RankLabel"]).replace("{s1}", str(int(d.bought) + int(d.more))).replace("{s2}", str(int(d.most))) if node_power and int(d.most) > 0 else String(d.of))
	_put("skill_rank_items", String(_words.RankGainItem).replace("{s1}", "+%d" % int(d.more)) if int(d.more) > 0 and node_power else "")
	_put("stats", String(d.body))
	var next: Control = tip.find_child("rank_next", true, false)
	if next != null:
		next.visible = String(d.next) != ""
	_put("rank_nextHeader", String(_words.SkillRank_Next) if String(d.next) != "" else "")
	_put("rank_nextDescDifference", String(d.next))
	_put("not_learned", String(_words.SkillRank_Unknown) if int(d.bought) <= 0 and int(d.most) > 0 and not owned else "")
	var at: Dictionary = skills.node(int(_on[2])) if skills != null and not _on.is_empty() else {}
	_put("level_required", String(_words.SkillsInstructionsLocked).replace("{s1}", str(int(at.get("level", 0)))) if int(at.get("level", 0)) > int(view.hero.level) else "")
	_put("locked_warning", said)
	_put("skill_requirement", String(_words.RequiresItemType).replace("{s1}", String(d.get("requires", ""))) if String(d.get("requires", "")) != "" else "")
	for pic in tip.find_children("skill_icon", "Control", true, false):
		var t = pic.get_node_or_null("picture")
		if t == null:
			t = TextureRect.new()
			t.name = "picture"
			t.set_meta("ui_piece", true)
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pic.add_child(t)
		t.texture = d.get("picture")
	tip.visible = true
	# laid out twice: a text's height is known once its width is
	for i in 2:
		kit.dlg._place(tip, {}, UiDialog.DESIGN)
	print("skill tip: %s, rank %d of %d (%d by things), shown %s" % [d.name, int(d.bought) + int(d.more), int(d.most), int(d.more), _box().size])


# What is drawn of it, in its own pixels.
func _box() -> Rect2:
	var c: Control = tip.find_child("main_stack", true, false)
	var at := Vector2.ZERO
	var n: Node = c
	while n != null and n != tip:
		at += (n as Control).position
		n = n.get_parent()
	return Rect2(at, c.size) if c != null else Rect2(Vector2.ZERO, tip.size)


# The window a control is in: its widest parent that is not (nearly) the whole screen.
func _window(c: Control) -> Rect2:
	var out := c.get_global_rect()
	var n := c.get_parent()
	while n is Control:
		var r: Rect2 = (n as Control).get_global_rect()
		if r.size.x > size.x * 0.9:
			break
		if r.size.x >= out.size.x:
			out = r
		n = n.get_parent()
	return out


func _place(by: Rect2, on: Control) -> void:
	var k := size.y / UiDialog.DESIGN.y if size.y > 0.0 else 1.0
	tip.scale = Vector2(k, k)
	var b := _box()
	var w := b.size * k
	var gap := Rules.num("skills.tip_gap", 16.0) * k
	var top := gap + 50.0 * k                       # the sign stands over its top edge
	# the bar's upper edge
	var low := size.y - gap
	var bar := Rect2()
	for i in hud._skill_icons if hud != null else {}:
		var pic = hud._skill_icons[i]
		if is_instance_valid(pic) and (pic as Control).is_visible_in_tree():
			var r: Rect2 = (pic as Control).get_global_rect()
			bar = r if bar.size.x <= 0.0 else bar.merge(r)
	var p := Vector2.ZERO
	if is_instance_valid(on) and on.has_meta("node"):
		var win := _window(on)
		p = Vector2(win.position.x - gap - w.x, by.position.y)
		if p.x < gap:
			p.x = by.end.x + gap if by.end.x + gap + w.x <= size.x - gap else by.position.x - gap - w.x
	else:
		p = Vector2(by.get_center().x - w.x * 0.5, by.position.y - gap - w.y)
	p.x = clampf(p.x, gap, maxf(gap, size.x - w.x - gap))
	if bar.size.x > 0.0 and p.x < bar.end.x and p.x + w.x > bar.position.x:
		low = bar.position.y - gap
	p.y = clampf(p.y, top, maxf(top, low - w.y))
	tip.position = p - b.position * k
