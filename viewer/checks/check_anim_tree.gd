# A check of the animation trees (anim_tree.gd; docs/08 M8b): a tree made by hand, those of the game, and that a player goes by them. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_anim_tree.gd -- <game dir> <definitions.json>
extends SceneTree

const AnimTree = preload("res://viewer/anim_tree.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const LEAF := 0x80000000
var failed := 0


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


static func leaf(key: String, layer := -1) -> Dictionary:
	return {"snoPowerAnimKey": {"sno": 1, "name": key} if key != "" else null, "eAnimLayer": layer}


static func node(param: int, children: Array, comes: float, goes: float) -> Dictionary:
	return {"eBlendParam": param, "ptChildren": children.map(func(c): return {"dwChildIndex": c[0], "tBlendCase": {"flFloatLiteral": c[1]}}),
		"tBlendIn": {"flBlendTime": comes}, "tBlendOut": {"flBlendTime": goes}}


func _initialize() -> void:
	create_timer(110.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	# the power's layer over (standing or the gaits by their speed)
	var t: Dictionary = AnimTree.of({"dwRootNode": 1, "ptLeaf": [leaf("AnimKey_Neutral", 2), leaf("AnimKey_Walk"), leaf("AnimKey_Run"), leaf("", 0)], "ptNode": [
		node(0, [[LEAF + 1, 2.0], [LEAF + 2, 4.0]], 0.3, 0.9), node(37, [[2, 0.0], [LEAF + 3, 1.0]], 0.05, 0.25), node(5, [[LEAF, 0.0], [0, 0.0]], 0.5, 0.8)]})
	ok(is_equal_approx(AnimTree.seconds(t, "idle", "walk"), 0.5) and is_equal_approx(AnimTree.seconds(t, "walk", "run"), 0.3), "two clips change in the time of the node where their ways part")
	ok(is_equal_approx(AnimTree.seconds(t, "attack", "idle"), 0.25), "and one comes back from a power in the time its layer goes out")
	ok(AnimTree.seconds(t, "hit", "idle") < 0.0 and AnimTree.seconds(t, "idle", "attack") < 0.0 and AnimTree.seconds({}, "idle", "walk") < 0.0, "what it does not say is left to the clips")
	ok(t.gaits == {"walk": 2.0, "run": 4.0}, "each gait has its speed")
	ok(AnimTree.of({"dwRootNode": 0, "ptLeaf": [], "ptNode": [node(0, [[0, 0.0]], 0, 0)]}).blend.is_empty(), "one that goes round in itself ends")
	var p := AnimationPlayer.new()
	root.add_child(p)
	var lib := AnimationLibrary.new()
	for k in ["idle", "walk", "attack"]:
		var a := Animation.new()
		a.set_meta("blend", Vector2(0.133, 0.4 if k == "attack" else -1.0))
		lib.add_animation(k, a)
	p.add_animation_library("", lib)
	p.play("idle")
	ok(is_equal_approx(ClipAnim.blend(p, "walk", 0.2), 0.133), "a player without a tree goes by the clip")
	p.set_meta("tree", t)
	ok(is_equal_approx(ClipAnim.blend(p, "walk", 0.2), 0.5) and is_equal_approx(ClipAnim.blend(p, "attack", 0.2), 0.133), "one with a tree by it, a power's clip by its own")
	p.play("attack")
	ok(is_equal_approx(ClipAnim.blend(p, "idle", 0.2), 0.4), "a clip that says how it goes out goes before the tree")
	var args := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_anim_tree: cannot open the game")
		quit(2)
		return
	var trees := 0
	var stands := 0
	var walks := {}
	var odd := []
	for e in s.toc_entries(67):
		var one: Dictionary = AnimTree.of(JSON.parse_string(s.record_json(int(e.id))))
		trees += 1
		stands += int((one.get("blend", {}) as Dictionary).has("idle>walk"))
		for k in one.get("blend", {}):
			if float(one.blend[k]) > 2.0:
				odd.append(e.name)
		if one.get("gaits", {}).has("walk"):
			walks[one.gaits.walk] = true
	ok(trees >= 90 and stands > 50 and odd.is_empty(), "%d trees of the game, %d of them tell how one starts to walk %s" % [trees, stands, odd])
	var foe: Dictionary = AnimTree.of(JSON.parse_string(s.record_json(472400)))      # Monster_AnimTree
	ok(foe.gaits == {"walk": 2.0, "run": 4.0, "sprint": 7.0}, "the monsters' tree: %s" % foe.gaits)
	ok(is_equal_approx(foe.blend["idle>walk"], 0.2) and is_equal_approx(foe.back.power, 0.2) and is_equal_approx(foe.back.struck, 0.1), "its times: %s, back %s" % [foe.blend["idle>walk"], foe.back])
	print("check_anim_tree: %d failed" % failed)
	quit(1 if failed > 0 else 0)
