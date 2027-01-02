# The body of the druid's form (hero_form.gd) on the real hero.gd with the real body, combat.gd and the game's records: the bear and the
# wolf on his skeleton, their clips, the size, the change's effects, back to a human; no window.
#   timeout 110 Godot --headless --path <repo> res://viewer/checks/check_hero_form.tscn -- <game dir> <definitions.json>
# NOT CHECKED here: how it looks.
extends "res://viewer/checks/check_summons.gd"

const HeroForm = preload("res://viewer/hero_form.gd")
const HeroStates = preload("res://viewer/hero_states.gd")
const HeroBody = preload("res://viewer/hero_body.gd")


func _checks(ids: Dictionary, _args: PackedStringArray) -> void:
	for r in [["fight.forms", true], ["fight.form_bodies", true], ["fight.cast_looks", true], ["fight.godmode", 2]]:
		Rules.for_now(r[0], r[1])
	_say(not HeroForm.has(c, int(ids["barbarianm"])) and not HeroForm.has(c, int(ids["sorcererm"])), "a barbarian and a sorcerer take no form")
	for who in ["druidm", "druidf"]:
		_one(ids, who)


func _shown(form) -> Array:
	return [form.own_body().visible, form.bodies[HeroStates.BEAR].visible, form.bodies[HeroStates.WOLF].visible]


func _one(ids: Dictionary, who: String) -> void:
	var st = c.storage
	var actor := int(ids[who])
	_say(HeroForm.has(c, actor), "%s takes forms" % who)
	var info: Dictionary = st.actor_animations(actor)
	var app := int(info.appearance)
	# a hero of his own, with his bare body
	var h = Hero.new()
	add_child(h)
	h.set_process(false)
	var model := Node3D.new()
	model.add_child(HeroBody.assemble(HeroBody.load_glbs(st, info.hero_parts), info))
	var clips := {}
	for k in [["idle", "AnimKey_Neutral"], ["run", "AnimKey_Run"]]:
		clips[k[0]] = st.animation_clip(int(info.animations[k[1]]), app)
	clips["evade"] = c.hero_evade(actor, app)
	h.setup(Moves.Ground.new(), model, clips, Vector3.ZERO, null, Transform3D.IDENTITY)
	h.ambient = arena
	h.combat = c
	var was = hero
	hero = h
	c.attach(arena, h)
	h.basic_attack = c.hero_attack(actor)
	var uses := ["Druid_Tornado", "Druid_Pulverize", "Druid_Shred_NEW", "Druid_CycloneArmor"].map(func(n): return c.hero_skill(actor, c.stats.power_named(n)))
	_new(uses)
	h.basic_attack = c.hero_attack(actor)
	var form := HeroForm.new()
	h.add_child(form)
	form.set_process(false)
	var t0 := Time.get_ticks_msec()
	form.setup(st, h, actor, app, func(job, done):
		done.call(job.call())
		return true, null, Callable())
	_go(0.2)
	form._process(0.0)
	form._process(0.0)
	_say(form.bodies.size() == 2, "the bear and the wolf are read, %d ms" % (Time.get_ticks_msec() - t0))
	if form.bodies.size() < 2:
		return
	for f in form.bodies:
		var skins := 0
		var tall := 0.0
		for mi: MeshInstance3D in form.bodies[f].find_children("*", "MeshInstance3D", true, false):
			skins += mi.mesh.get_surface_count()
			tall = maxf(tall, mi.mesh.get_aabb().size.length())
		_say(skins >= 2 and tall > 1.5 and tall < 6.0, "%s: %d parts, %.1f m across" % [HeroForm.NAMES[f], skins, tall])
	_say(_shown(form) == [true, false, false], "a human is seen as a human")
	var evade_was := int(h.evade_use.get("anim", 0))
	# a bear's skill
	c.on_hero.erase("to_show")
	h.skill(1)
	form._process(0.0)
	_say(_shown(form) == [false, true, false] and String(h.player.current_animation).contains("@1"), "Pulverize: the bear, his clip %s" % h.player.current_animation)
	var skel: Skeleton3D = form.skeleton()
	var worn: Skeleton3D = form.bodies[HeroStates.BEAR].find_children("*", "Skeleton3D", true, false)[0]
	h.player.advance(0.3)
	skel.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	var off := 0.0
	for b in skel.get_bone_count():
		var o := worn.find_bone(skel.get_bone_name(b))
		if o >= 0:
			off = maxf(off, worn.get_bone_pose_position(o).distance_to(skel.get_bone_pose_position(b)))
	_say(worn.get_bone_count() == skel.get_bone_count() and off < 0.001, "on all of his %d bones, apart by %.4f" % [skel.get_bone_count(), off])
	_say(absf(form.bodies[HeroStates.BEAR].transform.basis.x.length() - 1.1) < 0.001, "a bear is 1.1 times his size")
	var shows: Array = c.on_hero.get("to_show", []).map(func(x): return x.name) + c.on_hero.get("shows", {}).keys()
	_say(shows.any(func(n): return String(n).begins_with("fx")), "the change is shown: %s" % [shows])
	_say(int(h.evade_use.get("anim", 0)) != evade_was and h.player.has_animation("evade@1"), "his evade is a bear's: %s, a man's %s" % [st.sno_name(int(h.evade_use.get("anim", 0))), st.sno_name(evade_was)])
	_go(4.0)
	form._process(0.0)
	_say(c.forms.form == HeroStates.BEAR and String(h.player.current_animation) == "idle@1", "after it he stands as a bear (%s)" % h.player.current_animation)
	h.moving = true
	h._play("run")
	_say(String(h.player.current_animation) == "run@1" and not form.sounds("run@1").is_empty(), "and runs as one")
	h.moving = false
	h._play("idle")
	# one for any form does not change it
	h.skill(3)
	form._process(0.0)
	_say(_shown(form) == [false, true, false], "Cyclone Armor: still a bear (%s)" % h.player.current_animation)
	_go(4.0)
	h.skill(2)
	form._process(0.0)
	_say(_shown(form) == [false, false, true] and String(h.player.current_animation).contains("@2"), "Shred: the wolf (%s)" % h.player.current_animation)
	_go(4.0)
	# a cutscene's stage
	var stage := Node3D.new()
	add_child(stage)
	h.remove_child(model)
	stage.add_child(model)
	form._process(0.0)
	_say(_shown(form) == [true, false, false], "on a cutscene's stage a human")
	stage.remove_child(model)
	h.add_child(model)
	form._process(0.0)
	_say(_shown(form) == [false, false, true], "and a wolf again in play")
	h.skill(0)
	form._process(0.0)
	_say(_shown(form) == [true, false, false] and not String(h.player.current_animation).contains("@") and is_equal_approx(form.own_body().transform.basis.x.length(), 1.0)
		and int(h.evade_use.get("anim", 0)) == evade_was, "a tornado: a human again, of his own size and evade (%s)" % h.player.current_animation)
	_go(4.0)
	hero = was
	c.attach(arena, was)
	h.queue_free()
