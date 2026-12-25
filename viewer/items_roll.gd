# A headless probe of viewer/items.gd: one instance per argument, with timings.
#   godot --headless --path . --script res://viewer/items_roll.gd -- <game> <defs> [L<locale>] <sno:level:seed[:quality]>...
# Printed: how long the first item() and the first roll() take (the one-off reads), then each
# instance's affixes (record, flags, values, text) and its tooltip.
extends SceneTree


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var s := SwStorage.new()
	if a.size() < 3 or not s.open(a[0]) or not s.load_definitions(a[1]):
		print("items_roll: <game> <defs> [L<locale>] <sno:level:seed[:quality]>...; ", s.get_error())
		quit(1)
		return
	var from := 2
	if a[2].begins_with("L"):
		s.set_locale(a[2].substr(1))
		from = 3
	var t0 := Time.get_ticks_usec()
	var items = load("res://viewer/items.gd").new(s)
	print("new: %d ms" % ((Time.get_ticks_usec() - t0) / 1000))
	if items.has_method("warm_up"):
		t0 = Time.get_ticks_usec()
		items.warm_up()
		print("warm_up: %d ms" % ((Time.get_ticks_usec() - t0) / 1000))
	if from < a.size():                  # where the first item()'s time goes, piece by piece
		var probe := int(a[from].split(":")[0])
		var steps := {
			"texts of the item": func(): return s.text(probe, "Name"),
			"GameText.plain": func(): return items._shown("{c_important}a{/c}"),
			"quality name": func(): return items.quality_name(0),
			"slot names": func(): return items._text(items.TEXT_SLOTS, "x"),
			"attribute texts": func(): return items._text(items.TEXT_ATTRIBUTES, "x"),
			"tooltip texts": func(): return items._text(items.TEXT_TOOLTIPS, "x"),
			"skill tag texts": func(): return items._text(items.TEXT_SKILL_TAGS, "x"),
			"icon": func(): return items._icon(items._json(probe), 0, false),
		}
		for k in steps:
			t0 = Time.get_ticks_usec()
			steps[k].call()
			print("  %s: %d ms" % [k, (Time.get_ticks_usec() - t0) / 1000])
	if a.has("sweep"):                   # every affix of the pool: a text with a hole in it?
		var bad := 0
		var all: Array = items._pool + items._own
		for af in all:
			for power in [10, 750]:
				var e: Dictionary = items._affix_entry(af, "rolled", power, null)
				var tx := String(e.text)
				if tx == "" or tx.contains("…") or tx.contains("?") or tx.contains("()") or tx.contains("[") or tx.contains("{"):
					bad += 1
					print("  hole: %d %s power %d: %s | %s" % [e.sno, af.name, power, tx, String(e.markup).substr(0, 120)])
					break
		print("sweep: %d affixes of the pool, %d with a hole in the text" % [all.size(), bad])
	var first := true
	for i in range(from, a.size()):
		var p := a[i].split(":")
		var sno := int(p[0])
		if sno <= 0:
			continue
		t0 = Time.get_ticks_usec()
		var d: Dictionary = items.item(sno)
		var t1 := Time.get_ticks_usec()
		var inst: Dictionary = items.roll(sno, int(p[1]) if p.size() > 1 else 1,
				int(p[2]) if p.size() > 2 else 1, int(p[3]) if p.size() > 3 else -1)
		var t2 := Time.get_ticks_usec()
		print("\n===== %s  %s  item() %d ms, roll() %d ms%s" % [a[i], d.get("name", "?"),
				(t1 - t0) / 1000, (t2 - t1) / 1000, " (first calls)" if first else ""])
		first = false
		if inst.is_empty():
			continue
		print("  quality %s, power %s, base %s" % [inst.get("quality"), inst.get("power"), inst.get("base")])
		for e in inst.get("affixes", []):
			var r: Dictionary = items._record(int(e.sno))
			print("  affix %d %s [%s] flags 0x%x values %s (%s .. %s) season %s\n      %s" % [e.sno, e.name, e.kind,
					int(r.get("dwFlags", 0)), str(e.get("values")), str(e.get("min")), str(e.get("max")),
					str(r.get("tRequirementsToBeActive", "")), String(e.text).replace("\n", "\n      ")])
		for l in items.tooltip(inst):
			print("  | ", l.text, "   <", l.kind, ">")
	quit(0)
