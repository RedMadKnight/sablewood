# The body a druid takes: the bear or the wolf in place of the man while hero_states.gd says he is in that form.
#
# From the game:
#   the bodies        the class's base appearance (druM_base00, druF_base00) holds all three on one skeleton; which part is whose say the bits of
#                     ptAppearanceMaterials[].ptSOAs[].dwFlags (native form_glb, core/src/game/model_export.h PART_OF_...);
#   the clips         the actor's own anim sets with ptWeaponClasses 23 (dru_werebear_...) and 24 (dru_werewolf_...): his stand, run, stun and
#                     evade, and one for each skill that may be used in that form;
#   the change        the effect groups druid_shapeshift_<form>_outro of the one he leaves and ..._intro of the one he takes, each flDuration
#                     long, with their sounds (Play_Skill_Druid_Transform_1P). No record names them: the game's program does, by the form;
#   the size          GlobalData.flShapeshiftFormScaleBonus, by the form.
# HYPOTHESIS: the body changes at once, as the skill begins (the groups fade a man's parts by "Druid Human Form Alpha" over a third of a
#   second, which is not done); what he holds is not seen in a form; in a cutscene he is a man.
# NOT DONE: the other looks of the bear and the wolf (uberbear, uberwolf; skins of the shop).
extends Node

const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const HeroStates = preload("res://viewer/hero_states.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const ClipSound = preload("res://viewer/clip_sound.gd")
const StepSound = preload("res://viewer/step_sound.gd")
const PoseFollower = preload("res://viewer/pose_follower.gd")
const MonsterCasts = preload("res://viewer/monster_casts.gd")
const Combat = preload("res://viewer/combat.gd")
const Lamps = preload("res://viewer/lamps.gd")

const CLASSES := {HeroStates.BEAR: 23, HeroStates.WOLF: 24}
const NAMES := {HeroStates.HUMAN: "human", HeroStates.BEAR: "werebear", HeroStates.WOLF: "werewolf"}
const KEYS := {"AnimKey_Neutral": "idle", "AnimKey_Run": "run", Combat.KEY_STUNNED: "stunned"}
const GROUPS := 14                       # the kind of an EffectGroupDefinition
const BY_CLIP := ["anim", "anim_set", "weapon_classes", "hit_at", "recover", "cancel", "clip_length", "swing_effect", "alternates", "permutations", "phased"]      # what a use has of its clip (combat.gd _with_clip)
const LOOPS := ["idle", "run", "stunned"]

static var _groups := {}                 # "werebear_intro" -> {"group", "seconds", "sounds"}

var storage
var hero: Node3D
var actor := -1
var appearance := -1
var run := Callable()                    # Game.run
var view = null                          # scenes.gd, for the sounds
var hands := Callable()                  # the classes of what he holds

var shown := HeroStates.NO_FORM          # the form whose body is seen
var bodies := {}                         # form -> its node
var _clips := {}                         # form -> {name -> true} of his player's "<name>@<form>"
var _uses := {}                          # form -> {power -> BY_CLIP of its use there}
var _evades := {}                        # form -> its evade's clip (hero.gd take_evade)
var _evade_own := {}                     # his own, kept while he is in a form
var _sounds := {}                        # "<name>@<form>" -> {"events", "tables"}
var _read_for := {}                      # form -> [the hands, the powers] its clips were read for
var _asked := false
var _was := HeroStates.NO_FORM


## Whether an actor has such bodies: an anim set for a form's class.
static func has(fight, of_actor: int) -> bool:
	for id in fight.anim_sets(of_actor):
		for c in fight._rec(id).get("ptWeaponClasses", []):
			if int(c) in CLASSES.values():
				return true
	return false


static func mark(name: String, form: int) -> String:
	return "%s@%d" % [name, form]


func setup(p_storage, p_hero: Node3D, p_actor: int, p_appearance: int, p_run: Callable, p_view, p_hands: Callable) -> void:
	storage = p_storage
	hero = p_hero
	actor = p_actor
	appearance = p_appearance
	run = p_run
	view = p_view
	hands = p_hands
	hero.in_form = self


func now() -> int:
	var c = hero.combat
	return int(c.forms.form) if c != null and Rules.flag("fight.form_bodies", true) and storage.has_method("form_glb") else HeroStates.NO_FORM


func _process(_dt: float) -> void:
	if hero == null or not is_instance_valid(hero) or hero.model == null or hero.combat == null:
		return
	var form := now()
	if form != HeroStates.NO_FORM:
		_ask()
	change(form)
	_keep()


# ---- read on the worker: a form at a time, so that others who read come in between ---------------

func _ask() -> void:
	if _asked or not run.is_valid():
		return
	var powers := []
	for u in hero.skills:
		if u is Dictionary and int(u.get("power", 0)) > 0:
			powers.append(int(u.power))
	var of := [hands.call() if hands.is_valid() else [0], powers]
	var late := CLASSES.keys().filter(func(f): return _read_for.get(f) != of)
	var skel := skeleton() if not late.is_empty() else null
	if skel == null:
		return
	var form: int = now() if now() in late else late[0]
	var path: NodePath = hero.model.get_path_to(skel)
	var bones := ClipAnim.bones_of(skel)
	var with_body := not bodies.has(form)
	_asked = true
	var taken: bool = run.call(func(): return read(storage, actor, appearance, form, of[0], powers, path, bones, with_body), func(got):
		_asked = false
		_read_for[form] = of
		take(got))
	if not taken:      # (the worker is busy)
		_asked = false


## {"form", "path", "body": its nodes, "anims": {name: Animation}, "uses", "evade", "sounds", "steps", "groups"}.
static func read(st, of_actor: int, app: int, form: int, held: Array, powers: Array, path: NodePath, bones: Dictionary, with_body := true) -> Dictionary:
	var fight := Combat.new(st)
	var basic: Dictionary = fight.hero_attack(of_actor, held)
	var classes: Array = [CLASSES[form]] + held
	var one := {"form": form, "path": path, "groups": _read_groups(st), "body": null, "anims": {}, "uses": {}, "evade": {}, "sounds": {}, "steps": {}}
	if with_body:
		var glb: PackedByteArray = st.form_glb(app, 0, form)
		one.body = HeroBody.scene_of(glb) if not glb.is_empty() else null
		if one.body == null:
			return one
	var ids := {}
	var of: Dictionary = fight.held_clips(of_actor, KEYS.keys(), [CLASSES[form]], bool(basic.get("female", false)))
	for key in of:
		ids[KEYS[key]] = int(of[key])
		_add(one, KEYS[key], st.animation_clip(int(of[key]), app), path, bones)
	one.evade = fight.hero_evade(of_actor, app, classes)
	if not one.evade.is_empty():
		ids["evade"] = int(one.evade.use.anim)
		_add(one, "evade", one.evade, path, bones)
	for pw in [int(basic.get("power", -1))] + powers:
		var use: Dictionary = basic if pw == int(basic.get("power", -1)) else fight.hero_skill(of_actor, pw, 0, held)
		var own := HeroStates.form_of(use)
		if use.is_empty() or (own != HeroStates.NO_FORM and own != form):
			continue
		var there: Dictionary = fight._with_clip(of_actor, use.duplicate(), classes)
		if not (there.get("weapon_classes", []) as Array).any(func(x): return int(x) == CLASSES[form]):
			continue      # no clip of that form
		var kept := {}
		for k in BY_CLIP:
			if there.has(k):
				kept[k] = there[k]
		one.uses[pw] = kept
		ids["power%d" % pw] = int(there.anim)
		_add(one, "power%d" % pw, st.animation_clip(int(there.anim), app), path, bones)
	var heard: Dictionary = ClipSound.read(st, of_actor, ids)
	for k in heard.clips:
		one.sounds[mark(k, form)] = {"events": heard.clips[k], "tables": heard.tables}
	var gaits := {}
	for k in ["idle", "run"]:
		if ids.has(k):
			gaits[mark(k, form)] = ids[k]
	one.steps = StepSound.read(st, of_actor, gaits)
	return one


static func _add(one: Dictionary, name: String, clip: Dictionary, path: NodePath, bones: Dictionary) -> void:
	if clip.is_empty():
		return
	var anim: Animation = ClipAnim.build_for(clip, path, bones)[0]
	anim.loop_mode = Animation.LOOP_LINEAR if name in LOOPS else Animation.LOOP_NONE
	one.anims[name] = anim


static func _read_groups(st) -> Dictionary:
	if _groups.is_empty():
		var by := {}
		for e in st.toc_entries(GROUPS):
			by[String(e.name)] = int(e.id)
		var got := {}
		for form in NAMES:
			for part in ["intro", "outro"]:
				var id := int(by.get("druid_shapeshift_%s_%s" % [NAMES[form], part], -1))
				if id <= 0:
					continue
				var events := []
				ClipSound._group_events(st, id, 0.0, 0, events)
				var rec = JSON.parse_string(st.record_json(id))
				got["%s_%s" % [NAMES[form], part]] = {"group": id, "seconds": float(rec.get("flDuration", 0.0)) if rec is Dictionary else 0.0,
					"sounds": events.filter(func(e): return int(e.sound) > 0 and (int(e.who) == 0 or (int(e.who) & ClipSound.WHO_OWN) != 0)).map(func(e): return int(e.sound))}
		_groups = got
	return _groups


# ---- on the main thread -------------------------------------------------------------------------

func skeleton() -> Skeleton3D:
	var found: Array = hero.model.find_children("*", "Skeleton3D", true, false)
	return found[0] if not found.is_empty() else null


## The body he was given: the first of his model's children with bones.
func own_body() -> Node3D:
	for c in hero.model.get_children():
		if c is Node3D and not bodies.values().has(c) and not c.find_children("*", "Skeleton3D", true, false).is_empty():
			return c
	return null


func take(one) -> void:
	if not (one is Dictionary) or hero == null or hero.player == null:
		return
	var form: int = one.form
	var skel := skeleton()
	var was := own_body()
	if skel == null or was == null or hero.model.get_path_to(skel) != one.path:      # (he was dressed anew meanwhile: read again)
		_read_for.erase(form)
		if one.body != null:
			one.body.free()
		return
	if one.body == null and not bodies.has(form):
		return
	var back := shown
	change(HeroStates.HUMAN)      # (nothing of what is taken away plays)
	if one.body != null:
		var body: Node3D = one.body
		body.name = "Form_%s" % NAMES[form]
		body.visible = false
		hero.model.add_child(body)
		HeroBody._soft_cutouts(body)
		for own in body.find_children("*", "Skeleton3D", true, false):
			var follow := PoseFollower.new()
			body.add_child(follow)
			follow.setup(skel, own)
		Lamps.mark(body, Lamps.HEROES)
		bodies[form] = body
	var lib: AnimationLibrary = hero.player.get_animation_library("")
	hero._drop_clips((_clips.get(form, {}) as Dictionary).keys().filter(func(k): return lib.has_animation(k)))
	_clips[form] = {}
	for name in one.anims:
		lib.add_animation(mark(name, form), one.anims[name])
		_clips[form][mark(name, form)] = true
	_uses[form] = one.uses
	_evades[form] = one.evade
	_sounds.merge(one.sounds, true)
	if view != null and view.step_sound != null and is_instance_valid(view.step_sound):
		(view.step_sound.data.get_or_add("clips", {}) as Dictionary).merge(one.steps.clips, true)
		(view.step_sound.data.get_or_add("sound_tables", {}) as Dictionary).merge(one.steps.sound_tables, true)
	if view != null and view.clip_sound != null and is_instance_valid(view.clip_sound):
		for g in (one.groups as Dictionary).values():
			view.clip_sound.warm(g.sounds)
	print("form: the %s's body and clips %s" % [NAMES[form], (_clips[form] as Dictionary).keys()])
	if back != HeroStates.HUMAN:
		change(back)


## Puts on the body of `form`, when it has been read. Called each frame, and by hero.gd as a skill begins.
func change(form: int) -> void:
	var from := _was
	_was = form
	if from != form and from != HeroStates.NO_FORM and form != HeroStates.NO_FORM:
		_show_change(from, form)
	var to: int = form if bodies.has(form) else HeroStates.HUMAN
	if to == shown or (to == HeroStates.HUMAN and shown == HeroStates.NO_FORM):
		return
	if shown == HeroStates.NO_FORM or shown == HeroStates.HUMAN:
		_evade_own = {"use": hero.evade_use, "way": hero._evade_way}
	shown = to
	var ev: Dictionary = _evades.get(to, {})
	if not ev.is_empty():
		hero.take_evade(ev)
	elif not _evade_own.is_empty():
		hero.evade_use = _evade_own.use
		hero._evade_way = _evade_own.way
	_keep()
	if hero.attacking <= 0.0 and not hero.down and hero.evading <= 0.0:
		hero._play("run" if hero.moving else "idle")


# What he wears may be made anew at any time (inventory_look.gd redress) and a cutscene takes his model to its stage.
func _keep() -> void:
	var on_stage: bool = hero.model.get_parent() != hero
	var beast: bool = bodies.has(shown) and not on_stage
	for form in bodies:
		(bodies[form] as Node3D).visible = beast and form == shown
	if bodies.is_empty():
		return
	var own := own_body()
	if own == null:
		return
	var size := 1.0 + (scale_bonus(storage, shown) if beast else 0.0)
	if own.visible == beast:
		own.visible = not beast
	if absf(own.transform.basis.x.length() - size) > 1e-4:      # (his own too: what is shown at his hardpoints goes by its bones)
		own.transform = Transform3D(own.transform.basis.orthonormalized().scaled(Vector3.ONE * size), own.transform.origin)
	if beast:
		(bodies[shown] as Node3D).transform = own.transform


static func scale_bonus(st, form: int) -> float:
	var by: Array = Globals.list(st, "flShapeshiftFormScaleBonus")
	return float(by[form]) if form >= 0 and form < by.size() else 0.0


func _show_change(from: int, to: int) -> void:
	for g in [_groups.get(String(NAMES[from]) + "_outro", {}), _groups.get(String(NAMES[to]) + "_intro", {})]:
		if (g as Dictionary).is_empty():
			continue
		MonsterCasts.impact(hero.combat.on_hero, int(g.group), float(g.seconds))
		if view != null and view.get("clip_sound") != null and is_instance_valid(view.clip_sound) and not view.clip_sound.muted:
			for s in g.sounds:
				view.clip_sound._play(s, hero.position, "the change to the %s" % NAMES[to])


# ---- asked by hero.gd ---------------------------------------------------------------------------

## The clip's name in the form whose body he has.
func clip(name: String) -> String:
	var there := mark(name, shown)
	return there if (_clips.get(shown, {}) as Dictionary).has(there) else name


## A use and its clip as they are in the form he is in now: [use, clip].
func of(use: Dictionary, name: String) -> Array:
	change(now())
	var power := int(use.get("power", -1))
	var there = (_uses.get(shown, {}) as Dictionary).get(power)
	if there == null:
		return [use, name]
	var out := use.duplicate()
	out.merge(there, true)
	return [out, mark("power%d" % power, shown)]


func sounds(name: String) -> Dictionary:
	return _sounds.get(name, {})
