# The looks of the things in a dungeon's tiles by the tile's look variant (docs/09 W2d).
#   godot --headless --path . --script res://viewer/checks/check_look_variants.gd -- <game> <definitions> [every n-th tile]
extends SceneTree

var _bad := 0


func _say(ok: bool, what: String) -> void:
	_bad += int(not ok)
	print("  ok   " if ok else "  FAIL ", what)


func _initialize() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var st = ClassDB.instantiate("SwStorage")
	st.open(a[0])
	st.load_definitions(a[1])
	var every := maxi(1, int(a[2]) if a.size() > 2 else 40)
	var n := {"tiles": 0, "with a variant": 0, "things": 0, "varied": 0, "wrong": 0, "ms with": 0, "ms without": 0}
	var apps := {}
	var i := 0
	for e in st.toc_entries(33):
		i += 1
		if i % every:
			continue
		var scene = JSON.parse_string(st.record_json(int(e.id)))
		if not (scene is Dictionary) or not (scene.get("snoAppearance") is Dictionary) or int(scene.get("eDRLGTileType", 0)) == 0:
			continue
		n.tiles += 1
		var own: Dictionary = _of(st, apps, int(scene.snoAppearance.sno))
		st.set_look_variants(false)
		var plain: Dictionary = _things(st, int(e.id), n, "ms without")
		st.set_look_variants(true)
		var varied: Dictionary = _things(st, int(e.id), n, "ms with")
		if own.variant < 0:
			n.wrong += int(plain != varied)
			continue
		n["with a variant"] += 1
		for k in plain:
			n.things += plain[k].size()
			var of: Dictionary = _of(st, apps, k)
			var by: Dictionary = of.map.get(own.variant, {})
			for j in plain[k].size():
				var was: int = plain[k][j]
				var should: int = was
				if by.has(was):
					should = by[was]
				elif was == 0 and varied[k][j] == by.get(-1, -2):
					should = by[-1]      # (the marker names a look the appearance has no more: that one is the map's too)
				n.varied += int(varied[k][j] != was)
				n.wrong += int(varied[k][j] != should)
	print("  ", n)
	_say(n.varied > 0 and n.wrong == 0, "each thing wears the look its appearance names for the tile's variant, the rest their own")
	print("check_look_variants: %d failed" % _bad)
	quit(1 if _bad else 0)


# {appearance: [look index of each]} of a tile, in its order
func _things(st, scene: int, n: Dictionary, clock: String) -> Dictionary:
	var out := {}
	st.set_layer_labels(false, PackedInt64Array())     # (lets go of the tiles kept)
	var t := Time.get_ticks_msec()
	var l: Dictionary = st.scene_layout(scene)
	n[clock] += Time.get_ticks_msec() - t
	for i in l.instances.size():
		if l.instances[i] > 0 and l.looks[i] < 1 << 16:      # (not those that wear a kind's own materials over their look)
			(out.get_or_add(l.instances[i], []) as Array).append(l.looks[i])
	return out


# {variant: its own, map: {variant: {look index: look index}}}
func _of(st, apps: Dictionary, id: int) -> Dictionary:
	if apps.has(id):
		return apps[id]
	var r = JSON.parse_string(st.record_json(id))
	var out := {"variant": -1, "map": {}}
	if r is Dictionary:
		if int(r.get("dwLookVariant", 0xffffffff)) != 0xffffffff:
			out.variant = int(r.dwLookVariant)
		var at := {}
		for l in r.get("ptAppearanceLooks", []):
			at.get_or_add(int(l.szLookName), at.size())
		for m in r.get("arLookVariantMap", []):
			var by := {}
			for o in m.arLookVariantOverrides:
				by.get_or_add(at.get(int(o.tBaseLook.dwLookHash), -1), at.get(int(o.tOverrideLook.dwLookHash), 0))
			out.map[int(m.dwLookVariant)] = by
	apps[id] = out
	return out
