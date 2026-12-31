extends Node
# A fade group of thousands of props (scenes.gd _fade_by_volumes): out while the hero stands in its volume, those that come
# later and those shown meanwhile too, and back when he leaves it; a look at it is no work for a frame.
# godot --headless --path . res://viewer/checks/check_fade_groups.tscn
var bad := 0


func _say(ok: bool, what: String) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _prop(v, at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.set_meta("fade_at", at)
	v.world.add_child(n)
	return n


func _ready() -> void:
	var v = load("res://viewer/scenes.gd").new()
	v.hero = load("res://viewer/hero.gd").new()
	v.world = Node3D.new()
	v.fade_volumes = [{"inv": Transform3D.IDENTITY, "half": Vector3(50, 50, 50), "group": 90, "id": 1, "at": Vector3.ZERO}]
	var list := []
	for i in 3000:
		list.append(_prop(v, Vector3(i % 40, 1, 0)))
	var far := _prop(v, Vector3(v.FADE_NEAR + 5.0, 0, 0))
	v.fade_nodes = {90: list + [far]}
	var t := Time.get_ticks_usec()
	for k in 20:
		v._fade_by_volumes()
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	_say(list.all(func(n): return not n.visible) and far.visible, "all near him are out, the far one stands")
	_say(ms < 400.0, "20 looks at 3000 props: %.0f ms (once 300 ms each)" % ms)
	var late := _prop(v, Vector3.ZERO)
	v.fade_nodes[90].append(late)
	v._fade_by_volumes()
	_say(not late.visible, "one placed later goes too")
	v._roof_hidden = {"k": {"node": list[7], "i": -1, "key": "k"}}
	v._cut = {"p": Vector3.ZERO, "cam": Vector3.ONE, "inv": Transform3D.IDENTITY, "over": {}, "seen": {}, "lists": [], "at": 0}
	v._cut_done()
	var shown: bool = list[7].visible
	v._fade_by_volumes()
	_say(shown and not list[7].visible, "one the look at the camera's line showed goes again")
	v.hero.position = Vector3(10, 0, 0)
	v._fade_by_volumes()
	_say(not far.visible, "and the far one as he comes nearer")
	for i in 100:
		list[i].free()
	v._sweep_begin()
	while not v._sweeping.is_empty():
		v._sweep(Time.get_ticks_usec() + 1000000)
	v.fade_volumes = []
	v._fade_by_volumes()
	_say(list.slice(100).all(func(n): return n.visible) and far.visible and late.visible and v._fade_out.is_empty(), "all that is left comes back when he leaves")
	# a volume that names group 0 (the throne room of Kurast): the vault by it goes, another house's part with 0 does not
	var vault := _prop(v, Vector3(16, 0, 0))
	var other := _prop(v, Vector3(33, 0, 0))
	v.fade_nodes[v.ZERO_GROUP] = [vault, other]
	v.hero.position = Vector3(5, 0, 0)
	v.fade_volumes = [{"inv": Transform3D.IDENTITY, "half": Vector3.ONE * 13.2, "shape": 1, "behavior": 2, "group": 0, "id": 2, "at": Vector3.ZERO}]
	v._fade_by_volumes()
	_say(not vault.visible and other.visible, "group 0: the vault of the room he is in goes, the next house stands")
	v.hero.position = Vector3(11, 11, 0)
	v._fade_by_volumes()
	_say(vault.visible, "past the ball, though within its box, it stands")
	v.hero.position = Vector3(5, 0, 0)
	v.fade_volumes[0].behavior = 0
	v._fade_by_volumes()
	_say(vault.visible, "a volume of another behaviour that names none calls for nothing")
	v.world.free()
	v.hero.free()
	v.free()
	print("check_fade_groups: %d failed" % bad)
	get_tree().quit(1 if bad > 0 else 0)
