extends Node
# A fight to look at, in the play scene (prologue.tscn): the hero is walked to the nearest
# monster and fights it with his basic attack and the bar's skills, while pictures of the
# window are saved at set moments. For checks; nothing here is part of the game's rules.
#
#   Godot --path <repo> res://viewer/prologue.tscn -- --game=... --defs=... --igc=0
#       --fight-look=<folder>[,<monster actor SNO>] [--hero-life=<n>] [--actor=<class actor>]
#       --quit-after=<s>
#
# Any class (the scene's --actor) and any monster: without an SNO the nearest living monster of
# the scene (combat.gd monster(): an actor with ptMonsterData that is no person).
# Pictures (<folder>/<nn>_<moment>.png, full size):
#   first_hit        a monster's blow has landed (combat.hero_hurt)
#   orb              the resource globe part-filled (hero.resource between none and all)
#   skill_cooldown   a bar skill with a cooldown was used: its icon is dimmed (hud.gd)
#   kill             a monster fell (combat.killed); the log has loot.gd's line when it left something
#   death            the hero fell (combat.hero_died); death_later: 1.5 s after, with the clip he plays in the log
#   return           he stands again (combat.hero_revived)
# After the first kill the hero's life is set to --hero-life (default 1) so the next monster
# fells him. With no monster left to do it within FORCE_FALL s, the fall is started by hand and
# the log says so ("forced").
# Before the fight the hero is given the experience of one level through combat.gain (the real
# path), because the bar's skills open at level 2 (stats.gd skills).

const REPATH := 0.5       # s between two walks to the monster
const PRESS := 0.7        # s between two presses
const FAR := 150.0        # m: monsters farther than this are not walked to
const FORCE_FALL := 25.0  # s after the first kill before the fall is forced
const DEATH_AFTER := 1.5  # s from the fall to the second picture of it
const SHOT_DELAY := 0.25  # s from the moment to its picture, so the frame shows it

var view = null
var folder := ""
var monster_sno := -1
var low_life := 1.0

var _n := 0
var _taken := {}
var _walk_t := 0.0
var _press_t := 0.0
var _press_n := 0
var _kills := 0
var _since_kill := -1.0
var _levelled := false
var _said_none := false


const Ragdoll = preload("res://viewer/ragdoll.gd")


func _ready() -> void:
	# --fight-look-joints-both: the bodies that fall take the record's joints and plain pins in
	# turn (ragdoll.gd `alternate`), each reported 2.5 s after its death
	Ragdoll.report = true   # the look run always has ragdoll.gd say what it starts
	# --fight-look-hero-ragdoll: the hero falls by physics (fight.hero_ragdoll is off by default)
	if "--fight-look-hero-ragdoll" in OS.get_cmdline_user_args():
		Ragdoll.hero_check = true
		print("fight look: the hero falls by physics (--fight-look-hero-ragdoll)")
	# --fight-look-mass-ratio=N: no body of a ragdoll lighter than its heaviest divided by N
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fight-look-mass-ratio="):
			Ragdoll.mass_ratio = float(arg.get_slice("=", 1))
			print("fight look: ragdoll mass ratio at most %.0f" % Ragdoll.mass_ratio)
	# --fight-look-joints-record: every body takes the record's joints, whatever the rule says
	if "--fight-look-joints-record" in OS.get_cmdline_user_args():
		Ragdoll.joints = 0
		print("fight look: every body with the record's joints (--fight-look-joints-record)")
	if "--fight-look-joints-both" in OS.get_cmdline_user_args():
		Ragdoll.alternate = true
		print("fight look: joints by the record and pins in turn (--fight-look-joints-both)")
	if "--fight-look-dot" in OS.get_cmdline_user_args():
		_dot_look()
		return
	if "--fight-look-stun" in OS.get_cmdline_user_args():
		_stun_look()
	if "--fight-look-states" in OS.get_cmdline_user_args():
		_states_look()
	if "--fight-look-tips" in OS.get_cmdline_user_args():
		_tips_look()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fight-look-tint="):
			_tint_look(arg.trim_prefix("--fight-look-tint=").split(",", false))
			return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fight-look-moves="):
			_moves_look(arg.trim_prefix("--fight-look-moves=").split(",", false))
			return
	if "--fight-look-evade" in OS.get_cmdline_user_args():
		_evade_look()
		return
	if "--fight-look-second" in OS.get_cmdline_user_args():
		_second_look()
		return
	if "--fight-look-resource" in OS.get_cmdline_user_args():
		_resource_look()
	DirAccess.make_dir_recursive_absolute(folder)
	print("fight look: pictures to %s, monster %s, low life %.0f" % [folder, monster_sno if monster_sno > 0 else "any", low_life])
	_mem("start")


# What the run holds, for the log: Godot's own memory, its objects, nodes and resources, the
# renderer's textures and buffers, and the machine's free memory (the native module's own
# allocations are in none of Godot's counts: the process's size is watched from outside).
const MEM_EVERY := 20.0   # s between the counts
var _mem_t := 0.0
func _mem(moment: String) -> void:
	var mb := 1024.0 * 1024.0
	var info: Dictionary = OS.get_memory_info()
	print("fight look: memory at %s (%.0f s of the run): static %.0f MB (peak %.0f), objects %d, nodes %d, resources %d, orphan nodes %d, textures %.0f MB, buffers %.0f MB, video %.0f MB; the machine has %.0f MB free of %.0f; ambient actors %d" % [
		moment, Time.get_ticks_msec() / 1000.0, OS.get_static_memory_usage() / mb, OS.get_static_memory_peak_usage() / mb,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / mb, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / mb,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mb, float(info.get("available", 0)) / mb, float(info.get("physical", 0)) / mb,
		(view.ambient.actors as Array).size() if view != null and view.get("ambient") != null and view.ambient != null else -1])


func _exit_tree() -> void:
	_mem("the end")
	# reads on the main thread beside the worker's job: none is right (game.gd counts them, by the place in the scripts)
	var places: Dictionary = Game._beside_worker
	var all := 0
	for k in places:
		all += int(places[k])
	print("check: %s the full game: %d reads beside the worker, from %d places" % ["ok  " if all == 0 else "FAIL", all, places.size()])
	for k in places:
		print("check:       %5d  %s" % [int(places[k]), k])


const BODY_VIEW := 7.0   # m: a body's picture is taken from here


# A lamp over a node for a few seconds, so a body in the dark shows in its picture.
func _lamp(node) -> void:
	if not is_instance_valid(node):
		return
	var lamp := OmniLight3D.new()
	lamp.light_energy = 1.2
	lamp.omni_range = 14.0
	lamp.top_level = true
	(node as Node).add_child(lamp)
	lamp.global_position = (node as Node3D).global_position + Vector3(0, 5, 0)
	get_tree().create_timer(4.0).timeout.connect(func():
		if is_instance_valid(lamp):
			lamp.queue_free())


func _shot(moment: String) -> void:
	if _taken.has(moment):
		return
	_taken[moment] = true
	var nth := _n
	_n += 1
	await get_tree().create_timer(SHOT_DELAY).timeout
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%02d_%s.png" % [folder, nth, moment]
	img.save_png(path)
	var hero = view.hero
	print("fight look: picture %s (hero life %.0f of %.0f, resource %.0f of %.0f, level %d, experience %d)" % [path,
		float(hero.life), float(hero.life_max), float(hero.resource), float(hero.resource_max), int(hero.level), int(hero.experience)])


func _connect(fight) -> void:
	if fight.hero_hurt.is_connected(_on_hurt):
		return
	fight.hero_hurt.connect(_on_hurt)
	fight.killed.connect(_on_killed)
	# the fall: one picture as it begins and one DEATH_AFTER s later, when the clip has played
	fight.hero_died.connect(func():
		_falls += 1
		var nth_fall := _falls
		_shot("death" if nth_fall == 1 else "death_%d" % nth_fall)
		if nth_fall > 1:
			get_tree().create_timer(2.5).timeout.connect(func():
				if view.hero != null and view.hero.get("model") != null and is_instance_valid(view.hero.model):
					_bodies_report({"node": view.hero.model, "actor": 0})
					_lamp(view.hero.model)
					_shot("death_later_%d" % nth_fall))
			return
		var hero = view.hero
		var pl = hero.get("player")
		print("fight look: at the fall the hero plays \"%s\" (has a death clip: %s, length %.2f s)" % [pl.current_animation if pl != null else "",
			pl != null and pl.has_animation("death"), pl.get_animation("death").length if pl != null and pl.has_animation("death") else 0.0])
		await get_tree().create_timer(DEATH_AFTER - SHOT_DELAY).timeout
		print("fight look: %.1f s after the fall he plays \"%s\" at %.2f s, down %s" % [DEATH_AFTER, pl.current_animation if pl != null else "",
			pl.current_animation_position if pl != null and pl.current_animation != "" else -1.0, hero.down])
		if hero.get("model") != null and is_instance_valid(hero.model):
			_bodies_report({"node": hero.model, "actor": 0})   # his solids, when he fell by physics
			# every skeleton of his body: its bones' highest point over his feet as it stands now
			# (a part's own skeleton follows the base; the base's own poses here are the clip's,
			# physics' are there only as it updates), its shown meshes, what follows it
			var si := 0
			for sk in (hero.model as Node).find_children("*", "Skeleton3D", true, false):
				var s3: Skeleton3D = sk
				var top := -INF
				for b in s3.get_bone_count():
					top = maxf(top, (s3.global_transform * s3.get_bone_global_pose(b).origin).y)
				var shown := 0
				for m in (hero.model as Node).find_children("*", "MeshInstance3D", true, false):
					if (m as MeshInstance3D).is_visible_in_tree() and (m as MeshInstance3D).get_node_or_null((m as MeshInstance3D).skeleton) == s3:
						shown += 1
				var kids := []
				for c in s3.get_children():
					if not (c is MeshInstance3D):
						kids.append(c.get_class() if c.get_script() == null else String(c.get_script().resource_path).get_file())
				var sibs := []
				for c in s3.get_parent().get_children():
					if c.get_script() != null:
						sibs.append(String(c.get_script().resource_path).get_file())
				print("fight look: hero skeleton %d (%s): %d bones, the highest %.2f m over his feet, %d shown meshes on it, has bodies: %s, children %s, scripts beside it %s, show_rest_only %s" % [si, str(s3.get_path()).right(60),
					s3.get_bone_count(), top - (hero.model as Node3D).global_position.y, shown, not s3.find_children("*", "PhysicalBone3D", true, false).is_empty(), str(kids), str(sibs), s3.show_rest_only])
				si += 1
			_lamp(hero.model)
			if hero.camera != null and "distance" in hero.camera:
				hero.camera.distance = minf(float(hero.camera.distance), BODY_VIEW)
		_shot("death_later"))
	fight.hero_revived.connect(func():
		_cam_home()   # the play's own view again: he is seen whole as he stands and fights on
		_shot("return")
		_returns += 1
		var nth_return := _returns
		var was: Vector3 = view.hero.position
		# 4 s on: is he himself again (his clips, his way, no solids left)? Then, once, his life
		# is set low so he falls a second time
		get_tree().create_timer(4.0).timeout.connect(func():
			var h = view.hero
			if h == null or h.get("model") == null or not is_instance_valid(h.model):
				return
			print("fight look: 4 s after return %d the hero plays \"%s\" (playing %s), went %.1f m, down %s, simulators %d, solids %d, held attachments %d" % [nth_return,
				h.player.current_animation if h.get("player") != null else "", h.player.is_playing() if h.get("player") != null else false, h.position.distance_to(was), h.down,
				(h.model as Node).find_children("*", "PhysicalBoneSimulator3D", true, false).filter(func(n): return n.get_meta("own", false)).size(),
				(h.model as Node).find_children("*", "PhysicalBone3D", true, false).size(),
				(h.model as Node).find_children("*", "BoneAttachment3D", true, false).size()])
			# from 3 m, lit: what he holds in his hands
			if h.get("camera") != null and "distance" in h.camera:
				h.camera.distance = 3.0
				h.look_offset = Vector3(0, 0, 1.0)   # his middle: the play's own offset aims past him from so near
			_lamp(h.model)
			_shot("return_later_%d" % nth_return)
			get_tree().create_timer(SHOT_DELAY + 0.3).timeout.connect(_cam_home)
			if nth_return == 1:
				h.life = 1.0
				print("fight look: the hero's life set to 1 for a second fall"))
		await get_tree().create_timer(0.5).timeout
		var hero = view.hero
		if hero != null and hero.get("model") != null and is_instance_valid(hero.model):
			print("fight look: 0.5 s after his return the hero has %d solids under physics and plays \"%s\"" % [
				(hero.model as Node).find_children("*", "PhysicalBone3D", true, false).size(), hero.player.current_animation if hero.get("player") != null else ""]))


func _on_hurt(_damage: float, _by: Dictionary) -> void:
	_shot("first_hit")


func _on_killed(a: Dictionary) -> void:
	_kills += 1
	print("fight look: kill %d (%d)" % [_kills, int(a.get("actor", -1))])
	_shot("kill")
	# every monster's body, 2.5 s on: where physics has put its solids, and its picture
	if float(a.get("life_max", 0.0)) > 0.0 and _fallen_shot:
		var nth := _kills
		get_tree().create_timer(2.5).timeout.connect(func():
			_bodies_report(a)
			if nth <= 4:
				_watch = a.get("node")
				get_tree().create_timer(0.4).timeout.connect(func():
					_shot("body_%d" % nth)
					get_tree().create_timer(SHOT_DELAY + 0.3).timeout.connect(_cam_home)))
	# a monster's body once physics has laid it down
	if float(a.get("life_max", 0.0)) > 0.0 and not _fallen_shot:
		_fallen_shot = true
		# the camera on the body, near, until the picture is taken
		var hero = view.hero
		var off: Vector3 = hero.look_offset
		var far: float = float(hero.camera.distance) if hero.camera != null else -1.0
		_watch = a.get("node")
		if far > 0.0:
			hero.camera.distance = minf(far, BODY_VIEW)   # never farther than the play's own view
		_lamp(a.get("node"))
		get_tree().create_timer(2.5).timeout.connect(func():
			_model_report(a, "2.5 s after its death")
			_bodies_report(a)
			_shot("body_fallen")
			get_tree().create_timer(SHOT_DELAY + 0.3).timeout.connect(func():
				_cam_home()))
	if _kills == 1:
		_since_kill = 0.0
		view.hero.life = minf(low_life, float(view.hero.life))


const CLICK_FAR := 25.0    # m: a click is tried on a monster nearer than this
const CLICK_WAIT := 15.0   # s the click's run and blows may take
const CLICK_NEAR := 3.0    # m: a hero whose attack reaches farther is clicked from beyond this
const STAND_OFF := 6.0     # m from a thing or a door the run puts the hero before the click on it
const SETTLE := 1.5        # s the camera is given after the hero is put somewhere
var _click_from := Vector3.ZERO
var _click_in_reach := false
var _jobs: Array = []      # [{kind "thing"|"door", a}] the clicks on things still to try
var _job := {}
var _job_t := 0.0
var _back := Vector3.ZERO
var _idle_t := 0.0
var _things_done := false
var _fallen_shot := false
var _returns := 0
var _falls := 0
var _watch = null          # the node the camera is kept on
var _home_set := false     # the play's own camera, noted before the first picture moves it
var _home_off := Vector3.ZERO
var _home_far := -1.0


# The camera as the play had it: on the hero, at its own distance.
func _cam_home() -> void:
	_watch = null
	if not _home_set or view == null or view.hero == null:
		return
	view.hero.look_offset = _home_off
	if _home_far > 0.0 and view.hero.camera != null and "distance" in view.hero.camera:
		view.hero.camera.distance = _home_far
var _watch_off := Vector3.ZERO


# Where physics has put a body's solids: how many, and their heights over the actor's feet.
func _bodies_report(a: Dictionary) -> void:
	if not is_instance_valid(a.get("node")):
		return
	var node: Node3D = a.node
	var low := INF
	var high := -INF
	var far := 0.0
	var n := 0
	for pb in node.find_children("*", "PhysicalBone3D", true, false):
		var p: Vector3 = (pb as Node3D).global_position - node.global_position
		low = minf(low, p.y)
		high = maxf(high, p.y)
		far = maxf(far, Vector2(p.x, p.z).length())
		n += 1
	print("fight look: %d: %d solids under physics, %.2f to %.2f m over its feet, the farthest %.2f m aside" % [int(a.get("actor", -1)), n, low, high, far])
	# does the skeleton take the bodies' places? Read as the skeleton finishes an update (a
	# modifier's poses are there only then): one bone's place against its body's
	var skels := node.find_children("*", "Skeleton3D", true, false)
	var bodies := node.find_children("*", "PhysicalBone3D", true, false)
	if skels.is_empty() or bodies.is_empty():
		return
	var pb0: PhysicalBone3D = bodies[0]
	var skel := pb0.get_parent().get_parent() as Skeleton3D   # the one the bodies hold
	if skel == null:
		return
	var actor := int(a.get("actor", -1))
	var heard := [false]
	var hear := func():
		if heard[0] or not is_instance_valid(pb0):
			return
		heard[0] = true
		# every bone that has a body: how far it stands from it
		var worst := 0.0
		var parts := []
		for pbn in bodies:
			if not is_instance_valid(pbn):
				continue
			var pbb: PhysicalBone3D = pbn
			var at: Vector3 = skel.global_transform * skel.get_bone_global_pose(pbb.get_bone_id()).origin
			var gap := at.distance_to(pbb.global_position)
			worst = maxf(worst, gap)
			# the bone's pose now against its pose at rest (in the skeleton's space)
			var now: Transform3D = skel.get_bone_global_pose(pbb.get_bone_id())
			var rest: Transform3D = skel.get_bone_global_rest(pbb.get_bone_id())
			if parts.size() < 8:
				parts.append("bone %d %.2f m off its body, %.2f m over the feet, %.2f m and %.0f degrees off its rest" % [pbb.get_bone_id(), gap, at.y - node.global_position.y,
					now.origin.distance_to(rest.origin), rad_to_deg(now.basis.get_rotation_quaternion().angle_to(rest.basis.get_rotation_quaternion()))])
		print("fight look: %d: the skeleton updated; of %d bones with bodies the farthest from its body is %.2f m off (%s); skeletons under the node: %d" % [actor, bodies.size(), worst, ", ".join(parts), skels.size()])
		# the meshes shown: which skeleton each is bound to, and how many of its skin's binds
		for m in node.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = m
			if not mi.is_visible_in_tree():
				continue
			var bound: Node = mi.get_node_or_null(mi.skeleton)
			print("fight look: %d:   mesh %s shown: skin %s (%d binds, the first bind's bone %d named \"%s\"), its skeleton path \"%s\" under parent %s (%s) leads to the skeleton with the bodies: %s; the bodies are %s" % [actor, mi.name, mi.skin != null,
				mi.skin.get_bind_count() if mi.skin != null else 0, mi.skin.get_bind_bone(0) if mi.skin != null and mi.skin.get_bind_count() > 0 else -1,
				str(mi.skin.get_bind_name(0)) if mi.skin != null and mi.skin.get_bind_count() > 0 else "", str(mi.skeleton), mi.get_parent().name, mi.get_parent().get_class(), bound == skel, pb0.get_class()])
			# is it drawn at all, and where does its skin put it: each bind's bone pose times the
			# bind, set on the mesh's own box, gives the box of the skinned mesh in the world
			var mat: Material = mi.get_active_material(0) if mi.mesh != null and mi.mesh.get_surface_count() > 0 else null
			var alpha := -1.0
			if mat is BaseMaterial3D:
				alpha = (mat as BaseMaterial3D).albedo_color.a
			elif mat is ShaderMaterial:
				for par in ["alpha", "fade", "opacity", "dissolve"]:
					var pv = (mat as ShaderMaterial).get_shader_parameter(par)
					if pv != null:
						alpha = float(pv)
			var own: AABB = mi.get_aabb()
			var lo := Vector3.INF
			var hi := -Vector3.INF
			if mi.skin != null:
				for bi in mi.skin.get_bind_count():
					var bone := mi.skin.get_bind_bone(bi)
					if bone < 0:
						bone = skel.find_bone(mi.skin.get_bind_name(bi))
					if bone < 0 or bone >= skel.get_bone_count():
						continue
					var xf: Transform3D = skel.global_transform * skel.get_bone_global_pose(bone) * mi.skin.get_bind_pose(bi)
					for ci in 8:
						var c: Vector3 = xf * own.get_endpoint(ci)
						lo = lo.min(c)
						hi = hi.max(c)
			var unskinned: AABB = mi.global_transform * own
			print("fight look: %d:   mesh %s drawn? visible %s, transparency %.2f, layers %d, cast %d, material %s (alpha %.2f, -1 unknown), visibility range %.0f to %.0f, cull margin %.1f, custom box %s; its own box in the world %s size %s; by its skin's binds on the bones now the box is %s to %s; the node is at %s" % [actor, mi.name,
				mi.visible, mi.transparency, mi.layers, mi.cast_shadow, mat.get_class() if mat != null else "none", alpha, mi.visibility_range_begin, mi.visibility_range_end, mi.extra_cull_margin,
				str(mi.custom_aabb), str(unskinned.position.snapped(Vector3.ONE * 0.01)), str(unskinned.size.snapped(Vector3.ONE * 0.01)),
				str(lo.snapped(Vector3.ONE * 0.01)), str(hi.snapped(Vector3.ONE * 0.01)), str(node.global_position.snapped(Vector3.ONE * 0.01))])
		var pl = a.get("player")
		if pl != null and is_instance_valid(pl):
			print("fight look: %d:   its clip player: playing %s, clip \"%s\", active %s" % [actor, (pl as AnimationPlayer).is_playing(), (pl as AnimationPlayer).assigned_animation, (pl as AnimationPlayer).active])
	skel.skeleton_updated.connect(hear)
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(skel) and skel.skeleton_updated.is_connected(hear):
			skel.skeleton_updated.disconnect(hear)
		if not heard[0]:
			print("fight look: %d: the skeleton did not update in 1 s" % actor))
var _aggro_was := -1.0   # combat.gd AGGRO before the things stage set it to 0
var _things_tried := {}   # actor SNO -> true: the kinds of things already clicked
var _broken: Array = []   # [{a, t}] the things broken, watched until their pieces are gone
var _cam_far := -1.0      # the camera's distance before the close look at a thing
const NEAR_VIEW := 7.0   # m: the camera's distance for the pictures of a thing breaking
var _back_due := false   # the jobs are over, the hero is still to be put back
var _back_t := 0.0
const CELLS_WAIT := 3.0   # s after a move before the next thing is looked for
var _job_step := 0         # 0 none, 1 put there, waiting, 2 clicked, watched
var _click := 0            # 0 not yet, 1 clicked and watched, 2 over
var _click_t := 0.0
var _click_on := {}
var _click_life := 0.0
var _click_blows := 0


func _target(fight, amb, hero) -> Dictionary:
	var best := {}
	var best_d := FAR
	for a in amb.actors:
		if a.get("dead", false) or a.get("node") == null or (monster_sno > 0 and int(a.get("actor", -1)) != monster_sno):
			continue
		# only actors the fight has met (combat.gd _met): their records are read, nothing is
		# read here on the main thread
		if not fight._met.has(int(a.get("actor", -1))) or fight.monster(int(a.get("actor", -1))).is_empty():
			continue
		var d: float = (a.node as Node3D).position.distance_to(hero.position)
		if d < best_d:
			best_d = d
			best = a
	return best


# The clicks on what is no monster: the nearest thing that breaks (harmable, no life: ambient.gd
# hurt breaks it at once) and the nearest closed door the player may operate, anywhere in the
# scene read so far. The run puts the hero STAND_OFF m from each (its own switch: no walk there,
# the fight's monsters are elsewhere) and clicks on it as the mouse would.
func _things(_hero) -> void:
	# the door first: it stands among houses, where the things that break are; the thing is looked
	# for from there (the scene places a far cell's things only as the hero nears it)
	_jobs = [{"kind": "door", "a": {}}, {"kind": "thing", "a": {}}, {"kind": "thing", "a": {}}]   # two things: of two kinds
	# no monster turns on the hero while the doors and things are tried (they would stand in the pictures)
	if view != null and view.get("combat") != null and view.combat != null:
		_aggro_was = float(view.combat.AGGRO)
		view.combat.AGGRO = 0.0
	# --fight-look-stay: the hero is put nowhere (a run to compare the memory with)
	if "--fight-look-stay" in OS.get_cmdline_user_args():
		_jobs = []
		print("fight look: the hero stays where the fight is (--fight-look-stay)")


# The nearest actor of a kind with a floor to stand on beside it; {} when none. Says why the
# others did not count.
func _find(hero, kind: String) -> Dictionary:
	var amb = view.ambient
	var best := {}
	var best_d := INF
	var count := 0
	# beside a job of the worker no record is read here (ambient.gd life_of reads one): then only
	# the things known to break without a read are counted
	var worker_busy: bool = get_node("/root/Game").busy
	var why := {"hidden": 0, "no player": 0, "no death clip": 0, "held or dead": 0, "no floor beside": 0}
	for b in amb.actors:
		if not is_instance_valid(b.get("node")):
			continue
		var is_it := false
		if kind == "door":
			is_it = b.get("door", false) and not b.get("opened", false) and amb.operable(int(b.actor)) and (b.node as Node3D).visible
		elif b.has("breaks"):
			# a thing whose pieces are another look's (ambient.gd _break): known without a read;
			# the second thing clicked is of another kind than the first
			if _things_tried.has(int(b.get("actor", -1))):
				continue
			# the first thing clicked is one whose pieces have solids (ragdoll.gd): a barrel, not a snow pile
			if _things_tried.is_empty() and not b.has("ragdoll"):
				continue
			is_it = (b.node as Node3D).visible and not b.get("dead", false)
			if not is_it:
				why["hidden"] += 1
		elif not b.get("door", false) and not worker_busy and float(amb.life_of(b)) < 0.0:
			# a thing that is no monster: can a blow land on it (ambient.gd harmable)?
			if not (b.node as Node3D).visible:
				why["hidden"] += 1
			elif b.get("player") == null:
				why["no player"] += 1
			elif not (b.player as AnimationPlayer).has_animation("death"):
				why["no death clip"] += 1
			elif not amb.harmable(b):
				why["held or dead"] += 1
			else:
				is_it = true
		if not is_it:
			continue
		count += 1
		var d: float = (b.node as Node3D).position.distance_to(hero.position)
		if d < best_d:
			if _stand_by(hero, b) != null:
				best_d = d
				best = b
			else:
				why["no floor beside"] += 1
	print("fight look: %d of the scene's %d actors are a %s one can click; nearest with a floor beside it %s%s" % [count, amb.actors.size(), kind,
		("%d, %.1f m off" % [int(best.get("actor", -1)), best_d]) if not best.is_empty() else "none", ("; not counted: %s" % why) if kind == "thing" else ""])
	return best


# A floor STAND_OFF m (or nearer, or farther) from the actor from which the walk grid leads to it;
# for a door, whose body may close the way, a floor on its level is enough.
func _stand_by(hero, a: Dictionary):
	var c: Vector3 = (a.node as Node3D).position
	for strict in [true, false]:
		if not strict and not a.get("door", false):
			break
		for r in [STAND_OFF, STAND_OFF * 0.6, STAND_OFF * 1.5]:
			for i in 12:
				var f = hero.storage.nav_floor(c + Vector3(cos(TAU * i / 12.0) * r, sin(TAU * i / 12.0) * r, 0.25), 0)
				if f == null or absf((f as Vector3).z - c.z) > 1.5:
					continue
				if not strict:
					return f
				var way: PackedVector3Array = hero.storage.nav_path(f, c)
				var l := 0.0
				for k in range(1, way.size()):
					l += way[k].distance_to(way[k - 1])
				if way.size() >= 2 and l <= r * 2.0 + 1.5:
					return f
	return null


func _job_tick(hero, dt: float) -> void:
	if _job_step == 0:
		# a while after the last move (the cells round the hero come in) and with the worker free
		_idle_t += dt
		if _idle_t < CELLS_WAIT:
			return
		_idle_t = 0.0
		_job = _jobs.pop_front()
		if _cam_far > 0.0 and hero.camera != null:
			hero.camera.distance = _cam_far   # far again: the next thing is clicked from afar
		_job.a = _find(hero, _job.kind)
		if (_job.a as Dictionary).is_empty():
			print("fight look: %s click not tried: none to click" % _job.kind)
			return
		var at = _stand_by(hero, _job.a)
		if at == null:
			print("fight look: %s %d: the floor beside it is gone" % [_job.kind, int(_job.a.get("actor", -1))])
			return
		hero.path = PackedVector3Array()
		hero.attack_target = null
		hero.interact_with = null
		hero.position = at
		hero._follow()
		_job_step = 1
		_job_t = 0.0
		_mem("before the hero is put by the %s" % _job.kind)
		print("fight look: the hero put at %s, %.1f m from the %s %d" % [(at as Vector3).snapped(Vector3.ONE * 0.1), (at as Vector3).distance_to((_job.a.node as Node3D).position), _job.kind, int(_job.a.get("actor", -1))])
		return
	_job_t += dt
	var a: Dictionary = _job.a
	if _job_step == 1:
		if _job_t < SETTLE:
			return
		var cam: Camera3D = hero.camera
		var w: Vector3 = hero.up * ((a.node as Node3D).position + Vector3(0, 0, 0.4))
		var s := cam.unproject_position(w)
		if cam.is_position_behind(w) or not get_viewport().get_visible_rect().has_point(s):
			print("fight look: %s click FAIL: it is not on the screen" % _job.kind)
			_job_step = 0
			return
		_click_from = hero.position
		var took: bool = hero.click(s)
		var named: bool = (hero.attack_target != null and is_same(hero.attack_target, a)) if _job.kind == "thing" else (hero.interact_with != null and is_same(hero.interact_with, a)) or a.get("opened", false)
		print("fight look: click on the %s %d at %s: taken %s, it is what the click named: %s" % [_job.kind, int(a.get("actor", -1)), s, took, named])
		_shot("click_" + _job.kind)
		# (near only after the click: from near the thing may be off the screen)
		if _job.kind == "thing" and hero.camera != null and "distance" in hero.camera:
			_cam_far = float(hero.camera.distance)
			hero.camera.distance = minf(_cam_far, NEAR_VIEW)
		_job_step = 2
		_job_t = 0.0
		return
	var done: bool = a.get("dead", false) if _job.kind == "thing" else a.get("opened", false)
	if _job.kind == "door" and int(_job_t / 3.0) != int((_job_t - dt) / 3.0):
		var o: Vector3 = (a.node as Node3D).position
		var iw = hero.interact_with
		print("fight look: door watch %.0f s: hero at %s, door at %s, flat gap %.2f, height gap %.2f, reach to use %.2f (door body %.2f), still sent to it %s, way left %d, moving %s, has an open clip %s" % [_job_t,
			hero.position.snapped(Vector3.ONE * 0.01), o.snapped(Vector3.ONE * 0.01), Vector2(hero.position.x - o.x, hero.position.y - o.y).length(), absf(hero.position.z - o.z),
			float(view.ambient.interact_distance(a)), float(a.get("radius", 0.0)), iw != null and is_same(iw, a), hero.path.size() - hero.path_i, hero.moving,
			a.get("player") != null and (a.player as AnimationPlayer).has_animation("open")])
	if done or _job_t > CLICK_WAIT:
		print("fight look: %s click %s after %.1f s, the hero went %.1f m and stands %.1f m from it" % [_job.kind,
			("ok: it " + ("broke" if _job.kind == "thing" else "opened")) if done else "FAIL", _job_t, hero.position.distance_to(_click_from),
			hero.position.distance_to((a.node as Node3D).position)])
		_shot("after_" + _job.kind)
		if _job.kind == "thing":
			_things_tried[int(a.get("actor", -1))] = true
		if _job.kind == "thing" and done:
			_broken.append({"a": a, "t": 0.0})
			_broken_look(a)
		hero.attack_target = null
		hero.interact_with = null
		_job_step = 0


# What stands where a thing broke, for the log, and its pictures as the pieces fly (0.6 s after
# the blow) and once they lie (2.2 s).
func _broken_look(a: Dictionary) -> void:
	_model_report(a, "as it breaks")
	_watch_off = view.hero.look_offset
	_watch = a.get("node")
	await get_tree().create_timer(0.6 - SHOT_DELAY).timeout
	_model_report(a, "0.6 s into the clip")
	_shot("thing_breaking_%d" % int(a.get("actor", -1)))
	await get_tree().create_timer(1.6).timeout
	_model_report(a, "broken")
	_bodies_report(a)
	# the hero steps away from the pieces (3 m, straight off the thing) so they are seen
	var hero = view.hero
	if hero != null and is_instance_valid(a.get("node")):
		var off: Vector3 = hero.position - (a.node as Node3D).position
		off.z = 0.0
		if off.length() > 0.05:
			var to: Vector3 = hero.position + off.normalized() * 3.0
			var fl = hero.storage.nav_floor(to + Vector3(0, 0, 0.25), 0)
			if fl != null:
				hero.path = PackedVector3Array()
				hero.position = fl
				hero._follow()
	if hero != null and hero.camera != null and "distance" in hero.camera:
		hero.camera.distance = minf(float(hero.camera.distance), 3.5)   # close on the pieces
	await get_tree().create_timer(0.5).timeout
	# where the broken thing and its pieces are in the picture about to be taken
	if hero != null and hero.camera != null and is_instance_valid(a.get("node")):
		var cam: Camera3D = hero.camera
		var spots := []
		for pbn in (a.node as Node3D).find_children("*", "PhysicalBone3D", true, false):
			spots.append(str(cam.unproject_position((pbn as Node3D).global_position).round()))
		print("fight look: %d: in the picture (%s) the thing is at %s, behind the camera: %s, %.1f m from it; its pieces at %s" % [int(a.get("actor", -1)),
			str(cam.get_viewport().get_visible_rect().size), str(cam.unproject_position((a.node as Node3D).global_position).round()),
			cam.is_position_behind((a.node as Node3D).global_position), cam.global_position.distance_to((a.node as Node3D).global_position), ", ".join(spots)])
	_shot("thing_broken_%d" % int(a.get("actor", -1)))
	await get_tree().create_timer(SHOT_DELAY + 0.3).timeout
	# a picture with the meshes' cull margin made large (a trial: are the pieces cut off by a box
	# that did not follow them?)
	if is_instance_valid(a.get("node")):
		for m in (a.node as Node3D).find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).extra_cull_margin = 100.0
		if hero != null and hero.camera != null and "distance" in hero.camera:
			hero.camera.distance = minf(float(hero.camera.distance), 3.5)
		await get_tree().create_timer(0.3).timeout
		_shot("thing_margin_%d" % int(a.get("actor", -1)))
		await get_tree().create_timer(SHOT_DELAY + 0.3).timeout
		if hero != null and hero.camera != null and "distance" in hero.camera:
			hero.camera.distance = minf(float(hero.camera.distance), 3.5)
	# a third picture: a bright ball on every body of the thing, to see where its pieces should be
	if is_instance_valid(a.get("node")):
		var balls := []
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1, 0.1, 0.9)
		mat.no_depth_test = true
		for pbn in (a.node as Node3D).find_children("*", "PhysicalBone3D", true, false):
			var ball := MeshInstance3D.new()
			var sph := SphereMesh.new()
			sph.radius = 0.04
			sph.height = 0.08
			sph.material = mat
			ball.mesh = sph
			(pbn as Node).add_child(ball)
			balls.append(ball)
		# and the thing's own shown meshes painted bright, seen through everything: wherever the
		# engine draws them, they show
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.albedo_color = Color(0.1, 1, 0.2)
		paint.no_depth_test = true
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED
		for m in (a.node as Node3D).find_children("*", "MeshInstance3D", true, false):
			if not balls.has(m) and (m as MeshInstance3D).is_visible_in_tree():
				(m as MeshInstance3D).material_override = paint
		if hero != null and hero.camera != null and "distance" in hero.camera:
			hero.camera.distance = minf(float(hero.camera.distance), 3.5)
		await get_tree().create_timer(0.3).timeout
		_shot("thing_marked_%d" % int(a.get("actor", -1)))
		await get_tree().create_timer(SHOT_DELAY + 0.3).timeout
		for ball in balls:
			if is_instance_valid(ball):
				ball.queue_free()
	# the same picture with the broken thing's node hidden: what is gone between the two is it
	if is_instance_valid(a.get("node")):
		var keep: Vector3 = hero.look_offset if hero != null else Vector3.ZERO
		_watch = null   # the camera stays as it is
		(a.node as Node3D).visible = false
		if hero != null:
			hero.look_offset = keep
			if hero.camera != null and "distance" in hero.camera:
				hero.camera.distance = minf(float(hero.camera.distance), 3.5)
		await get_tree().create_timer(0.3).timeout
		_shot("thing_hidden_%d" % int(a.get("actor", -1)))
		await get_tree().create_timer(SHOT_DELAY + 0.3).timeout
		if is_instance_valid(a.get("node")):
			(a.node as Node3D).visible = true
	_cam_home()


func _model_report(a: Dictionary, moment: String) -> void:
	var node: Node3D = a.get("node")
	if not is_instance_valid(node):
		print("fight look: thing %s: its node is gone" % moment)
		return
	var p: AnimationPlayer = a.get("player")
	print("fight look: thing %s: node at %s (world %s), scale %s, shown %s; player %s, plays \"%s\" at %.2f of %.2f s" % [moment, node.position.snapped(Vector3.ONE * 0.01),
		node.global_position.snapped(Vector3.ONE * 0.01), node.global_transform.basis.get_scale().snapped(Vector3.ONE * 0.01), node.is_visible_in_tree(),
		p != null, p.current_animation if p != null else "", p.current_animation_position if p != null and p.is_playing() else -1.0,
		p.get_animation("death").length if p != null and p.has_animation("death") else -1.0])
	for sk in node.find_children("*", "Skeleton3D", true, false):
		var s3 := sk as Skeleton3D
		var b0 := s3.get_bone_global_pose(0).origin if s3.get_bone_count() > 0 else Vector3.ZERO
		print("fight look:   skeleton %s: %d bones, world %s, scale %s, bone 0 at %s, last bone at %s" % [s3.name, s3.get_bone_count(), s3.global_position.snapped(Vector3.ONE * 0.01),
			s3.global_transform.basis.get_scale().snapped(Vector3.ONE * 0.01), b0.snapped(Vector3.ONE * 0.01),
			(s3.get_bone_global_pose(s3.get_bone_count() - 1).origin if s3.get_bone_count() > 0 else Vector3.ZERO).snapped(Vector3.ONE * 0.01)])
		var poses := []
		for b in s3.get_bone_count():
			poses.append("%s %s" % [s3.get_bone_name(b), s3.get_bone_global_pose(b).origin.snapped(Vector3.ONE * 0.01)])
		print("fight look:   bones: %s" % ", ".join(poses))
	if p != null and p.has_animation("death"):
		var an: Animation = p.get_animation("death")
		var paths := []
		for t in mini(an.get_track_count(), 4):
			paths.append("%s (%d keys)" % [an.track_get_path(t), an.track_get_key_count(t)])
		print("fight look:   the death clip has %d tracks; the first: %s; the player's root %s" % [an.get_track_count(), paths, p.root_node])
	var n := 0
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		n += 1
		var box: AABB = mi.get_aabb()
		print("fight look:   mesh %d %s: shown %s (own flag %s), skinned %s, world %s, scale %s, box %s size %s, surfaces %d, layers %d, transparency %.2f" % [n, mi.name, mi.is_visible_in_tree(), mi.visible,
			mi.skin != null, mi.global_position.snapped(Vector3.ONE * 0.01), mi.global_transform.basis.get_scale().snapped(Vector3.ONE * 0.01), box.position.snapped(Vector3.ONE * 0.01),
			box.size.snapped(Vector3.ONE * 0.01), mi.mesh.get_surface_count() if mi.mesh != null else 0, mi.layers, mi.transparency])
	print("fight look:   %d meshes under the node" % n)


func _process(dt: float) -> void:
	if view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null:
		return
	var hero = view.hero
	# the camera kept on what is being pictured (a body, a thing's pieces)
	if not _home_set and _watch == null and view != null and view.hero != null and view.hero.get("camera") != null and "distance" in view.hero.camera:
		_home_set = true
		_home_off = view.hero.look_offset
		_home_far = float(view.hero.camera.distance)
	if _watch != null and is_instance_valid(_watch):
		var at: Vector3 = (_watch as Node3D).position
		var solids := (_watch as Node3D).find_children("*", "PhysicalBone3D", true, false)
		if not solids.is_empty():   # where physics has taken its solids: their middle
			var sum := Vector3.ZERO
			for pb in solids:
				sum += (pb as Node3D).global_position
			at = (view.ambient as Node3D).to_local(sum / float(solids.size()))
		hero.look_offset = at - hero.position + Vector3(0, 0, 0.3)
	var fight = view.combat
	_connect(fight)
	# what broke: its pieces are to lie and then fade (combat.gd _corpse, by the record's times)
	for br in _broken:
		var was: float = br.t
		br.t += dt
		for at in [5.0, 11.0, 13.0]:
			if was < at and float(br.t) >= at and is_instance_valid(br.a.get("node")):
				var tr := -1.0
				for g in (br.a.node as Node3D).find_children("*", "GeometryInstance3D", true, false):
					if (g as GeometryInstance3D).visible:
						tr = maxf(tr, (g as GeometryInstance3D).transparency)
				print("fight look: %d, %.0f s after it broke: node shown %s, its shown meshes' transparency %.2f, fight state %s" % [int(br.a.get("actor", -1)), at,
					(br.a.node as Node3D).visible, tr, str(br.a.get("fight", {}).get("state", "none"))])
	if _mem_t == 0.0:
		_mem("the world stands")
	_mem_t += dt
	if _mem_t > MEM_EVERY:
		_mem_t = 0.001
		_mem("play")
	if not _levelled and float(hero.life_max) > 0.0:
		_levelled = true
		fight.gain(fight.stats.xp_to_next(int(hero.level)))
	if hero.down or not hero.controlled:
		return
	if float(hero.resource_max) > 0.0 and float(hero.resource) > 0.0 and float(hero.resource) < float(hero.resource_max):
		_shot("orb")
	if _since_kill >= 0.0 and not _taken.has("death"):
		_since_kill += dt
		if _since_kill > FORCE_FALL:
			_since_kill = -1.0
			print("fight look: no monster felled the hero in %.0f s: the fall is forced" % FORCE_FALL)
			hero.life = 0.0
			fight._hero_falls()
			return
	# (--fight-look-things: the door and the thing first, before any fight, for a short run)
	var early: bool = not _things_done and "--fight-look-things" in OS.get_cmdline_user_args()
	if (_click == 2 and not _things_done) or early:
		if _click == 2:
			_click = 4
		_things_done = true
		_things(hero)
		_back = hero.position
	if _job_step > 0 or not _jobs.is_empty() or _back_due:
		if not _back_due or _job_step > 0 or not _jobs.is_empty():
			_back_due = true
			_back_t = 0.0
			_job_tick(hero, dt)
		if _job_step == 0 and _jobs.is_empty():
			# (the last picture first: the pieces of what broke are to be in it)
			_back_t += dt
			if _back_t < CELLS_WAIT:
				return
			_back_due = false
			if _cam_far > 0.0 and hero.camera != null:
				hero.camera.distance = _cam_far
			# back to where the fight was left
			hero.path = PackedVector3Array()
			hero.position = _back
			hero._follow()
			if _aggro_was >= 0.0 and view.combat != null:
				view.combat.AGGRO = _aggro_was
				_aggro_was = -1.0
			print("fight look: the hero put back at %s" % _back.snapped(Vector3.ONE * 0.1))
			_mem("the hero put back")
		return
	var a := _target(fight, view.ambient, hero)
	if a.is_empty():
		if not _said_none:
			_said_none = true
			print("fight look: no living monster within %.0f m of the hero" % FAR)
		return
	_said_none = false
	var at: Vector3 = (a.node as Node3D).position
	var gap: float = at.distance_to(hero.position) - float(a.get("radius", 0.0)) - float(hero.radius)
	var reach: float = float(hero.basic_attack.get("reach", 1.0))
	# First a click on the monster, as the mouse gives it (hero.gd click): he is to turn, run
	# into reach and strike by himself; the button "held" (hold_attack), blow follows blow.
	# (a class that strikes from afar is clicked from within its reach too: it is to stand and shoot)
	if _click == 0 and gap > minf(reach, CLICK_NEAR) and gap < CLICK_FAR:
		var cam: Camera3D = hero.camera
		var world: Vector3 = hero.up * (at + Vector3(0, 0, 0.8))
		var screen := cam.unproject_position(world)
		if not cam.is_position_behind(world) and get_viewport().get_visible_rect().has_point(screen):
			hero.hold_attack = true
			var took: bool = hero.click(screen)
			_click = 1
			_click_t = 0.0
			_click_on = a
			# a tougher target for this one click (the run's own: five times its life), so that
			# the held button's blows can be counted
			if float(view.ambient.life_of(a)) > 0.0:
				a.life_max = float(a.life_max) * 5.0
				a.life = a.life_max
			_click_life = float(a.get("life", 0.0))
			_click_blows = 0
			_click_from = hero.position
			_click_in_reach = gap <= reach
			print("fight look: click at %s on %d, %.1f m off (reach %.1f, %s), its life %.0f: taken %s, target set %s" % [screen, int(a.get("actor", -1)), gap, reach,
				"from afar" if hero.basic_attack.get("ranged", false) else "by hand", _click_life, took, hero.attack_target != null])
	if _click == 1:
		_click_t += dt
		if int(_click_t) != int(_click_t - dt) and is_instance_valid(_click_on.get("node")):
			var tg = hero.attack_target
			print("fight look: click watch %.0f s: gap %.1f, in reach %s, swing %.2f, target %s (%s at %s), way left %d, hero at %s, its place %s" % [_click_t,
				(_click_on.node as Node3D).position.distance_to(hero.position), hero._in_reach(_click_on), float(hero.attacking),
				"none" if tg == null else ("the clicked" if is_same(tg, _click_on) else "another"), -1 if tg == null else int(tg.get("actor", -1)),
				Vector3.ZERO if tg == null else (tg.node as Node3D).position.snapped(Vector3.ONE * 0.1), hero.path.size() - hero.path_i,
				hero.position.snapped(Vector3.ONE * 0.1), (_click_on.node as Node3D).position.snapped(Vector3.ONE * 0.1)])
		var gone: bool = _click_on.get("dead", false) or not view.ambient.harmable(_click_on)
		# (the life left, not ambient.life_of, which is the whole of it)
		var now: float = 0.0 if gone else float(_click_on.get("life", 0.0))
		if now < _click_life:
			_click_life = now
			_click_blows += 1
			print("fight look: click blow %d landed after %.1f s, its life %.0f" % [_click_blows, _click_t, now])
			if _click_blows == 1:
				var went: float = hero.position.distance_to(_click_from)
				print("fight look: before the first blow the hero went %.1f m (in reach at the click: %s): %s" % [went, _click_in_reach,
					"stood and struck" if went < 0.5 else "ran in"])
				if _click_in_reach and went >= 0.5:
					print("fight look: click FAIL: in reach, yet he ran")
				_shot("click_blow")
		if gone or _click_blows >= 3 or _click_t > CLICK_WAIT:
			print("fight look: click %s: %d blows in %.1f s, target %s, hero path left %d" % ["ok" if _click_blows >= 2 or (gone and _click_blows >= 1) else "FAIL", _click_blows, _click_t,
				"felled" if gone else "alive", hero.path.size() - hero.path_i])
			hero.hold_attack = false
			hero.attack_target = null
			_click = 2
			# the bar changed in play (skills.gd assign -> scenes.gd set_bar): the second slot's
			# power moves to the first, the second is left empty
			var sk = get_parent().get("skills")
			if sk != null and sk.ready():
				var b: Array = sk.bar()
				if b.size() > 1 and int(b[1]) > 0:
					print("fight look: the bar %s; slot 1's power to slot 0: %s -> %s (scene's bar still %s)" % [b, sk.assign(int(b[1]), 0, true), sk.bar(), view.bar_powers()])
		return
	if gap > reach:
		_walk_t -= dt
		if _walk_t <= 0.0 and float(hero.attacking) <= 0.0:
			_walk_t = REPATH
			hero.go_to(at)
		return
	_press_t -= dt
	if _press_t > 0.0 or float(hero.attacking) > 0.0:
		return
	_press_t = PRESS
	_press_n += 1
	# a hurt hero drinks once (the prologue's hook: combat.drink through hero.potion_asked)
	if not _taken.has("potion") and float(hero.life) > 0.0 and float(hero.life) < float(hero.life_max) * 0.8 and _kills != 1:
		hero.potion_asked.emit()
		_shot("potion")
	# every third press tries the bar's slots in turn, the rest are basic attacks
	if _press_n % 3 == 0:
		for i in hero.skills.size():
			var slot: int = (_press_n / 3 + i) % hero.skills.size()
			if hero.skill(slot):
				print("fight look: bar slot %d used (%s), cooldown %.1f s" % [slot, hero.skills[slot].get("name", "?"), float(hero.skills[slot].get("cooldown", 0.0))])
				if float(hero.skills[slot].get("cooldown", 0.0)) > 0.0:
					_shot("skill_cooldown")
				return
	hero.attack()
	# the swing as the attack speed makes it (stats.gd attack_speed): the clip's own length, what it takes;
	# --fight-look-weapons: then with the slowest and the fastest weapon a draw of drops gives his class
	if not _swung and float(hero.attacking) > 0.0 and hero.player != null and hero.player.has_animation("attack"):
		_swung = true
		var own: float = hero.player.get_animation("attack").length
		var inv = get_parent().get("inventory")
		print("fight look: a swing of %.3f s takes %.3f s: %.3f times faster (stats %.3f, the player %.3f); the blow at %.3f s, by its clip %.3f; weapon %s, %.2f a second, %d requirements met" % [own,
			float(hero.attacking), own / float(hero.attacking), view.combat.stats.attack_speed(hero.basic_attack), hero.player.get_playing_speed(),
			float(hero._hit_in), float(hero.basic_attack.get("hit_at", -1.0)), String(inv.weapon().get("name", "none")) if inv != null else "?", view.combat.stats.held_speed, view.combat.stats.met.size()])
		if inv != null and "--fight-look-weapons" in OS.get_cmdline_user_args():
			_next_weapon(inv)


var _swung := false
var _weapons_drawn := false
var _to_hold := []
var _speed_step := 0
const DRAWS := 150          # drops drawn to find the two weapons
func _next_weapon(inv) -> void:
	if not _weapons_drawn:
		_weapons_drawn = true
		while Game.busy:
			await get_tree().process_frame     # the worker reads the storage
		var found := []
		for seed in DRAWS:
			var inst: Dictionary = get_parent().items.drop(int(view.hero.level), {}, int(inv.class_sno), seed)
			if String(inst.get("kind", "")) == "weapon" and inv.can_equip(inst):
				found.append(inst)
		found.sort_custom(func(a, b): return float(a.base.get("speed", 1.0)) < float(b.base.get("speed", 1.0)))
		print("fight look: %d weapons he may hold in %d drops: %s" % [found.size(), DRAWS, found.map(func(w): return "%s %.2f" % [w.get("name", "?"), float(w.base.get("speed", 1.0))])])
		if not found.is_empty():
			_to_hold = [found[0], found[-1]]
	if _to_hold.is_empty():
		# then with 50 % of attack speed that a line of the run's own gives for 4 s as a blow begins, and after it
		var stats = view.combat.stats
		_speed_step += 1
		if _speed_step == 1:
			stats.timed = [{"id": 1, "s": 0, "what": "speed", "v": 0.5, "on": [{"event": "cast"}], "seconds": 4.0, "stacks": 1}]
			print("fight look: attack speed +50 % for 4 s from the next blow")
			_swung = false
		elif _speed_step == 2:
			stats.timed = []
			await get_tree().create_timer(4.5).timeout
			print("fight look: its time is over: %d lines run" % stats.running.size())
			_swung = false
		return
	var w: Dictionary = _to_hold.pop_front()
	var worn: bool = inv.equip(w)
	# (a class with several weapon places strikes with the first of them: the others are emptied)
	for slot in (inv.equipped as Dictionary).keys():
		if not is_same(inv.equipped.get(slot, {}), w) and String(inv.equipped.get(slot, {}).get("kind", "")) == "weapon":
			inv.unequip(slot)
	print("fight look: takes %s, %.2f a second: worn %s, the one he strikes with: %s" % [w.get("name", "?"), float(w.base.get("speed", 1.0)), worn, is_same(inv.weapon(), w)])
	_swung = false


# --fight-look-resource: the bar in the running game: the resource at the start and what a second gives, each slot
# without the resource and with it, a skill with charges out of the class's kit, a walk with the runes worn.
func _resource_look() -> void:
	while view == null or view.get("hero") == null or view.get("combat") == null or view.hero.skills.is_empty() or Game.busy:
		await get_tree().create_timer(0.5).timeout
	var h = view.hero
	var fight = view.combat
	set_process(false)       # the rest of the look run waits
	fight.AGGRO = 0.0
	await get_tree().create_timer(1.5).timeout
	print("resource look: kind %d, %.1f of %.0f, %.2f a second; words of runes: %s" % [h.resource_type, h.resource, h.resource_max, h.resource_regen, fight.runes.words.map(func(w): return w.name)])
	h.resource = 0.0
	await get_tree().create_timer(2.0).timeout
	print("resource look: from nothing, after 2 s: %.1f" % h.resource)
	# a skill that costs, out of the class's kit, where the bar has none
	var actor := int(h.basic_attack.get("actor", view.play_actor))
	while Game.busy:
		await get_tree().process_frame
	if not range(h.skills.size()).any(func(i): return not (h.skills[i] as Dictionary).is_empty() and float(h.skill_cost(i).cost) > 0.0):
		for sk in fight.stats.skills(actor).get("skills", []):
			var u: Dictionary = fight.stats.power_use(actor, int(sk.power))
			if not (u.get("costs", []) as Array).is_empty():
				h.skills[0] = u
				break
	for slot in h.skills.size():
		if (h.skills[slot] as Dictionary).is_empty():
			continue
		await _free(h)
		h.resource = 0.0
		var cost: Dictionary = h.skill_cost(slot)
		var empty: String = h.skill_block(slot)
		var did: bool = h.skill(slot)
		await _free(h)
		h.skill_waits = {}
		h.resource = h.resource_max
		var full: String = h.skill_block(slot)
		h.skill(slot)
		print("resource look: slot %d %s costs %.1f: with none \"%s\" (used %s), with all \"%s\", then %.1f left, waits %.2f s, \"%s\"" % [slot, h.skills[slot].get("name", "?"), float(cost.cost), empty, did, full, h.resource, float(h.skill_waits.get(slot, 0.0)), h.skill_block(slot)])
	_shot("resource_bar")
	await _free(h)
	while Game.busy:
		await get_tree().process_frame
	for sk in fight.stats.skills(actor).get("skills", []):
		var u: Dictionary = fight.stats.power_use(actor, int(sk.power))
		if int(u.get("charges", 0)) > 1 and float(u.get("recharge", 0.0)) > 0.0:
			h.skills[0] = u
			h.skill_waits = {}
			var t0 := Time.get_ticks_msec()
			for i in int(u.charges) + 1:
				await _free(h)
				while int(h.skill_charges.get(0, [1])[0]) > 0 and float(h.skill_waits.get(0, 0.0)) > 0.0:
					await get_tree().process_frame
				h.resource = h.resource_max
				var used: bool = h.skill(0)
				print("resource look: %s, use %d at %.1f s: %s; charges %s, the bar shows %.1f s" % [u.name, i + 1, (Time.get_ticks_msec() - t0) / 1000.0, used, h.skill_charges.get(0, []), float(h.skill_waits.get(0, 0.0))])
			while h.skill_charges.has(0) and int(h.skill_charges[0][0]) <= 0 and Time.get_ticks_msec() - t0 < 40000:
				await get_tree().process_frame
			print("resource look: at %.1f s charges %s, \"%s\"" % [(Time.get_ticks_msec() - t0) / 1000.0, h.skill_charges.get(0, []), h.skill_block(0)])
			break
	h.resource = 0.0
	var from: Vector3 = h.position
	for to in [Vector3(6, 0, 0), Vector3.ZERO, Vector3(0, 6, 0), Vector3.ZERO]:
		h.go_to(from + to)
		await get_tree().create_timer(2.5).timeout
	print("resource look: walked; %.1f of %.0f; words %s" % [h.resource, h.resource_max, fight.runes.words.map(func(w): return [w.name, w.have, w.wait])])
	print("resource look: done")
	get_tree().quit()


func _free(h) -> void:
	while float(h.attacking) > 0.0:
		await get_tree().process_frame


const STATE_KINDS := {"slowed": {"cc": 0, "v": 0.5}, "immobilized": {"cc": 1}, "stunned": {"cc": 2}, "dazed": {"cc": 7}, "chilled": {"cc": 9, "v": 0.5},
		"frozen": {"cc": 10}, "feared": {"cc": 13}, "bleeding": {"dot": 0}, "burning": {"dot": 1}, "cold": {"dot": 3}, "poisoned": {"dot": 4}, "shadow": {"dot": 5}, "holy": {"dot": 6}, "weakened": {"cc": 5, "v": 0.2}}


# --fight-look-tint=<state>,...: each state on the hero, alive and standing, and on a monster by him, three times: without the
# material's tint, with it, with it raised to full (state_looks.gd _tint); each picture at the same age of the effect.
const TINT_AGE := 1.2
func _tint_look(names: PackedStringArray) -> void:
	set_process(false)
	var St = preload("res://viewer/states.gd")
	var Looks = preload("res://viewer/state_looks.gd")
	while view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null or float(view.hero.life_max) <= 0.0 or view.hero.skills.is_empty() or Game.busy or view.hero.down:
		await get_tree().process_frame
	var h = view.hero
	var fight = view.combat
	fight.AGGRO = 0.0
	var a := _target(fight, view.ambient, h)
	if a.is_empty():
		print("tint look: no monster")
		return
	a.walk = false
	h.path = PackedVector3Array()
	h.position = (a.node as Node3D).position + Vector3(1.8, 0, 0)
	view.ambient.life_of(a)
	a.life_max = 1.0e6
	a.life = 1.0e6
	h.camera.distance = maxf(9.0, h.camera.distance * 0.7)
	h._follow()
	var stands: Vector3 = h.position
	var keep := func():      # neither blows nor the state itself fell him
		h.life = h.life_max
		a.life = a.life_max
		h.path = PackedVector3Array()
		h.position = stands
	get_tree().process_frame.connect(keep)
	var trials := [["before", {"id": 1, "plain": true}], ["after", {}], ["full", {"id": 2, "least": 1.0}]]
	for t in trials:
		while fight.looks._reading:
			await get_tree().process_frame
		Looks.trial = t[1]
		Looks._groups.clear()
		fight.looks._kinds.clear()
		for n in names:
			var l: Dictionary = STATE_KINDS[n]
			var s := "cc%d" % int(l.cc) if l.has("cc") else "dot%d" % int(l.dot)
			var lay := func():
				for on in [a, fight.on_hero]:
					St.clear(on)
					if l.has("cc"):
						St.lay(on, int(l.cc), 30.0, float(l.get("v", 0.0)), 0, fight.stats.numbers_of_states())
					else:
						St.burn(on, "look", 1.0, 30.0, int(l.dot), 1)
				fight._bind_hero()
			lay.call()
			var waited := 0.0
			while waited < 12.0 and not (fight.looks._kinds.has("%s:%d" % [s, int(a.actor)]) and fight.looks._kinds.has("%s:%d" % [s, int(view.play_actor)])):
				await get_tree().process_frame
				waited += get_process_delta_time()
			for on in [a, fight.on_hero]:
				St.clear(on)
			await get_tree().create_timer(0.4).timeout
			seed(7)
			lay.call()
			# all that began in the same frame, from the same seed
			var ours := {}
			var age := 0.0
			var over := 0.0
			while age < TINT_AGE and over < 5.0:
				await get_tree().process_frame
				over += get_process_delta_time()
				for id in fight.looks._bodies:
					for k in fight.looks._bodies[id].on:
						for e in fight.looks._bodies[id].on[k]:
							if not is_instance_valid(e.em):
								continue
							if not ours.has(e.em) and "use_fixed_seed" in e.em:
								ours[e.em] = true
								e.em.use_fixed_seed = true
								e.em.seed = 7
								e.em.restart()
							age = maxf(age, float(e.age))
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [folder, n, t[0]])
			print("tint look: %s %s: age %.2f s, %d emitters, life %.0f of %.0f, down %s, clips \"%s\" and \"%s\"" % [n, t[0], age, ours.size(), h.life, h.life_max, h.down, a.player.current_animation, h.player.current_animation])
			for on in [a, fight.on_hero]:
				St.clear(on)
			fight._bind_hero()
			await get_tree().create_timer(0.4).timeout
	Looks.trial = {}
	get_tree().process_frame.disconnect(keep)
	print("tint look: done")


# --fight-look-states: each state (states.gd) laid on the nearest monster and on the hero, a picture of each (state_looks.gd).
func _states_look() -> void:
	set_process(false)
	var St = preload("res://viewer/states.gd")
	while view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null or float(view.hero.life_max) <= 0.0:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var h = view.hero
	var fight = view.combat
	var a := _target(fight, view.ambient, h)
	if a.is_empty():
		print("states look: no monster")
		return
	fight.AGGRO = 0.0
	a.walk = false
	h.path = PackedVector3Array()
	h.position = (a.node as Node3D).position + Vector3(1.8, 0, 0)
	h.look_offset = Vector3(-0.9, 0, 0.8)
	print("states look: camera %.1f m, clips of stun: monster %s, hero %s" % [h.camera.distance, a.player.has_animation("stunned"), h.player.has_animation("stunned")])
	h.camera.distance = maxf(9.0, h.camera.distance * 0.7)
	# what is read ahead waits for the loading worker
	var wait := 0.0
	while wait < 30.0 and not fight.looks._kinds.has("cc2:%d" % int(a.actor)):
		h.life = h.life_max
		await get_tree().process_frame
		wait += get_process_delta_time()
	print("states look: read ahead after %.1f s: %s" % [wait, fight.looks._kinds.keys()])
	h._follow()
	view.ambient.life_of(a)
	a.life_max = 1.0e6
	a.life = 1.0e6
	for n in STATE_KINDS:
		var l: Dictionary = STATE_KINDS[n].merged({"seconds": 30.0})
		for on in [a, fight.on_hero]:
			St.clear(on)
			if l.has("cc"):
				St.lay(on, int(l.cc), 30.0, float(l.get("v", 0.0)), 0, fight.stats.numbers_of_states())
			else:
				St.burn(on, "look", 5000.0 if on == a else 1.0, 30.0, int(l.dot), 1)
		fight._bind_hero()
		h.life = h.life_max
		view.ambient.last_hit = a
		view.ambient.last_hit_at = Time.get_ticks_msec() / 1000.0
		var s := "cc%d" % int(l.cc) if l.has("cc") else "dot%d" % int(l.dot)
		var t := 0.0
		while t < 12.0 and not (fight.looks._kinds.has("%s:%d" % [s, int(a.actor)]) and fight.looks._kinds.has("%s:%d" % [s, int(view.play_actor)])):
			await get_tree().process_frame
			t += get_process_delta_time()
		# laid anew once all is read: the flash and the sign from their beginning
		var was := []
		for on in [a, fight.on_hero]:
			was.append((on.states as Dictionary).duplicate(true) if on.has("states") else {})
			St.clear(on)
		await get_tree().create_timer(0.1).timeout
		a["states"] = was[0]
		fight.on_hero["states"] = was[1]
		fight._bind_hero()
		await get_tree().process_frame
		_shot("begin_" + n)
		if n in ["stunned", "dazed"]:      # their flash is the same: looked at at the same moments
			for ms in [100, 100, 150]:
				await get_tree().create_timer(ms / 1000.0).timeout
				var at := 0.0
				for id in fight.looks._bodies:
					for k in fight.looks._bodies[id].on:
						for e in fight.looks._bodies[id].on[k]:
							at = maxf(at, float(e.age))
				print("states look: flash of %s %.3f s after its beginning" % [n, at])
				get_viewport().get_texture().get_image().save_png("%s/flash_%s_%03d.png" % [folder, n, int(at * 1000.0)])
			for d in fight.looks._kinds["%s:%d" % [s, int(a.actor)]].defs.values():      # its pictures as they were read
				if d.has("sprite") and not (d.sys as Dictionary).get("loops", true):
					(d.sprite as Image).save_png("%s/sprite_%d.png" % [folder, absi(int(d.id))])
		await get_tree().create_timer(1.5).timeout
		for on in [a, fight.on_hero]:
			var body: Node3D = a.node if on == a else h
			var cam := h.get_viewport().get_camera_3d() as Camera3D
			var by := Vector2(get_viewport().get_visible_rect().size) / Vector2(h.get_viewport().get_visible_rect().size)
			var foot := cam.unproject_position(body.global_position) * by
			var top := cam.unproject_position((body.get_parent() as Node3D).to_global(body.position + Vector3(0, 0, 3.2))) * by
			print("states look: near state_%s %.0f %.0f %.0f %.0f" % [n, foot.x, foot.y, top.x, top.y])
		view.ambient.last_hit_at = Time.get_ticks_msec() / 1000.0
		var ems := 0
		for id in fight.looks._bodies:
			for k in fight.looks._bodies[id].on:
				ems += (fight.looks._bodies[id].on[k] as Array).size()
		for id in fight.looks._bodies:
			for k in fight.looks._bodies[id].on:
				for e in (fight.looks._bodies[id].on[k] as Array).slice(0, 1):
					if is_instance_valid(e.em):
						print("states look:   at %s, %.2f m over the body, hardpoint %s, size %.2f" % [e.point.get("name", "?"), (e.em as Node3D).position.z - (fight.looks._bodies[id].node as Node3D).position.z, e.point.get("bone", "?"), e.em.scale_amount_max])
		print("states look: %s: read after %.1f s, %d emitters on both, clips \"%s\" and \"%s\", names %s" % [n, t, ems, a.player.current_animation, h.player.current_animation, fight.looks.names(Game.storage, a)])
		_shot("state_" + n)
		await get_tree().create_timer(0.5).timeout
		for on in [a, fight.on_hero]:
			St.clear(on)
		fight._bind_hero()
		await get_tree().create_timer(0.7).timeout
	print("states look: done; bodies still shown %d, the overlay gone %s" % [fight.looks._bodies.size(),
		(a.node as Node).find_children("*", "MeshInstance3D", true, false).all(func(m): return m.material_overlay == null)])


# --fight-look-dot: a skill of his whose blow lays damage over time, truly used: the state's name and what it will still
# take ("DamageOverTime") in the foe's bar, pictures while it runs down.
func _dot_look() -> void:
	set_process(false)
	while view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null or float(view.hero.life_max) <= 0.0 or view.hero.skills.is_empty() or Game.busy:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var h = view.hero
	var fight = view.combat
	h.level = maxi(int(h.level), 60)
	get_tree().process_frame.connect(func():
		if is_instance_valid(h):
			h.life_max = 1.0e6
			h.life = 1.0e6)
	var a := {}
	var t := 0.0
	while a.is_empty() and t < 20.0:
		a = _target(fight, view.ambient, h)
		await get_tree().process_frame
		t += get_process_delta_time()
	if a.is_empty():
		print("dot look: no monster")
		return
	fight.AGGRO = 0.0
	a.walk = false
	Game.wait_worker()      # (the trial's own reading)
	for sk in fight.stats.skills(int(view.play_actor)).get("skills", []):
		while Game.busy:
			await get_tree().process_frame
		var u: Dictionary = fight.stats.power_use(int(view.play_actor), int(sk.power))
		if not (u.get("lays", []) as Array).any(func(l): return l.has("dot")):
			continue
		view.set_bar([int(sk.power)])
		t = 0.0
		while t < 15.0 and (h.skills.is_empty() or int((h.skills[0] as Dictionary).get("power", 0)) != int(sk.power)):
			await get_tree().process_frame
			t += get_process_delta_time()
		if h.skills.is_empty() or int((h.skills[0] as Dictionary).get("power", 0)) != int(sk.power) or h.skills[0].has("unusable"):
			continue
		await get_tree().create_timer(3.0).timeout
		h.path = PackedVector3Array()
		h.position = (a.node as Node3D).position + Vector3(maxf(0.8, float(h.skills[0].reach) * 0.5), 0, 0)
		h._follow()
		await _free(h)
		h.skill_waits = {}
		h.skill_charges = {}
		h.resource = h.resource_max
		for o in view.ambient.actors:
			if not o.get("dead", false) and o.get("node") != null and fight._met.has(int(o.get("actor", -1))) and view.ambient.life_of(o) > 0.0:
				o.life_max = 1.0e6
				o.life = 1.0e6
		var used: bool = h.skill(0)
		t = 0.0
		var hit := {}
		while t < 3.0 and hit.is_empty():
			await get_tree().process_frame
			t += get_process_delta_time()
			for o in view.ambient.actors:
				if not o.get("dead", false) and o.has("states") and fight.looks.owed(o) > 0.0:
					hit = o
					break
		print("dot look: %s used %s: laid %s after %.2f s" % [sk.name, used, not hit.is_empty(), t])
		if hit.is_empty():
			continue
		hit.life_max = 2.5 * float(fight.looks.owed(hit))      # so that its share of the bar shows
		hit.life = hit.life_max
		for i in 5:
			print("dot look: life %.0f of %.0f, owed %.0f" % [hit.life, hit.life_max, fight.looks.owed(hit)])
			view.ambient.last_hit = hit
			view.ambient.last_hit_at = Time.get_ticks_msec() / 1000.0
			await get_tree().process_frame
			await get_tree().process_frame
			_shot("dot_%d" % i)
			await get_tree().create_timer(1.0).timeout
		return


# --fight-look-stun: the hero truly stuns: a skill of his class whose blow lays a stun goes on the bar and he uses it, first from
# out of its reach, then from just within it.
func _stun_look() -> void:
	set_process(false)
	while view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null or float(view.hero.life_max) <= 0.0 or view.hero.skills.is_empty() or Game.busy:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var h = view.hero
	var fight = view.combat
	var St = preload("res://viewer/states.gd")
	# in this trial only: the wolves round him do not end it
	get_tree().process_frame.connect(func():
		if is_instance_valid(h):
			h.life_max = 1.0e6
			h.life = 1.0e6)
	h.level = maxi(int(h.level), 60)
	var a := {}
	var t := 0.0
	while a.is_empty() and t < 20.0:
		a = _target(fight, view.ambient, h)
		await get_tree().process_frame
		t += get_process_delta_time()
	if a.is_empty():
		print("stun look: no monster")
		return
	fight.AGGRO = 0.0
	a.walk = false
	view.ambient.life_of(a)
	a.life_max = 1.0e6
	a.life = 1.0e6
	var done := false
	Game.wait_worker()      # (the trial's own reading)
	for sk in fight.stats.skills(int(view.play_actor)).get("skills", []):
		while Game.busy:
			await get_tree().process_frame
		var u: Dictionary = fight.stats.power_use(int(view.play_actor), int(sk.power))
		if not (u.get("lays", []) as Array).any(func(l): return int(l.get("cc", -1)) == 2 and not l.has("every") and not l.has("chance")):
			continue
		view.set_bar([int(sk.power)])
		t = 0.0
		while t < 15.0 and (h.skills.is_empty() or int((h.skills[0] as Dictionary).get("power", 0)) != int(sk.power)):
			await get_tree().process_frame
			t += get_process_delta_time()
		if h.skills.is_empty() or int((h.skills[0] as Dictionary).get("power", 0)) != int(sk.power) or h.skills[0].has("unusable"):
			print("stun look: %s left out (%s)" % [sk.name, h.skills[0].get("unusable", "not on the bar") if not h.skills.is_empty() else "no bar"])
			continue
		await get_tree().create_timer(3.0).timeout       # what it lays is read ahead
		var reach := float(h.skills[0].reach) + float(h.radius) + float(a.radius)
		for far in [1.5, -0.15]:
			h.path = PackedVector3Array()
			h.position = (a.node as Node3D).position + Vector3(reach + far, 0, 0)
			h._follow()
			await _free(h)
			h.skill_waits = {}
			h.skill_charges = {}
			h.resource = h.resource_max
			var why: String = h.skill_block(0)
			for o in view.ambient.actors:       # the blow may fall on another of them
				if not o.get("dead", false) and o.get("node") != null and fight._met.has(int(o.get("actor", -1))) and view.ambient.life_of(o) > 0.0:
					o.life_max = 1.0e6
					o.life = 1.0e6
			var used: bool = h.skill(0)
			view.ambient.last_hit = a
			view.ambient.last_hit_at = Time.get_ticks_msec() / 1000.0
			t = 0.0
			while t < 3.0 and not St.stunned(a):
				await get_tree().process_frame
				t += get_process_delta_time()
				for o in view.ambient.actors:
					if not o.get("dead", false) and o.get("node") != null and o.has("states") and St.stunned(o):
						a = o
						break
			var on: bool = St.stunned(a)
			print("stun look: %s used %s (\"%s\") from %.2f m, reach %.2f m: stunned %s after %.2f s, for %.1f s" % [sk.name, used, why, reach + far, reach, on, t, float(a.states.kinds[2].left) if on else 0.0])
			if on:
				await get_tree().create_timer(0.1).timeout
				_shot("stun_begins")
				await get_tree().create_timer(0.9).timeout
				_shot("stun_stands")
				print("stun look: the monster's clip \"%s\", signs %d" % [a.player.current_animation, fight.looks._bodies.values().reduce(func(n, b): return n + b.on.values().reduce(func(m, l): return m + (l as Array).size(), 0), 0)])
				var had: Vector3 = (a.node as Node3D).position
				while St.stunned(a):
					await get_tree().process_frame
				await get_tree().create_timer(0.6).timeout
				print("stun look: over; it moved %.2f m meanwhile, clip now \"%s\", signs left %d" % [had.distance_to((a.node as Node3D).position), a.player.current_animation, fight.looks._bodies.size()])
				_shot("stun_over")
				done = true
		if done:
			break
	# a point spent in the tree counts in the fight at once
	var scene = get_tree().current_scene
	var tree = scene.get("skills") if scene != null else null
	if tree != null and tree.ready():
		tree.level = maxi(int(tree.level), 60)
		for n in tree.nodes:
			var r: Dictionary = n.reward
			if int(r.get("type", -1)) != 0 or int(r.max_rank) < 2 or tree.rank_of(int(n.id)) > 0 or tree.can_buy(int(n.id)) != "" or not tree.buy(int(n.id)):
				continue
			tree.assign(int(r.power), 0, true)
			t = 0.0
			while t < 15.0 and (h.skills.is_empty() or int((h.skills[0] as Dictionary).get("power", 0)) != int(r.power)):
				await get_tree().process_frame
				t += get_process_delta_time()
			var told := []
			for i in 2:
				if i == 1 and not tree.buy(int(n.id)):
					break
				t = 0.0
				while t < 10.0 and int(h.skills[0].get("rank", 0)) != i + 1:
					await get_tree().process_frame
					t += get_process_delta_time()
				told.append("rank %d in the tree, %d in the fight after %.2f s: a hit of %.1f" % [tree.rank_of(int(n.id)), int(h.skills[0].get("rank", 0)), t, fight.stats.hit_damage(h.skills[0], int(h.level), 0.5) if h.skills[0].has("rank") else 0.0])
			print("stun look: %s bought: %s" % [r.name, told])
			break
	print("stun look: done, stunned %s" % done)


# --fight-look-tips: the tooltips of the bar's skills and of nodes of the tree.
func _tips_look() -> void:
	set_process(false)
	while view == null or view.get("hero") == null or view.hero == null or float(view.hero.life_max) <= 0.0 or view.hero.skills.is_empty() or Game.busy:
		await get_tree().process_frame
	var play = get_tree().current_scene
	var t := 0.0
	while t < 20.0 and (play.skills == null or not play.skills.ready() or play.bag == null or play.hud == null or play.hud._skill_icons.is_empty()):
		await get_tree().process_frame
		t += get_process_delta_time()
	var tip = play.skill_tip
	var sk = play.skills
	view.hero.level = maxi(int(view.hero.level), 60)
	sk.level = int(view.hero.level)
	await get_tree().create_timer(1.0).timeout
	# the bar: the mouse itself is moved there
	for i in mini(2, view.hero.skills.size()):
		if not is_instance_valid(play.hud._skill_icons.get(i)):
			continue
		var r: Rect2 = play.hud._skill_icons[i].get_global_rect()
		var e := InputEventMouseMotion.new()
		e.position = r.get_center()
		e.global_position = e.position
		Input.warp_mouse(e.position)
		get_viewport().push_input(e)
		await get_tree().create_timer(0.5).timeout
		var by_mouse: bool = not tip._on.is_empty()
		print("tips look: the bar's picture at %s, the mouse at %s (the last event %s), over %s" % [r, get_viewport().get_mouse_position(), tip._mouse, get_viewport().gui_get_hovered_control()])
		if not by_mouse:
			tip.held = [[int(view.hero.skills[i].power), 0, sk.node_of_power(int(view.hero.skills[i].power))], r, play.hud._skill_icons[i], ""]
		await _tip_shown(tip, "bar_%d" % i, "by the mouse %s" % by_mouse)
		tip.held = []
	# the tree
	play.bag.open()
	play.bag.show_main("Abilities")
	var tree: Control = null
	t = 0.0
	while t < 40.0 and tree == null:
		await get_tree().process_frame
		t += get_process_delta_time()
		for c in play.bag.find_children("Node_*", "TextureRect", true, false):
			if c.has_meta("node") and "nodes" in c.get_parent() and (c as Control).is_visible_in_tree():
				tree = c.get_parent()
	if tree == null:
		print("tips look: no tree")
		return
	await get_tree().create_timer(2.0).timeout
	var done := {}
	for c in tree.get_children():
		if not c.has_meta("node"):
			continue
		var id := int(tree.nodes[int(c.get_meta("node"))].id)
		var kind := int(sk.node(id).get("reward", {}).get("type", -1))
		var at: Rect2 = (c as Control).get_global_rect()
		if kind < 0 or done.has(kind) or not get_viewport().get_visible_rect().encloses(at) or (kind == 0 and sk.can_buy(id) != ""):
			continue
		done[kind] = true
		for ranks in ([0, 2] if kind == 0 else [0]):
			for i in ranks:
				sk.buy(id)
			var e := InputEventMouseMotion.new()
			e.position = at.get_center()
			e.global_position = e.position
			Input.warp_mouse(e.position)
			get_viewport().push_input(e)
			await get_tree().create_timer(0.5).timeout
			var by_mouse: bool = not tip._on.is_empty() and int(tip._on[2]) == id
			if not by_mouse:
				var r: Dictionary = sk.node(id).reward
				tip.held = [[int(r.power), int(r.mod) if kind == 1 else 0, id], at, c, ""]
			await _tip_shown(tip, "tree_%d_rank%d" % [kind, ranks], "by the mouse %s, bought %d" % [by_mouse, sk.rank_of(id)])
			tip.held = []
	print("tips look: done, kinds of nodes %s" % [done.keys()])


func _tip_shown(tip, name: String, said: String) -> void:
	var t := 0.0
	while t < 15.0 and (tip.tip == null or not tip.tip.visible):
		await get_tree().process_frame
		t += get_process_delta_time()
	print("tips look: %s: shown %s after %.2f s, %s" % [name, tip.tip != null and tip.tip.visible, t, said])
	if tip.tip != null and tip.tip.visible:
		var b: Rect2 = tip._box()
		var box := Rect2(tip.tip.position + b.position * tip.tip.scale, b.size * tip.tip.scale)
		var out := []
		for l in tip.tip.find_children("*", "Label", true, false):
			if (l as Control).is_visible_in_tree() and l.has_meta("rich") and not box.grow(0.5).encloses((l as Control).get_global_rect()):
				out.append("%s %s" % [l.name, (l as Control).get_global_rect()])
		var on_bar: Array = tip.hud._skill_icons.values().filter(func(p): return is_instance_valid(p) and (p as Control).is_visible_in_tree() and (p as Control).get_global_rect().intersects(box))
		print("tips look: %s %s: box %s, texts out of it %s, on %d of the bar's pictures" % ["ok  " if out.is_empty() and on_bar.is_empty() else "FAIL", name, box, out, on_bar.size()])
	await get_tree().create_timer(0.2).timeout
	_shot(name)
	await get_tree().create_timer(0.5).timeout


# --fight-look-second: a skill held down, a blow taken, and the class's second resource: gathered and spent, or too little of it.
# --fight-look-evade: the evade by its key as a player presses it: with the bag open, in the open, at a wall, in a blow.
func _space() -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_SPACE
		e.physical_keycode = KEY_SPACE
		e.pressed = down
		Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _evade_run(h, name_: String) -> void:
	var from: Vector3 = h.position
	var t := 0.0
	var shot := false
	while h.evading > 0.0 and t < 5.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if not shot and t > 0.15:
			shot = true
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder, name_])
	var to: Vector3 = h.position
	print("evade look: %s: %.2f m in %.2f s, from %s to %s, floor there %s" % [name_, from.distance_to(to), t, from.snapped(Vector3.ONE * 0.01), to.snapped(Vector3.ONE * 0.01),
		view.hero.storage.nav_floor(to + Vector3(0, 0, 0.25), 0) != null])


func _evade_look() -> void:
	set_process(false)
	DirAccess.make_dir_recursive_absolute(folder)
	while view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null or float(view.hero.life_max) <= 0.0 or Game.busy:
		await get_tree().process_frame
	var h = view.hero
	await get_tree().create_timer(2.5).timeout
	print("evade look: %s, %s, zone %.2f" % [h.evade_use.get("name", "none"), h.evade_now(), view.combat.stats.evade_zone])
	# the way with the most room, and one that meets a wall
	var open := Vector3.ZERO
	var most := 0.0
	var wall := Vector3.ZERO
	for i in 24:
		var d := Vector3(cos(TAU * i / 24.0), sin(TAU * i / 24.0), 0)
		var r := 0.0
		while r < 8.0 and h.storage.nav_floor(h.position + d * (r + 0.25) + Vector3(0, 0, 0.25), 0) != null:
			r += 0.25
		if r > most:
			most = r
			open = d
		if r > 0.5 and r < 3.5:
			wall = d
	for w in get_tree().get_nodes_in_group("side_windows"):
		w.open()
		await get_tree().create_timer(1.0).timeout
		await _space()
		print("evade look: with the bag open: evading %s (%s)" % [h.evading > 0.0, "FAIL" if h.evading > 0.0 else "ok"])
		w.close()
	await get_tree().create_timer(1.0).timeout
	var at: Vector3 = h.position
	print("evade look: the cursor is towards %s" % h._evade_aim(false).snapped(Vector3.ONE * 0.1))
	await _space()
	print("evade look: by the key: evading %s" % (h.evading > 0.0))
	await _evade_run(h, "by_key")
	await get_tree().create_timer(0.5).timeout
	_shot("cooldown")
	await get_tree().create_timer(0.5).timeout
	for way in [["open", open], ["wall", wall]]:
		if way[1] == Vector3.ZERO:
			print("evade look: no %s here" % way[0])
			continue
		h.position = at
		h.hurry_evade(100.0)
		h.evade(way[1])
		await _evade_run(h, way[0])
	h.position = at
	h.hurry_evade(100.0)
	h.attack()
	var swing: float = h.attacking
	h.evade(open)
	var t := 0.0
	while h.evading <= 0.0 and t < 3.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	print("evade look: a swing of %.2f s broken off after %.2f s" % [swing, t])
	await _evade_run(h, "from_blow")
	# all ways round: from wherever an evade ends there must be a way back, by the clip of each class played
	Game.wait_worker()      # (the trial's own reading)
	var own := {"use": h.evade_use}
	own["root_offset"] = h._evade_way.offset
	own["fps"] = h._evade_way.fps
	for actor in [176832, 486910, 2212714]:      # the barbarian, the rogue, the warlock
		var clip: Dictionary = view.combat.hero_evade(actor, int(h.storage.actor_animations(actor).get("appearance", -1)))
		if clip.is_empty():
			print("evade look: %d has no evade FAIL" % actor)
			continue
		h.take_evade(clip)
		var stuck := []
		var went := []
		var worst := 0
		for i in 16:
			h.evading = 0.0
			h.position = at
			h.hurry_evade(100.0)
			h.evade(Vector3(cos(TAU * i / 16.0), sin(TAU * i / 16.0), 0))
			while h.evade_busy():
				var began := Time.get_ticks_usec()
				h._evade_process(1.0 / 60.0)
				worst = maxi(worst, Time.get_ticks_usec() - began)
			went.append(snappedf(h.position.distance_to(at), 0.1))
			var way: PackedVector3Array = h.storage.nav_path(h.position, at)      # of one point or none within a cell of the grid
			if h.position.distance_to(at) > 1.0 and (way.size() < 2 or way[way.size() - 1].distance_to(at) > 1.0):
				stuck.append([i, h.position.snapped(Vector3.ONE * 0.01), way.size()])
		h.evading = 0.0
		h.position = at
		print("evade look: %d, 16 ways round from %s, %s m, no way back from %s (%s); the slowest frame %.2f ms" % [actor, at.snapped(Vector3.ONE * 0.01), went, stuck, "ok" if stuck.is_empty() else "FAIL", worst / 1000.0])
	h.take_evade(own)
	# as in a talk or a scene: he is not steered
	h.hurry_evade(100.0)
	while h.evading > 0.0:
		await get_tree().process_frame
	h.controlled = false
	await _space()
	print("evade look: not steered: evading %s (%s)" % [h.evading > 0.0, "FAIL" if h.evading > 0.0 else "ok"])
	h.controlled = true
	# a monster's own blow, landing while he evades and after
	var foe := _target(view.combat, view.ambient, h)
	var atk: Dictionary = view.combat.monster(int(foe.actor)).get("attack", {}) if not foe.is_empty() else {}
	if not atk.is_empty():
		h.life = h.life_max
		h.evade(open)
		await get_tree().process_frame
		view.combat._blow(foe, atk)
		var after: float = h.life
		while h.evades_blows():
			await get_tree().process_frame
		view.combat._blow(foe, atk)
		print("evade look: a blow of %d while he evades takes %.1f, the one after %.1f of %.0f" % [int(foe.actor), h.life_max - after, after - h.life, h.life_max])
		h.life = h.life_max
	print("evade look: done")
	get_tree().quit()


func _second_look() -> void:
	set_process(false)
	while view == null or view.get("hero") == null or view.hero == null or view.get("combat") == null or view.combat == null or view.ambient == null or float(view.hero.life_max) <= 0.0 or view.hero.skills.is_empty() or Game.busy:
		await get_tree().process_frame
	var h = view.hero
	var fight = view.combat
	h.level = maxi(int(h.level), 60)
	await _true_blow(h, fight)
	fight.AGGRO = 0.0
	await get_tree().create_timer(2.5).timeout
	print("second look: resource %d: %.1f of %.0f, %.1f a second, %.2f a metre; the second %s" % [h.resource_type, h.resource, h.resource_max, h.resource_regen, h.resource_metre, h.second_resource()])
	Game.wait_worker()      # (the trial's own reading)
	var uses: Array = fight.stats.skills(int(view.play_actor)).get("skills", []).map(func(k): return fight.stats.power_use(int(view.play_actor), int(k.power)))
	uses = uses.filter(func(u): return not u.is_empty())
	var held: Array = uses.filter(func(u): return (u.costs as Array).any(func(c): return c.has("second")))
	if not held.is_empty():
		await _second_bar(h, [held[0]])
		h.resource = h.resource_max
		await _free(h)
		var had: float = h.resource
		var did: bool = h.skill(0)
		print("second look: %s used %s: %.1f, then %.1f after a swing of %.2f s (%s)" % [held[0].name, did, had, h.resource, h.attacking, h.skill_cost(0)])
		await get_tree().create_timer(0.3).timeout
		_shot("held")
	await _free(h)
	h.resource = 0.0
	h.path = PackedVector3Array()
	var before: float = h.resource
	fight._tell("hurt", {"damage_type": 0, "part": 0.2}, {}, {})
	print("second look: a fifth of his life taken: resource %.1f, was %.1f" % [h.resource, before])
	await get_tree().create_timer(0.3).timeout
	_shot("hurt")
	var kind: Dictionary = h.second_resource()
	if kind.is_empty():
		print("second look: done, no second resource")
		return
	var HeroRes = preload("res://viewer/hero_resource.gd")
	if kind.points:
		var makes: Array = uses.filter(func(u): return HeroRes.points(u, int(kind.type)) > 0)
		var spends: Array = uses.filter(func(u): return not (u.by_points as Array).is_empty())
		await _second_bar(h, [makes[0], spends[0]])
		await _bar_shot(h, "bar_%d_points" % int(h.second))
		for i in 3:
			await _free(h)
			h.resource = h.resource_max
			h.skill_waits = {}
			var did: bool = h.skill(0)
			print("second look: %s used %s: %s" % [makes[0].name, did, h.second_resource()])
			await _bar_shot(h, "bar_%d_points" % int(h.second))
		_shot("points_full")
		await _free(h)
		h.resource = h.resource_max
		var spent: bool = h.skill(1)
		print("second look: %s used %s with %d points, x%.2f: %s" % [spends[0].name, spent, int(h._use.get("points", 0)), float(h._use.get("points_times", 1.0)), h.second_resource()])
		await _bar_shot(h, "bar_spent")
		_shot("points_spent")
	else:
		var pays: Array = uses.filter(func(u): return float(HeroRes.cost(fight.stats, u, int(kind.type)).cost) > 0.0)
		await _second_bar(h, [pays[0]])
		await _free(h)
		h.second = h.second_max
		h.resource = h.resource_max
		var can: String = h.skill_block(0)
		var did: bool = h.skill(0)
		print("second look: %s asks %.0f: with all \"%s\", used %s, then %s" % [pays[0].name, float(h.second_cost(0).cost), can, did, h.second_resource()])
		await _bar_shot(h, "bar_spent")
		await get_tree().create_timer(2.0).timeout      # a level gained by the kill lays the bar anew
		await _second_bar(h, [pays[0]])
		await _free(h)
		h.skill_waits = {}
		h.resource = h.resource_max
		h.second = 0.0
		print("second look: with none \"%s\", used %s" % [h.skill_block(0), h.skill(0)])
		await get_tree().create_timer(0.3).timeout
		_shot("too_little")
		await _bar_shot(h, "bar_little")
		await get_tree().create_timer(2.0).timeout
		print("second look: two seconds later %s" % h.second_resource())
	print("second look: done")


# The second resource as the bar shows it, once what it plays at a change is over; the number of the hero beside it.
func _bar_shot(h, name_: String) -> void:
	await get_tree().create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder, name_])
	print("second look: picture %s with %s" % [name_, h.second_resource()])


# A monster's own blow, waited for: what it takes of his life and what it gives of a resource that comes of blows.
func _true_blow(h, fight) -> void:
	var HeroRes = preload("res://viewer/hero_resource.gd")
	while h.down:
		await get_tree().process_frame
	var each: float = HeroRes.by_hurt(fight.stats, int(h.resource_type))
	if each <= 0.0:
		return
	var a := _target(fight, view.ambient, h)
	if a.is_empty():
		print("second look: no monster to strike him")
		return
	h.path = PackedVector3Array()
	h.position = (a.node as Node3D).position + Vector3(1.8, 0, 0)
	if a.has("arena"):
		a.arena.awake = true
	var f: Dictionary = fight._fight(a)      # turned on him, as when he comes near; the rest is its own
	if not f.is_empty() and String(f.state) == "idle":
		f.state = "chase"
		f.repath = 0.0
	print("second look: %d turned on him: shown %s, held %s, state %s, he may be struck %s" % [int(a.actor), (a.node as Node3D).visible, a.get("held", false), f.get("state", "none"), h.controlled])
	h.life = h.life_max
	h.resource = 0.0
	var t := 0.0
	while t < 15.0 and h.life >= h.life_max:
		h.resource = 0.0
		await get_tree().process_frame
		t += get_process_delta_time()
	var part: float = (h.life_max - h.life) / h.life_max
	print("second look: a true blow after %.1f s: %.1f of his life gone (%.1f %%), resource %.2f, by the rule %.2f: %s" % [t, h.life_max - h.life, part * 100.0, h.resource, each * part * 100.0,
		"no blow" if part <= 0.0 else "ok" if absf(h.resource - each * part * 100.0) < 0.5 else "FAIL"])
	_shot("true_blow")
	await get_tree().create_timer(0.4).timeout
	h.life = h.life_max


func _second_bar(h, uses: Array) -> void:
	view.set_bar(uses.map(func(u): return int(u.power)))
	var t := 0.0
	while t < 20.0 and not range(uses.size()).all(func(i): return i < h.skills.size() and int((h.skills[i] as Dictionary).get("power", 0)) == int(uses[i].power)):
		await get_tree().process_frame
		t += get_process_delta_time()
	print("second look: on the bar after %.1f s: %s" % [t, h.skills.map(func(u): return "%s %s" % [u.get("name", ""), u.get("unusable", "")])])


# --fight-look-moves=<power>[,<power>...]: the skills that carry the hero, each from the bar with a place set to go to, and
# pictures along the way (<power>_<n>.png, every 0.1 s).
func _moves_look(powers: Array) -> void:
	set_process(false)
	DirAccess.make_dir_recursive_absolute(folder)
	while view == null or view.hero == null or view.combat == null:
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(8.0).timeout
	var h = view.hero
	view.set_bar(powers.map(func(x): return int(x)))
	await get_tree().create_timer(4.0).timeout
	for u in h.skills:      # a look, not a play: every one is open to him
		u["level"] = 0
	for slot in powers.size():
		h.skill_waits[slot] = 0.0
		h.give_resource(1000.0)
		var from: Vector3 = h.position
		var best := from
		for i in 8:
			var to: Vector3 = from + Vector3(8, 0, 0).rotated(Vector3(0, 0, 1), TAU * i / 8.0)
			if h.storage.nav_straight(from, to) and view.level_floor(to) != null:
				best = to
				break
		h.move_to = best
		var did: bool = h.skill(slot)
		var top := 0.0
		var t := 0.0
		var n := 0
		while h.attacking > 0.0 and t < 6.0:
			top = maxf(top, h.aloft)
			if t >= n * 0.1 and n < 14:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s_%02d.png" % [folder, powers[slot], n])
				n += 1
			await get_tree().process_frame
			t += get_process_delta_time()
		print("moves look: %s (%s): used %s, block \"%s\", %.2f m of %.2f asked, %.2f m high, %.2f s" % [powers[slot], h.skills[slot].get("name", "?"), did, h.skill_block(slot),
			from.distance_to(h.position), from.distance_to(best), top, t])
		await get_tree().create_timer(1.0).timeout
	get_tree().quit()
