extends Node
# What the hero holds is in his hands: things with bones of their own (a flail's chain) and without, as he runs with the
# clips of the anim set made for them.
#   godot --headless --path . res://viewer/checks/check_in_hand.tscn -- <game folder> <definitions.json>

const Combat = preload("res://viewer/combat.gd")
const InventoryLook = preload("res://viewer/inventory_look.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const HERO := 176832                 # the barbarian
const KINDS := ["Flail", "Axe", "Sword", "Mace", "Sword2H", "Polearm", "Mace2H"]
var bad := 0


func _expect(what: String, ok: bool) -> void:
	print("check: %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var s = ClassDB.instantiate("SwStorage")
	s.open(a[0])
	s.load_definitions(a[1])
	var fight := Combat.new(s)
	var app := int(s.actor_animations(HERO).appearance)
	var hardpoints: Array = s.model_info(app).hardpoints
	var glb: PackedByteArray = s.model_glb(app, 0, 0)
	var chained := 0
	for kind in KINDS:
		var tried := 0
		for g in s.wardrobe_gear(HERO)[0]:
			if String(g.type) != kind or tried >= 2:
				continue
			var look: Dictionary = s.item_look(int(g.item))
			var its: PackedByteArray = s.model_glb(int(look.get("appearance", -1)), 0, 0)
			if its.is_empty():
				continue
			tried += 1
			var thing := {"look": look, "glb": its, "slot": "main"}
			thing.merge(InventoryLook._weapon_type(s, int(g.item)))
			var want := Combat.hand_classes(int(thing.weapon_class), 0)
			var of: Dictionary = fight.held_clips(HERO, ["AnimKey_Neutral", "AnimKey_Run"], want, false)
			_expect("%s (class %d): its clips %s" % [g.name, thing.weapon_class, of.values().map(func(i): return s.sno_info(int(i)).get("name", "?"))], of.size() == 2)
			var body: Node3D = HeroBody.scene_of(glb)
			add_child(body)
			var skel: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
			var placed: Array = InventoryLook.hold(body, {"hardpoints": hardpoints, "held": [thing, {}], "class_slot": 2, "female": false})
			_expect("%s is hung on the hand: %s" % [g.name, placed], placed.size() == 1 and String(placed[0]).contains(" on bone_"))
			var player := AnimationPlayer.new()
			body.add_child(player)
			var lib := AnimationLibrary.new()
			lib.add_animation("run", ClipAnim.build(s.animation_clip(int(of.get("AnimKey_Run", -1)), app), body, skel)[0])
			player.add_animation_library("", lib)
			player.play("run")
			var hand := -1
			var weapon := -1
			for h in hardpoints:
				if h.name == "hp_righthand":
					hand = skel.find_bone(String(h.bone))
				if h.name == "hp_rightweapon":
					weapon = skel.find_bone(String(h.bone))
			var low := INF
			for i in 8:
				player.seek(player.current_animation_length * i / 8.0, true)
				skel.force_update_all_bone_transforms()
				low = minf(low, skel.get_bone_global_pose(weapon).origin.z)
			_expect("%s: as he runs it is never lower than %.2f m" % [g.name, low], low > 0.4)
			var own := InventoryLook.HELD_META
			for n in body.find_children("*", "Skeleton3D", true, false):
				if n != skel and (n as Skeleton3D).get_bone_count() > 3:
					chained += 1
					var top: Node = n
					while top != null and not top.has_meta(own):
						top = top.get_parent()
					_expect("%s with %d bones of its own goes with the hand" % [g.name, n.get_bone_count()], top is BoneAttachment3D and (top as BoneAttachment3D).bone_name == skel.get_bone_name(weapon))
			body.free()
	_expect("things with bones of their own were among them: %d" % chained, chained > 0)
	_expect("two one-handed: %s" % [Combat.hand_classes(1, 1)], Combat.hand_classes(1, 1)[0] == 9)
	var run2: Dictionary = fight.held_clips(HERO, ["AnimKey_Run"], Combat.hand_classes(1, 1), false)
	_expect("two one-handed run by %s" % [run2], int(run2.get("AnimKey_Run", 0)) == 379047)
	print("check: %s" % ("all passed" if bad == 0 else "%d failed" % bad))
	get_tree().quit(0 if bad == 0 else 1)
