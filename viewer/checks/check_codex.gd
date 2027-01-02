# The Codex of Power at the occultist's imprint: the window's five sections by the aspects' eCategory (codex_sections.gd, ui_vendor.gd).
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_codex.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how it looks.
extends Node

const Sections = preload("res://viewer/codex_sections.gd")
const OCCULTIST := "TWN_Frac_Kyovashad_Crafter_Occultist"
var good := 0
var bad := 0


func _say(ok: bool, what: String) -> void:
	good += int(ok)
	bad += int(not ok)
	print("check: %s %s" % ["ok:  " if ok else "FAIL:", what])


func _ready() -> void:
	await _all()
	print("check_codex: %d passed, %d failed" % [good, bad])
	get_tree().quit(1 if bad > 0 else 0)


func _all() -> void:
	var a := OS.get_cmdline_user_args()
	var st := SwStorage.new()
	if not st.open(a[0]) or not st.load_definitions(a[1]):
		_say(false, "the game's files")
		return
	st.set_locale("plPL")
	Game.storage = st
	var items = preload("res://viewer/items.gd").new(st)
	var affix := func(x): return items._aspect_affixes.get(x, {})
	var all: Array = Sections.of(st, items.aspects(), affix)
	_say(all.map(func(s): return s.category) == Sections.ORDER and all.all(func(s): return s.title != "" and s.aspects.size() > 10), "five sections: %s" % str(all.map(func(s): return [s.title, s.aspects.size(), s.pictures])))
	_say(all[0].pictures == ["Icon_Shield", "Icon_Helm", "Icon_Chest", "Icon_Pants", "Icon_Amulet"] and all[4].pictures == ["Icon_Amulet", "Icon_Boots"], "what the defensive and the mobile may be put on")
	var class_sno := 0
	for e in st.toc_entries(74):
		if class_sno == 0 and items.class_index(int(e.id)) >= 0:
			class_sno = int(e.id)
	var vendors = preload("res://viewer/vendors.gd").new(st, items)
	while not vendors.warm(5000):
		pass
	var inv = preload("res://viewer/inventory.gd").new(st, items, class_sno, 60)
	var ui = ClassDB.instantiate("SwUi")
	ui.build_frames(st)
	var shop = preload("res://viewer/ui_vendor.gd").new()
	var screen := Control.new()
	screen.size = Vector2(1920, 1200)
	add_child(screen)
	screen.add_child(shop)
	_say(shop.setup(st, ui, items, inv, vendors, {"class_sno": class_sno, "level": 60}), "the window is made")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var thing := {}
	while thing.is_empty() or vendors.imprint_choices(thing).size() < 20 or Sections.of(st, vendors.imprint_choices(thing), affix).size() < 3:
		thing = vendors.draw(["armor", "jewelry"], 60, class_sno, rng)
	var who := -1
	for e in st.toc_entries(1):
		if String(e.name).contains("Occultist") and vendors.category(int(e.id)) == "crafter" and vendors.services(int(e.id)).any(func(s): return s.kind == "imprint"):
			who = int(e.id)
			break
	shop.open(who, -1, "imprint", true)
	for i in 10:
		await get_tree().process_frame
	_say(shop._codex_on(), "the imprint's tab of %d has the codex's button" % who)
	shop._imprint_on = thing
	shop._codex_open()
	for i in 5:
		await get_tree().process_frame
	var heads: Array = shop._codex_veil.find_children("Section_*", "Button", true, false)
	var want: Array = Sections.of(st, vendors.imprint_choices(thing), affix)
	_say(heads.size() == want.size() and shop._codex_entries.size() == vendors.imprint_choices(thing).size(), "%s: %d sections %s, %d rows" % [thing.get("name", ""), heads.size(), str(heads.map(func(h): return [h.find_child("Tab_Name_Text", true, false).text, h.find_child("Progress_Text", true, false).text, h.get_global_rect()])), shop._codex_entries.size()])
	_say(heads.all(func(h): return h.get_children().all(func(c): return h.get_global_rect().grow(1.0).encloses(c.get_global_rect()))), "a head's words and pictures are on its plate")
	_say(heads.all(func(h): return h.get_children().all(func(c): return h.get_children().all(func(o): return o == c or not o.get_global_rect().grow(-1.0).intersects(c.get_global_rect())))), "none over another: %s" % str(heads.map(func(h): return h.get_children().map(func(c): return [c.name, int(c.position.x), int(c.size.x)]))))
	var first: int = want[0].aspects.size()
	heads[0].button_pressed = false
	for i in 3:
		await get_tree().process_frame
	_say(shop._codex_entries.slice(0, first).all(func(r): return not r.visible) and shop._codex_entries[first].visible and absf(heads[1].position.y - heads[0].position.y) < 70.0, "a click folds a section")
	shop._codex_entries[first].pressed.emit()
	_say(shop._codex_affix == int(want[1].aspects[0].affix), "a row of the next section chooses its aspect")
