# S8 M13 (docs/10): the actors a scene's markers place (W3a), brought to life in play. Our own
# rules, not the game's (it runs its creatures on its servers):
# - an actor with an AnimKey_Neutral clip plays it, looping, each from its own random moment;
# - one that also has AnimKey_Walk wanders: it rests 3 to 9 s, then walks to a floor point up to
#   WANDER m from its home spot along a found path (nav_path), at its walk clip's speed;
# - walkers keep apart (M9): each frame a walker closer than the sum of two radii to another
#   walker, a resting actor or the hero is pushed out along the floor (never off it);
# - the hero keeps out of every actor's body the same way (hero.gd); resting actors stand fast.
extends Node3D

const Lamps = preload("res://viewer/lamps.gd")
const DungeonAffixes = preload("res://viewer/dungeon_affixes.gd")
const ClipAnim = preload("res://viewer/clip_anim.gd")
const Ragdoll = preload("res://viewer/ragdoll.gd")
const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const PoseFollowerScript = preload("res://viewer/pose_follower.gd")
const OneSkeleton = preload("res://viewer/one_skeleton.gd")
const ClothModifierScript = preload("res://viewer/cloth_modifier.gd")
const IgcMat = preload("res://viewer/igc_materials.gd")
const Near = preload("res://viewer/near.gd")
const CollisionFlags = preload("res://viewer/collision_flags.gd")
const Feet = preload("res://viewer/feet.gd")
const Reach = preload("res://viewer/reach.gd")
const UnseenRest = preload("res://viewer/unseen_rest.gd")
const ClipSound = preload("res://viewer/clip_sound.gd")
const AreaSound = preload("res://viewer/area_sound.gd")
const Traversal = preload("res://viewer/traversal.gd")
const LaidOver = preload("res://viewer/laid_over.gd")
const Thrown = preload("res://viewer/thrown.gd")

const WANDER := 6.0          # metres from home a wanderer may go
const WANDER_PLACES := 2000  # ours: a way no longer than twice that is found among so many
const CLIMB := 0.6           # metres a push may rise or fall
const HERO_RADIUS := 0.45

var storage                  # SwStorage
var hero: Node3D = null      # the hero (its position in scene space), or null
var actors := []             # {node, player, walk, speed, radius, home, path, path_i, rest, actor, held}
var traversal: Traversal = null   # the ways crossed by a deed of one's own, for the hero and those who lead him
var doors := {}              # actor SNO -> the actor entry (a DoorGizmoData with an AnimKey_Opening clip)


# `items`: {node (in its holder), holder, clips {idle, walk}}. Nodes move under this node.
func setup(p_storage, items: Array, p_hero: Node3D) -> Dictionary:
	storage = p_storage
	hero = p_hero
	traversal = Traversal.new(storage)
	if hero != null and "ambient" in hero:
		hero.set("ambient", self)   # the hero's steps keep out of the actors' bodies (hero.gd)
	return add(items)


# More actors (a chunk came into reach, scenes.gd): as setup's. Each remembers its holder, so that
# drop_holder lets go of a chunk's actors when the chunk is left behind.
func add(items: Array) -> Dictionary:
	var stats := {"posed": 0, "wanderers": 0}
	var first := actors.size()
	for it in items:
		var node: Node3D = it.node
		var holder: Node3D = it.holder
		var xf: Transform3D = holder.transform * node.transform
		if not _outlived.is_empty() and _is_away(int(it.get("actor", -1)), xf.origin):      # he went elsewhere, and stands there still
			node.free()
			continue
		holder.remove_child(node)
		add_child(node)
		node.transform = xf
		var a := {"came_at": xf.origin, "node": node, "player": null, "walk": false, "speed": 1.2, "radius": _body(int(it.get("actor", -1)), node),
			"home": xf.origin, "path": PackedVector3Array(), "path_i": 0, "rest": randf_range(1.0, 9.0),
			"scale": xf.basis.get_scale(), "actor": int(it.get("actor", -1)), "held": false, "holder": holder.get_instance_id()}
		if it.clips.has("near"):      # it falls apart, or flies off, as the hero comes so near (actor_fields.gd)
			a["near"] = float(it.clips.near)
			a["destroyable"] = true
			_shy.append(a)
		if it.clips.has("core_at"):
			a["marker_at"] = (xf * (it.clips.core_at as Transform3D).affine_inverse()).origin   # W3f: he stands as a piece of his prefab, off his marker
		if it.clips.has("box"):
			_box_on(a, xf * (it.clips.get("core_at", Transform3D.IDENTITY) as Transform3D).affine_inverse(), it.clips.box)
		if it.get("groups") is Array and not (it.groups as Array).is_empty():
			a["groups"] = it.groups   # the actor groups it was put out with (a spawner's: scenes.gd spawn_groups)
		# the side its marker gives it (MarkerActorData.ptMonsterActorData.eTeamIndex) goes before its kind's own: the knights
		# of Prava's escort are of a foe's kind (610819, eDefaultTeam 19), their markers have 2; the hero killed them all
		var team := int(it.get("team", -1))
		if team >= 0 and team != Stats.TEAM_FOES and Rules.flag("fight.marker_sides", true):
			a["team"] = team
			a["peace"] = true
		if int(it.get("spawner", 0)) > 0:
			a["spawner"] = int(it.spawner)   # the one at work it came out of (scenes.gd _spawn_tick)
		for k in ["rank", "no_loot", "no_xp", "said_traits", "said_tags", "out_fx", "gives_too"]:      # what its spawner's record says of it (combat.gd placements)
			if it.has(k):
				a[k] = it[k]
		if int(it.get("stance", 0)) > 0:
			a["stance"] = int(it.stance)   # the anim set his marker in a prefab gives him (townsfolk.gd)
		if it.has("marker"):
			a["spawn_marker"] = it.marker    # [marker set, marker] of the spawner
		if it.has("place"):
			a["place"] = int(it.place)   # its place in its group (population.gd)
		var skel: Skeleton3D = null
		var found := node.find_children("*", "Skeleton3D", true, false)
		if not found.is_empty():
			skel = found[0]
		var clips: Dictionary = it.clips
		# its deaths by the kind of damage, and its bones' solids for physics (scenes.gd
		# _read_ambient): the clip is made and the body handed over only as it dies (hurt)
		if clips.has("deaths"):
			a["deaths"] = clips.deaths
			var ahead: Dictionary = clips.get("anims", {})
			if not ahead.is_empty():
				a["deaths_made"] = {"path": ahead.path, "bones": ahead.bones, "made": ahead.deaths}
		_apart_of(a, clips)
		if clips.has("ragdoll"):
			a["ragdoll"] = clips.ragdoll
			a["physics"] = clips.get("physics", {})
		# a thing whose placed look has no bones (a barrel whole: its pieces are another look's
		# skinned mesh, scenes.gd _read_ambient "break_glb"): it gets its player as it breaks (_break)
		if skel == null and clips.has("death") and not (clips.get("break_glb", PackedByteArray()) as PackedByteArray).is_empty():
			a["breaks"] = clips
			a["corpse"] = clips.get("corpse", {})   # combat.gd _died: its pieces lie, then fade
		if skel == null and clips.has("worn"):
			IgcMat.wear(node, clips.worn)
			_laid_again(node)
		if skel != null:
			# M17: a generated NPC's parts follow its base skeleton
			var worn: Array = clips.get("parts_cloth", [])
			var made_parts: Array = clips.get("parts_made", [])
			var gi := 0
			for glb in clips.get("parts", []):
				var moves: Array = worn[gi] if gi < worn.size() else []
				_cloth_on(a, _wear(node, skel, glb, made_parts[gi] if gi < made_parts.size() else null, str(a.actor) if moves.is_empty() else ""), moves)
				gi += 1
			for h in clips.get("held", []):
				var thing := _in_hand(skel, h)
				if thing != null and clips.has("ally"):      # one who is no foe draws it for a fight (followers.gd)
					thing.visible = false
					(a.get_or_add("weapons", []) as Array).append(thing)
			if clips.has("worn"):
				IgcMat.wear(node, clips.worn)
			if clips.has("gaits"):
				a["gaits"] = clips.gaits
			if clips.has("ally"):
				a["ally"] = clips.ally
			_cloth_on(a, skel, clips.get("cloth", []))
			if not (clips.get("parts", []) as Array).is_empty():
				stats["dressed"] = int(stats.get("dressed", 0)) + 1
			_laid_again(node)
			var player := AnimationPlayer.new()
			node.add_child(player)
			var lib := AnimationLibrary.new()
			for k in clips:
				if is_clip(String(k)):
					lib.add_animation(k, looped(_anim_of(int(a.actor), String(k), clips[k], node, skel, clips.get("anims", {})), String(k)))
			if clips.has("open"):
				a["passes"] = float((clips.open as Dictionary).get("passes", 0.0))
			player.add_animation_library("", lib)
			if clips.has("tree"):
				player.set_meta("tree", clips.tree)      # clip_anim.gd blend
			if lib.has_animation("idle"):
				player.play("idle")
				player.seek(randf() * lib.get_animation("idle").length, true)
				stats.posed += 1
			a.player = player
			# a door: kept by actor SNO so an interaction (quest event 32) can open it
			if clips.has("open") and int(it.get("actor", -1)) > 0:
				doors[int(it.actor)] = a
				a.door = true
				if it.get("open", false) and _open(a):      # W6t: its marker's fDoorOpen
					open_already(a)
					a["stands_open"] = true
			# a wanderer needs a walk clip and a floor under it
			# (ours: the game's own rule for who strolls is not read; a person the player talks
			# to, ptMonsterData.fIsNPC, stays where the scene put him: Oswen by the stocks)
			if lib.has_animation("walk") and not _is_person(int(a.actor)) and storage.nav_floor(xf.origin + Vector3(0, 0, 0.5), 1) != null:
				a.walk = true
				stats.wanderers += 1
			if lib.has_animation("walk"):   # its pace, also for a person the quest sends somewhere
				var v: Vector3 = (clips.walk as Dictionary).get("velocity", Vector3.ZERO)
				if v.length() > 0.1:
					a.speed = v.length() * a.scale.x
			for g in ["walk", "run", "sprint"] + clips.keys().filter(func(k): return String(k).begins_with("way_")):      # how fast each gait's clip itself goes (_tempo)
				if lib.has_animation(g):
					var own: float = ((clips[g] as Dictionary).get("velocity", Vector3.ZERO) as Vector3).length() * a.scale.x
					if own > 0.1:
						(a.get_or_add("clip_pace", {}) as Dictionary)[g] = own
		if it.has("position"):
			a["put"] = true      # (scenes.gd place_actors: by a spawner, a quest, a group; no part of the world brings it again)
		if clips.has("walk") or clips.has("attack"):      # OURS: who goes or strikes is a living one
			Lamps.mark(node, Lamps.LIVING)
		actors.append(a)
		_stays_felled(a)
	if not Stats.may_read():
		return stats      # (the names are for the log alone: not read beside the worker's job)
	# which actors stand in the world, by name (for checks)
	var names := {}
	for a in actors.slice(first):
		var nm: String = storage.sno_name(int(a.actor))
		if nm == "":
			nm = str(a.actor)
		names[nm] = int(names.get(nm, 0)) + 1
	print("ambient: actors by name: ", names)
	# the people (generated NPCs): where each stands, whether it is drawn, how much it wears
	for a in actors.slice(first):
		var nm: String = storage.sno_name(int(a.actor))
		if nm.begins_with("NPC_"):
			var n: Node3D = a.node
			print("ambient: %s at %s, %s, %d meshes, %d skeletons" % [nm, n.position.snapped(Vector3.ONE * 0.1),
				"shown" if n.is_visible_in_tree() else "hidden", n.find_children("*", "MeshInstance3D", true, false).size(),
				n.find_children("*", "Skeleton3D", true, false).size()])
	return stats


# Whether an entry of what was read of an actor is one of the clips he plays: "hit", "attack", "run": a monster's own
# (combat.gd clip_slots); "attack1", "attack2"...: its further attacks (combat.gd monster().attacks' "slot"), "..._1_loop",
# "..._2" the further phases of one; "way_...": its moves between blows (monster_ways.gd); "enter": the clip one called in a fight comes in by (scenes.gd place_actors).
static func is_clip(k: String) -> bool:
	return k in ["idle", "walk", "run", "sprint", "ready", "open", "death", "hit", "flinch", "stunned", "talk", "enter"] or k.begins_with("attack") or k.begins_with("way_")


static func looped(anim: Animation, k: String) -> Animation:
	anim.loop_mode = Animation.LOOP_LINEAR if k in ["idle", "walk", "run", "sprint", "ready", "stunned", "talk"] or k.ends_with("_loop") else Animation.LOOP_NONE
	return anim


# An actor's clip as an animation: one for all of its kind that stand (18 grunts each made its own ten). None is changed
# once made: a death by another kind of blow is put into the one body's library in its place (_death_of).
var _anims := {}         # "actor|clip|the skeleton's path" -> WeakRef
# `ahead`: made on the worker already (scenes.gd _anims_ahead), for a skeleton of this name and size.
func _anim_of(actor: int, clip_name: String, clip: Dictionary, node: Node3D, skel: Skeleton3D, ahead := {}) -> Animation:
	var there := _ahead(ahead, clip_name, node, skel)
	if there != null:
		return there
	if actor <= 0:
		return ClipAnim.build(clip, node, skel)[0]
	var key := "%d|%s|%s|%d" % [actor, clip_name, node.get_path_to(skel), skel.get_bone_count()]
	var had: WeakRef = _anims.get(key)
	var anim: Animation = had.get_ref() if had != null else null
	if anim == null:
		anim = ClipAnim.build(clip, node, skel)[0]
		_anims[key] = weakref(anim)
	return anim


static func _ahead(ahead: Dictionary, name, node: Node3D, skel: Skeleton3D) -> Animation:
	if ahead.is_empty() or not (ahead.made as Dictionary).has(name) or int(ahead.bones) != skel.get_bone_count() or ahead.path != node.get_path_to(skel):
		return null
	return ahead.made[name]


# OURS: one of the hero's side, or a person, who went with the quest and stands far from where he came into the world stays
# when that place's chunk is left behind (Lorath of Prava's escort, 80 m from his marker beside her: he was gone, and phase 147
# of 578010 had nobody to talk with); no second one comes with the chunk. Once the hero is far from him he goes as the others.
const AWAY := 12.0           # metres
const AWAY_KEPT := 60.0      # metres from the hero
func _strayed(a: Dictionary) -> bool:
	if a.get("dead", false) or not is_instance_valid(a.get("node")) or not a.get("led_once", false) or hero == null:
		return false
	var at := (a.node as Node3D).position
	return (a.node as Node3D).visible and at.distance_to(a.get("came_at", at)) > AWAY and at.distance_to(hero.position) < AWAY_KEPT


# Those whom a chunk left behind did not take along (drop_holder). Kept apart: every actor that stands was looked through for
# each that came, 2,400 things of a part of Hell beside some thousands: 26 s in one frame.
var _outlived := []
func _is_away(actor: int, at: Vector3) -> bool:
	return _outlived.any(func(a): return is_instance_valid(a.node) and int(a.get("actor", -1)) == actor and a.get("led_once", false) \
		and not a.get("dead", false) and (a.get("came_at", Vector3.INF) as Vector3).distance_to(at) < 0.1)


# The actors that came with `holder` (a chunk left behind, scenes.gd) are freed.
func drop_holder(holder: Node3D) -> int:
	var id := holder.get_instance_id()
	var keep := []
	var n := 0
	for a in actors:
		if int(a.get("holder", 0)) != id and not (a.has("strayed") and not _strayed(a)):
			keep.append(a)
			continue
		if _strayed(a):
			a.holder = 0
			a["strayed"] = true
			keep.append(a)
			continue
		if a.get("leading", false) and is_instance_valid(a.node):   # on the way to a place the quest waits for them at
			a.holder = 0
			keep.append(a)
			continue
		n += 1
		_note_felled(a)
		for sno in doors.keys():
			if is_same(doors[sno], a):
				doors.erase(sno)
		if is_instance_valid(a.node):      # (its entry has none from now on, as if it were freed)
			(a.node as Node3D).visible = false
			_going.append(a.node)
			a.node = null
			a.player = null
	actors = keep
	_outlived = keep.filter(func(a): return int(a.get("holder", 0)) == 0)
	return n


# The nodes of those a chunk took along, freed over the next frames (rule load.actors_free_ms, ours): all at once they held a
# frame for 0.12 to 0.36 s in Hell, 3,000 to 12,000 nodes.
var _going := []
func _free_going(most_ms: float) -> void:
	var until := Time.get_ticks_usec() + int(most_ms * 1000.0)
	while not _going.is_empty():
		var node = _going.pop_back()
		if is_instance_valid(node):      # (it may have gone with what it stood under)
			(node as Node).free()
			if Time.get_ticks_usec() >= until:
				return


# Those marked "left_behind" go (scenes.gd _layer_tick: actors of the world's layers far behind the hero).
func drop_left() -> void:
	var keep := []
	for a in actors:
		if not a.get("left_behind", false):
			keep.append(a)
			continue
		_note_felled(a)
		for sno in doors.keys():
			if is_same(doors[sno], a):
				doors.erase(sno)
		if is_instance_valid(a.node):
			(a.node as Node).free()
	actors = keep


# One actor leaves the world (a follower whose phases are over).
func take_out(a: Dictionary) -> void:
	actors = actors.filter(func(o): return not is_same(o, a))
	if is_instance_valid(a.get("node")):
		(a.node as Node).free()


# A door the hero interacted with (quest event 32): play its opening clip once, then it stays open.
func open_door(actor_sno: int) -> bool:
	if not doors.has(actor_sno):
		return false
	return _open(doors[actor_sno])


# Every closed door whose body the hero comes within `reach` m of opens (ours: the game opens a
# door on a click or when the hero walks into it; `doors` keeps one per actor type, this every one).
func open_near(p: Vector3, reach: float) -> void:
	for a in actors:
		if not a.get("door", false) or a.get("opened", false) or not (a.node as Node3D).visible:
			continue
		var o: Vector3 = (a.node as Node3D).position
		if Vector2(p.x - o.x, p.y - o.y).length() < float(a.radius) + reach and absf(p.z - o.z) <= 2.5:
			_open(a)


# A door at a place (a quest's marker): two doors of one actor type are told apart by where they stand.
# One that stands open is not it: 583128:423, of the public game's world, is at the place of the quest's 752705:51.
func open_door_at(pos: Vector3) -> bool:
	for a in actors:
		if a.get("door", false) and not a.get("stands_open", false) and (a.node as Node3D).position.distance_to(pos) <= 1.0:
			return _open(a)
	return false


# Whether the player may operate this gizmo: DoorGizmoData.fGizmoPlayerOperable (a door without the
# field read counts as operable).
# The scene's actor that speaks a conversation's speaker: the one whose ActorDefinition.ptVOData
# names it as snoSpeaker (the monk in the stocks, NPC_Frac_Prologue_Monk_Stocks, speaks
# NPC_Frac_Prologue_Iosef), or the speaker's own actor. {} when none stands in the scene.
# A door opens for a person who walks up to it: DoorGizmoData.fDisableNonFriendlyOperation 0 lets
# others than the player operate it (the prologue's shed door has 0). Ours: the distance, the
# person's body plus the door's plus GIZMO_REACH, and that only a person sent somewhere by the
# quest uses doors (strollers keep to their side).
func _doors_for(walker: Dictionary) -> void:
	var at: Vector3 = (walker.node as Node3D).position
	for d in _doors_there():
		if not doors.has(int(d.get("actor", -1))) or d.get("opened", false):
			continue
		if not is_instance_valid(d.node) or (d.node as Node3D).position.distance_to(at) > float(walker.radius) + float(d.radius) + GIZMO_REACH:
			continue
		var f := _facts(int(d.actor))
		if not f.has("unread") and bool(f.others):
			_open(d)


# The doors among the actors: gathered when the list is another, or after a second. For each who walks on the quest's way
# every actor was asked for each kind of door, 3.5 ms a frame for one of them among 768 in Caldeum, and an escort has ten.
var _doors_list := []
var _doors_of = null
var _doors_many := -1
var _doors_till := 0
func _doors_there() -> Array:
	var now := Time.get_ticks_msec()
	if now >= _doors_till or not is_same(_doors_of, actors) or _doors_many != actors.size():
		_doors_till = now + 1000      # ours
		_doors_of = actors
		_doors_many = actors.size()
		_doors_list = actors.filter(func(d): return d.get("door", false))
	return _doors_list


# What an actor's record says (stats.gd facts): read by the worker with its clips; "unread" while it is not known.
func _facts(actor: int) -> Dictionary:
	if stats == null:
		stats = Stats.new(storage)
	return stats.facts(actor)


func _is_person(actor: int) -> bool:
	return actor > 0 and bool(_facts(actor).npc)


# The shown person or thing standing nearest to a place, within `reach` m; {} when none.
func actor_at(p: Vector3, reach: float) -> Dictionary:
	var best := {}
	var best_d := reach
	for a in actors:
		if not is_instance_valid(a.node) or not (a.node as Node3D).visible or a.player == null:
			continue
		var d := (a.node as Node3D).position.distance_to(p)
		if d < best_d:
			best_d = d
			best = a
	return best


func speaker_actor(speaker: int, near := Vector3.INF) -> Dictionary:
	var best := {}
	var best_d := INF
	for a in actors:
		var actor := int(a.get("actor", -1))
		if actor <= 0 or not is_instance_valid(a.node):
			continue
		# several may speak one speaker (the monk stands in the scene more than once, by the
		# story's stage): the one shown and nearest to `near`
		if (actor == speaker or int(_facts(actor).speaker) == speaker) and (a.node as Node3D).visible:
			var d := (a.node as Node3D).position.distance_to(near) if near != Vector3.INF else 0.0
			if d < best_d:
				best_d = d
				best = a
	return best


func operable(actor: int) -> bool:
	var f := _facts(actor)
	return not f.has("unread") and bool(f.operable)      # one not known yet: asked again


# The hero operates an actor he stands by: a closed door the player may operate opens.
func operate(a: Dictionary) -> bool:
	if a.has("fallen"):
		return ground != null and is_instance_valid(ground) and ground.take(a)
	if devices != null and devices.handles(a):
		return not devices.use(a).is_empty()
	if a.get("door", false) and not a.get("opened", false) and operable(int(a.actor)):
		return _open(a)
	return false


# How near the hero uses an actor (centre to centre): a person's flNPCInteractDistance
# (ActorDefinition.ptNPCData / ptMonsterData; 2.5 m on Oswen and Vani). A gizmo has none (a door's
# flOperationRadius is 0): GIZMO_REACH, GlobalData.flGizmoMinOperationRadius, from its body to his (without his own the clue of 1478572, phase 79, was out of
# reach by 7 cm where the ground ends before it).
const GIZMO_REACH := 1.0
const SPOT_NEAR := 0.3
var devices = null       # devices.gd (the play scene sets it)
var ground = null        # ground_loot.gd: what kills left (the play scene sets it)
func extra_things() -> Array:      # what is used and is no actor of the scene
	var fallen: Array = ground.things() if ground != null and is_instance_valid(ground) else []
	return fallen + spot_things if devices == null else fallen + spot_things + devices.things(self)


func interact_distance(a: Dictionary) -> float:
	if devices != null and devices.handles(a):
		return devices.reach(a)
	if a.has("traversal"):
		return float(a.traversal.radius)   # TraversalGizmoData.flOperationRadius
	var f := _facts(int(a.get("actor", -1)))
	var d := float(f.reach)
	# (a place of use, set_spot_things, has no body of its own: that of the actor it is for, as big as it stands: the blade of
	# 2402623, phase 415, 2511694, is three times its model, and was out of reach by 10 cm)
	var own := maxf(float(f.radius), 0.0) * (float(f.get("size", 1.0)) if a.has("spot") or not is_instance_valid(a.get("node")) else (a.node as Node3D).transform.basis.get_scale().x)
	return maxf(float(a.get("used_from", 0.0)), d if d > 0.0 else (own if a.has("spot") or f.has("off") else float(a.radius)) + maxf(GIZMO_REACH, _own_reach(a)) + _his_radius())      # (used_from: prologue.gd _reach_ways)


# The flOperationRadius of a gizmo of its own (switches 0.5 to 3.5 m, signs up to 5, doors up to 3; 0 in most): GIZMO_REACH is the least of it.
func _own_reach(a: Dictionary) -> float:
	return float(devices.facts(int(a.get("actor", -1))).get("own_reach", 0.0)) if devices != null else 0.0


# What using it takes (devices.gd takes): {seconds, text, bar}.
func takes(a: Dictionary) -> Dictionary:
	return devices.takes(a) if devices != null and not a.has("fallen") and not a.has("traversal") else {"seconds": 0.0}


# How much higher or lower than he it may stand: GlobalData.flNPCInteractHeight (5 m) for a person,
# flGizmoMaxHeightOperationDistance (4 m) for anything else.
func interact_height(a: Dictionary) -> float:
	var person: bool = not a.has("traversal") and not a.has("spot") and bool(_facts(int(a.get("actor", -1))).get("npc", false))
	return Globals.num(storage, "flNPCInteractHeight", 5.0) if person else Globals.num(storage, "flGizmoMaxHeightOperationDistance", 4.0)


# Where an actor is used: at its marker, or where its body stands when that lies beside it (ActorDefinition.wcylBounds.wpBase:
# the planks out of the ship's hold, 2447361, have their marker under a heap and a body of 2.8 m six metres on). OURS: the
# height stays the marker's.
func place_of(a: Dictionary) -> Vector3:
	var n := a.node as Node3D
	var off = null if a.has("spot") or a.has("traversal") or int(a.get("actor", -1)) <= 0 else _facts(int(a.actor)).get("off")
	if off == null:
		return n.position
	var p: Vector3 = n.transform * (off as Vector3)
	return Vector3(p.x, p.y, n.position.z)


func _his_radius() -> float:
	return float(hero.get("radius")) if hero != null and is_instance_valid(hero) and hero.get("radius") != null else 0.45


# Whether one can interact with the actor now: a closed door the player may operate, or an actor
# standing at one of `spots` (where the quest waits for a talk or an interaction).
func usable(a: Dictionary, spots: Array) -> bool:
	var n := a.node as Node3D
	if not is_instance_valid(n) or not n.visible:
		return false
	if a.has("traversal") or a.has("fallen"):
		return true
	if a.get("kept", false):
		return false
	if a.has("fight") and not (String(a.fight.get("state", "idle")) in ["idle", "home", "dead"]):      # a foe who fights is struck, not spoken to
		return false
	if a.has("spot"):
		return (a.spot in spots) and _spot_bare(a)
	if devices != null and devices.handles(a):      # (a chest has a door's clip)
		if devices.usable(a):
			return true
	elif a.get("door", false) and not a.get("opened", false) and operable(int(a.actor)):
		return true
	# the actor placed by the quest's marker stands on it (SPOT_NEAR m: the monk in the stocks
	# stands 0.9 m from Oswen)
	for s in spots:
		if _talk_beside(a, s):
			continue
		if Reach.apart(n.position, s) <= (Rules.num("talks.own_marker", 1.0) if a.get("door", false) else SPOT_NEAR):   # a gate's middle is off its marker, and one that stands open is used all the same
			return true
	if not may_speak(int(a.get("actor", -1))):
		return false
	# a person or a thing of service (vendors.gd: a shop, a craftsman, a healer, the stash)
	if offers_service(a):
		return true
	# a person with talks of their own (talks.gd), unless the quest is walking them somewhere
	return has_talks(a)


var vendors = null       # vendors.gd (the prologue sets it)
func offers_service(a: Dictionary) -> bool:
	if vendors == null or a.get("leading", false) or a.get("dead", false):
		return false
	# an actor not asked about yet is read from the records: not beside a job of the worker
	var loop = Engine.get_main_loop()
	var game = loop.root.get_node_or_null("Game") if loop is SceneTree else null   # no autoload name when a script runs alone
	# (known is asked first: `busy` counts as asking for the worker)
	if game != null and not vendors.knows_service(int(a.get("actor", -1))) and game.busy:
		return false
	return vendors.category(int(a.get("actor", -1))) != ""


# Whether an actor of this record may offer a service or a talk in this frame: asked once a frame for each
# record, not for each of the thousand things that stand about. True as well while its record is not read
# yet: then offers_service, has_talks and vendors.gd are asked as ever, and read it when they can.
var _may := {}
var _may_frame := -1
func may_speak(actor: int) -> bool:
	if _may_frame != Engine.get_process_frames():
		_may_frame = Engine.get_process_frames()
		_may.clear()
	if not _may.has(actor):
		_may[actor] = (vendors != null and (not vendors.knows_service(actor) or vendors.category(actor) != "")) \
			or (talks != null and not talks.of_actor(actor).is_empty())
	return _may[actor]


# Those of the actors who may (the marks over heads and on the minimap go through them each frame). Chosen anew
# when the actors are others, and every SPEAKERS_EACH s (ours) for what their records and the story say since.
const SPEAKERS_EACH := 0.25
var _speakers := []
var _speakers_of = null
var _speakers_n := -1
var _speakers_at := 0
func speakers() -> Array:
	var now := Time.get_ticks_msec()
	if is_same(_speakers_of, actors) and actors.size() > _speakers_n and now - _speakers_at < SPEAKERS_EACH * 1000.0:
		# (some came, as they do each frame while a part of the world is put down: these alone are asked)
		var came := actors.slice(_speakers_n).filter(func(a): return may_speak(int(a.get("actor", -1))))
		_speakers_n = actors.size()
		if not came.is_empty():
			_speakers = _speakers + came
	elif not is_same(_speakers_of, actors) or _speakers_n != actors.size() or now - _speakers_at >= SPEAKERS_EACH * 1000.0:
		_speakers_of = actors
		_speakers_n = actors.size()
		_speakers_at = now
		_speakers = []
		var may := {}      # by kind: 768 stand in Caldeum, of some 200
		for a in actors:
			var kind := int(a.get("actor", -1))
			var yes = may.get(kind)
			if yes == null:
				yes = may_speak(kind)
				may[kind] = yes
			if yes:
				_speakers.append(a)
	return _speakers


## Those of speakers() within `far` m of `p` on the ground or little more, in the same order. The marks over the heads and the
## minimap ask each frame for the few by the hero; all were gone through each time. Looked up anew every
## NEAR_EACH s (ours), sooner when `p` has moved; whoever may have come meanwhile is within the margin.
const NEAR_EACH := 0.25
const NEAR_MARGIN := 8.0
var _speakers_near := {}      # far -> [when (ms), p, the list it is of, those near]
func speakers_near(p: Vector3, far: float) -> Array:
	var all := speakers()
	var now := Time.get_ticks_msec()
	var e: Array = _speakers_near.get(far, [])
	if e.is_empty() or now - int(e[0]) >= NEAR_EACH * 1000.0 or not is_same(e[2], all) or (e[1] as Vector3).distance_squared_to(p) > NEAR_MARGIN * NEAR_MARGIN / 16.0:
		var most := (far + NEAR_MARGIN) * (far + NEAR_MARGIN)
		var at := Vector2(p.x, p.y)
		e = [now, p, all, all.filter(func(a):
			if not is_instance_valid(a.node):
				return false
			var o: Vector3 = (a.node as Node3D).position
			return Vector2(o.x, o.y).distance_squared_to(at) <= most)]
		_speakers_near[far] = e
	return e[3]


var talks = null
func has_talks(a: Dictionary) -> bool:
	return talks != null and not a.get("leading", false) and not a.get("dead", false) and not talks.of_actor(int(a.get("actor", -1))).is_empty()


# The usable actor nearest to `p` within its interact distance (the one the prompt names), or {}.
# Asked each frame are those in whose reach he may soon be (_in_reach).
func focus(p: Vector3, spots: Array) -> Dictionary:
	var best := {}
	var best_d := INF
	for a: Dictionary in _in_reach(p):
		if not is_instance_valid(a.node):
			continue
		var o := place_of(a)
		var d := Vector2(p.x - o.x, p.y - o.y).length()
		# (what he can be used for is asked last: of the 48 near the hero in Caldeum it took 7 ms a frame)
		if d < best_d and absf(p.z - o.z) <= interact_height(a) and d <= interact_distance(a) and usable(a, spots):
			best_d = d
			best = a
	for a in extra_things():
		if not is_instance_valid(a.node):      # (the world is being left)
			continue
		var o: Vector3 = (a.node as Node3D).position
		var d := Vector2(p.x - o.x, p.y - o.y).length()
		if d <= interact_distance(a) and absf(p.z - o.z) <= interact_height(a) and d < best_d and usable(a, spots):
			best_d = d
			best = a
	return best if not best.is_empty() else traversal_near(p)


# Those in whose interact distance `p` is or may soon be, in the actors' order: chosen among all within FOCUS_WITHIN m, or the
# farthest interact distance met with so far; anew every REACH_EACH s, when he has gone a third of REACH_MARGIN or some went;
# of those who come only they are asked. In Hell hundreds of plain things stand by him, and each was asked how far it reaches
# every frame: 45 ms for 784. Ours: the three measures.
const FOCUS_WITHIN := 12.0      # m
const REACH_EACH := 0.25        # s
const REACH_MARGIN := 3.0       # m
var _reach_most := 0.0
var _reached := []              # those chosen
var _reached_of = null          # the list they are of, how many it had, when (ms) and where he was
var _reached_n := 0
var _reached_at := 0
var _reached_from := Vector3.ZERO
func _in_reach(p: Vector3) -> Array:
	var now := Time.get_ticks_msec()
	var among: Array
	if is_same(_reached_of, actors) and actors.size() >= _reached_n and now - _reached_at < REACH_EACH * 1000.0 \
			and Vector2(p.x - _reached_from.x, p.y - _reached_from.y).length() <= REACH_MARGIN / 3.0:
		if actors.size() == _reached_n:
			return _reached
		among = actors.slice(_reached_n)
	else:
		if _where_frame != Engine.get_process_frames() or _where.other(actors):
			_look_where()
		among = _where.near(p, maxf(FOCUS_WITHIN, _reach_most)).map(func(i): return actors[i])
		_reached = []
		_reached_of = actors
		_reached_at = now
		_reached_from = p
	_reached_n = actors.size()
	var by_kind := {}      # the reach of a kind's record; those that reach by their own body are not in it
	for a: Dictionary in among:
		if not is_instance_valid(a.node):
			continue
		var o := place_of(a)
		var d := Vector2(_reached_from.x - o.x, _reached_from.y - o.y).length()
		var kind := int(a.get("actor", -1))
		var r: float
		if a.has("traversal") or a.has("spot"):
			r = interact_distance(a)
		else:
			if not by_kind.has(kind):
				by_kind[kind] = devices.reach(a) if devices != null and devices.handles(a) else float(_facts(kind).reach)
			r = by_kind[kind]
			if r <= 0.0 and not (devices != null and devices.handles(a)):
				r = interact_distance(a)
		_reach_most = maxf(_reach_most, r)
		if d <= r + REACH_MARGIN:
			_reached.append(a)
	return _reached


# What the quest waits to be used and the scene shows no actor for: a thing that is only an effect or a light (the
# blood petals in the chapel, quest 652901, phase 74: Frac_Prologue_BloodPetals_NoSymbol). It is used at its marker, by a click or
# the key, as any other; while an actor one can use stands there, that one is.
var spot_things := []

func set_spot_things(things: Array, whose := "") -> void:   # [{"at", "actor"}]; `whose`: another than the quest in play (local_events.gd)
	for a in spot_things:
		if a.get("whose", "") == whose:
			(a.node as Node).queue_free()
	spot_things = spot_things.filter(func(a): return a.get("whose", "") != whose)
	for t in things:
		var n := Node3D.new()
		n.name = "QuestSpot"
		add_child(n)
		n.position = t.at
		spot_things.append({"node": n, "player": null, "radius": 0.0, "actor": int(t.actor), "spot": t.at, "talk": t.get("talk", false), "walk": false, "held": false, "whose": whose})


# Whether the place `s` is that of a talk with somebody else and `a` a thing by him: Lilith's petals lie at Elias' feet, and
# are nothing to use while he is to be talked to (574680, phase 165).
func _talk_beside(a: Dictionary, s: Vector3) -> bool:
	for t in spot_things:
		if t.spot == s and t.get("talk", false) and int(t.actor) != int(a.get("actor", -1)) and stats != null:
			var who: Dictionary = stats.facts(int(t.actor))
			var it: Dictionary = stats.facts(int(a.get("actor", -1)))
			return not who.has("unread") and not it.has("unread") and bool(who.get("monster", false)) and not bool(it.get("monster", false))
	return false


func _spot_bare(s: Dictionary) -> bool:
	if s.get("talk", false):   # a talk is a person's, unless its marker's actor is a thing (the board of sins, quest 669615)
		var facts: Dictionary = stats.facts(int(s.actor)) if stats != null else {"unread": true}
		if facts.has("unread") or (facts.get("monster", false) and not facts.get("still", false)):
			return false
	for a in actors:
		if int(a.get("actor", -1)) == int(s.actor) and is_instance_valid(a.get("node")) and (a.node as Node3D).visible \
				and Reach.apart((a.node as Node3D).position, s.spot) <= Rules.num("talks.own_marker", 1.0):
			return false
	return true


## The traversal one can use from `p`, {} when there is none.
func traversal_near(p: Vector3) -> Dictionary:
	var best := {}
	var best_d := INF
	for a in traversal.gizmos(self) if traversal != null else []:
		var o: Vector3 = (a.node as Node3D).position
		var d := Vector2(p.x - o.x, p.y - o.y).length()
		if d <= interact_distance(a) and absf(p.z - o.z) <= interact_height(a) and d < best_d:
			best_d = d
			best = a
	return best


# The actor under a ray (scene space): the first whose body the ray passes through, among those one
# can interact with: closed doors the player may operate, and the actors standing at `spots` (the
# places the quest waits for a talk or an interaction at). Ours: the body is a cylinder of the
# actor's radius (at least PICK_MIN m), PICK_HEIGHT m tall.
const PICK_MIN := 0.6
const PICK_HEIGHT := 2.4
func pick(o: Vector3, d: Vector3, spots: Array) -> Dictionary:
	var cands := []
	for a in actors:
		if usable(a, spots):
			cands.append(a)
	cands.append_array(extra_things().filter(func(a): return usable(a, spots)))
	if traversal != null:
		cands.append_array(traversal.gizmos(self))
	if cands.is_empty():
		return {}
	for i in 1200:
		var p := o + d * (0.25 * i)
		for a in cands:
			var c := place_of(a)
			var wide := float(a.radius) if c == (a.node as Node3D).position else float(_facts(int(a.actor)).radius)
			if p.z >= c.z - 0.2 and p.z <= c.z + PICK_HEIGHT and Vector2(p.x - c.x, p.y - c.y).length() <= maxf(wide, PICK_MIN):
				return a
	return {}


func _open(a: Dictionary) -> bool:
	if a.get("opened", false) or a.get("kept", false) or a.get("opening", false):      # (kept: for a quest, quest_doors.gd)
		return false
	var player: AnimationPlayer = a.player
	if player == null or not player.has_animation("open"):
		return false
	player.play("open")
	_shows_opening(a, "opening", player.get_animation("open").length)
	_throw(a, a.get("open_thrown", []), Vector3.INF)
	if _facts(int(a.actor)).get("gate", false) and _moves_nothing(player.get_animation("open")):      # (a switch stays where it is)
		a["opening"] = true      # nobody goes through till it is gone
		a.walk = false
		_sink(a)
		print("ambient: the gate %d at %s goes down" % [int(a.actor), (a.node as Node3D).position.snapped(Vector3.ONE * 0.1)])
		return true
	a.walk = false
	if float(a.get("passes", 0.0)) > 0.0:      # its pieces swing and fall (scenes.gd _with_vat): nobody goes through till they lie
		a["opening"] = true
		var tw := (a.node as Node3D).create_tween()
		tw.tween_interval(float(a.passes))
		tw.tween_callback(_opened.bind(a))
		a["opens"] = tw
	else:
		_opened(a)
	print("ambient: opening door %d at %s" % [int(a.actor), (a.node as Node3D).position.snapped(Vector3.ONE * 0.1)])
	return true


# B.1: an open door no longer blocks the hero's body (one that stays solid when used: devices.gd).
func _opened(a: Dictionary) -> void:
	a.opening = false
	a.erase("opens")
	if not a.get("solid_after", false):
		a.radius = 0.0
	a.opened = not a.get("again", false)


## A door that stands open from the start, from a save: its clip at its end.
func open_already(a: Dictionary) -> void:
	if a.get("opens") is Tween:
		(a.opens as Tween).kill()
		_opened(a)
	var player: AnimationPlayer = a.player
	player.advance(player.get_animation("open").length)
	_shows_opening(a, "opened", 1.0)


# The effects of its opening (state_looks.gd "opening"), for as long as the clip runs.
func _shows_opening(a: Dictionary, what: String, seconds: float) -> void:
	if not Rules.flag("effects.openings", true) or not is_instance_valid(a.get("node")) or not (a.node as Node).is_inside_tree():
		return
	var shows: Dictionary = a.get_or_add("shows", {})
	shows.erase("opening")
	shows[what] = {"left": INF, "clip": false}
	(a.node as Node).get_tree().create_timer(maxf(Rules.num("effects.opening_least", 3.0), seconds)).timeout.connect(func():
		shows.erase(what)
		if shows.is_empty() and is_same(a.get("shows"), shows):
			a.erase("shows"))


# A gate whose clip moves nothing: its motion is not stored here, or is kept in a way not read yet. OURS meanwhile: it sinks into the ground and is gone.
static func _moves_nothing(clip: Animation) -> bool:
	for t in clip.get_track_count():
		if clip.track_get_type(t) == Animation.TYPE_BLEND_SHAPE:
			return false
		if not (clip.track_get_type(t) in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]):
			continue
		var first = clip.track_get_key_value(t, 0) if clip.track_get_key_count(t) > 0 else null
		for k in range(1, clip.track_get_key_count(t)):
			if not first.is_equal_approx(clip.track_get_key_value(t, k)):
				return false
	return true


func _sink(a: Dictionary) -> void:
	var node: Node3D = a.node
	var seconds := Rules.num("world.gate_sinks", 2.0)
	var tw := node.create_tween()
	tw.tween_property(node, "position:z", node.position.z - 8.0, seconds).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(func():
		node.visible = false
		a.radius = 0.0
		a.opening = false
		a.opened = true)


# B.2: a hit near `from`: the nearest actor with a `death` clip dies (body removed, death played once).
# The hero's hit lands on the nearest actor within reach that can be harmed (stats.gd: a person
# takes none, a thing breaks at once, a monster loses `share` of its whole life and dies at none left).
const Stats = preload("res://viewer/stats.gd")
const ActorFields = preload("res://viewer/actor_fields.gd")
const GroundSounds = preload("res://viewer/ground_sounds.gd")
var stats: Stats = null
var level := 1               # the monsters' level (the hero's)
var last_hit := {}           # the actor hit last, for the HUD's target bar
var last_hit_at := -1000.0   # when (s, Time ticks)
func life_of(a: Dictionary) -> float:
	if not a.has("life_max"):
		if stats == null:
			stats = Stats.new(storage)
		if not stats.knows(int(a.get("actor", -1))):
			return -1.0 if a.get("destroyable", false) else 0.0      # the worker reads its record first (combat.gd meet_waiting): asked again
		# the hero's own level, asked now: `level` came with his first blow, and a foe met before it had a life of level 1
		if is_instance_valid(hero) and "level" in hero:
			level = Stats.monster_level(int(hero.level))
		a.life_max = stats.actor_life(int(a.get("actor", -1)), level, int(a.get("rank", 0)))
		var said: Dictionary = stats.facts(int(a.get("actor", -1)))      # what keeps him from harm (actor_fields.gd)
		if said.has("unhurt") or said.has("undying"):
			a["kept_from_harm"] = said
		DungeonAffixes.meet(a)      # (longer lives and barriers, by the dungeon he is in)
		a.life = a.life_max
	return a.life_max


# The nearest actor that can be harmed with its body within `reach` m of `from`; {} when none.
# An actor a blow can land on: alive, shown, with a death to play and life to lose.
func harmable(a: Dictionary) -> bool:
	if a.is_empty() or not is_instance_valid(a.get("node")):
		return false
	if a.get("held", false) or a.get("dead", false) or a.get("peace", false) or not (a.node as Node3D).visible:
		return false      # ("peace": the quest has him talk first, or he goes with the hero)
	return (a.has("breaks") or a.get("destroyable", false) or (a.player != null and a.player.has_animation("death"))) and life_of(a) != 0.0 \
		and not (a.has("kept_from_harm") and ActorFields.unhurt(a, a.kept_from_harm))


# The actor a blow can land on under the cursor's ray (a monster, a thing that breaks): the first
# whose body the ray passes, as pick() finds the ones to use.
func pick_foe(o: Vector3, d: Vector3) -> Dictionary:
	var cands := []
	var dn := d.normalized()
	for a in actors:
		# only those the ray passes near (a scene holds a thousand things that break: the march
		# below is not walked for each)
		if not is_instance_valid(a.get("node")):
			continue
		var to: Vector3 = (a.node as Node3D).position - o
		var along := to.dot(dn)
		if along < 0.0 or (to - dn * along).length() > maxf(float(a.get("radius", 0.0)), PICK_MIN) + PICK_HEIGHT:
			continue
		if harmable(a):
			cands.append(a)
	if cands.is_empty():
		return {}
	for i in 1200:
		var p := o + d * (0.25 * i)
		for a in cands:
			var c: Vector3 = (a.node as Node3D).position
			if p.z >= c.z - 0.2 and p.z <= c.z + PICK_HEIGHT and Vector2(p.x - c.x, p.y - c.y).length() <= maxf(float(a.radius), PICK_MIN):
				return a
	return {}


# `shut`: whether something stands between that one and `from` (combat.gd barred), asked of living ones.
func target_near(from: Vector3, reach: float, shut := Callable()) -> Dictionary:
	# OURS: a monster in reach before a thing that breaks (a blow with no foe named is meant
	# for the foe, not for the snow pile that lies nearer); a thing only when no monster is in reach.
	var best: Dictionary = {}
	var best_d := INF
	var thing: Dictionary = {}
	var thing_d := INF
	for a in actors:
		if not is_instance_valid(a.get("node")):
			continue
		var d: float = Reach.apart((a.node as Node3D).position, from) - float(a.radius)
		if d > reach or not harmable(a):
			continue
		if life_of(a) > 0.0:
			if d < best_d and not (shut.is_valid() and shut.call(a, from)):
				best_d = d
				best = a
		elif d < thing_d:
			thing_d = d
			thing = a
	return best if not best.is_empty() else thing


# `damage` taken from an actor's life; a thing that is no monster breaks at once.
# `damage_type`: the blow's kind (eDamageType), which picks the death among the actor's
# (combat.gd deaths); `from`: where the blow came from (INF: unknown), the way its body is pushed.
func hurt(a: Dictionary, damage: float, damage_type := 0, from := Vector3.INF) -> void:
	if a.is_empty() or a.get("dead", false):
		return
	if life_of(a) > 0.0:
		var least := 1.0 if a.has("kept_from_harm") and ActorFields.undying(a, a.kept_from_harm) else 0.0      # (fCannotDie)
		a.life = maxf(maxf(float(a.get("life_floor", 0.0)), least), float(a.life) - damage)   # (the floor: a boss before his turn, side_quests.gd)
		last_hit = a
		last_hit_at = Time.get_ticks_msec() / 1000.0
		print("ambient: hit %d for %.1f, life %.0f of %.0f" % [int(a.get("actor", -1)), damage, float(a.life), float(a.life_max)])
		if float(a.life) > 0.0:
			_stage(a, from)
			return
	else:
		print("ambient: broke %d" % int(a.get("actor", -1)))
	a.dead = true
	a["died_at"] = Felled.now()
	if a.has("breaking"):
		a["killed_by"] = [damage_type, from]
		a.radius = 0.0
		a.walk = false
		if _broken.has(int(a.actor)):
			_break_shown(a)
		else:
			a["broke_at"] = Time.get_ticks_msec()   # its breaking is still being read: it stands until then (_breaking_tick)
			_late.append(a)
			_ask_breaking(int(a.actor), true)
			return
	_come_apart(a, damage_type, from)


# A blow took it under the share of its life where the next stage of its going to pieces comes (combat.gd stages): its look
# changes, and what the stage puts out, its sounds and its particles come. Several passed at one blow: the last one shows.
func _stage(a: Dictionary, from: Vector3) -> void:
	var share := float(a.life) / maxf(1.0, float(a.life_max))
	var s := {}
	while not (a.get("stages", []) as Array).is_empty() and share < float(a.stages[0].share):
		s = a.stages[0]
		a.stages = (a.stages as Array).slice(1)
	if s.is_empty():
		return
	var ready = a.get("ready")
	print("ambient: %d comes to pieces, the stage of %.2f: look %d, %d things%s" % [int(a.get("actor", -1)), float(s.share), int(s.look), (s.thrown as Array).size(),
		"" if ready != null else " (not read yet)"])
	if s.has("look_glb"):
		_dead_look(a, s.look_glb, int(s.look), ready.looks.get(int(s.look)) if ready != null else null)
	if ready != null:
		_throw(a, s.thrown, from)
		if ready.shows.has(int(s.group)):
			_shown(a, ready.shows[int(s.group)])


# Worker: the sounds and particles of the effect groups of these stages, group -> as _breaking_read gives them.
static func stage_shows(st, view: Node, stages: Array, topology: int) -> Dictionary:
	var all := {}
	for s in stages:
		var out := {"sounds": [], "streams": {}, "particles": [], "defs": {}}
		_break_events(st, [{"__type": "TriggerEventAddEffectGroup", "snoEffectGroup": {"sno": int(s.group)}}], 0.0, topology, 0, out)
		_break_read(st, view, out)
		all[int(s.group)] = out
	return all


# What the death shows: the pieces, the clip, the fall; without a clip the thing is gone.
func _come_apart(a: Dictionary, damage_type: int, from: Vector3) -> void:
	var broke: bool = a.has("breaks")
	if broke:
		_break(a)
	var death := _death_of(a, damage_type)
	if not broke and death.has("look_glb"):
		_dead_look(a, death.look_glb, int(death.get("look", -1)), a.ready.looks.get(int(death.get("look", -1))) if a.get("ready") != null else null)
	if a.player != null and (a.player as AnimationPlayer).has_animation("death"):
		(a.player as AnimationPlayer).play("death")
	elif is_instance_valid(a.node):
		(a.node as Node3D).visible = false   # no pieces to show: it is gone
	_throw(a, death.get("thrown", []), from)
	if not a.has("throw_late"):
		a.erase("ready")      # (the models go with the last of its kind)
	_fall(a, death, from)
	a.radius = 0.0
	a.walk = false


# ---------------------------------------------------------------- what is made ready before one comes apart
# The model of the look a death changes to and the things a death or an opening puts out (thrown.gd) are made on the worker,
# but not with the world: OURS, a foe's once he fights or was struck, a thing's once the hero is within
# world.apart_within m. All of a kind share them, and they go with the last that holds them.
const APART_EVERY := 0.25
var _apart := {}          # actor -> WeakRef of its Thrown
var _apart_wait := {}     # actor -> those of the kind that wait for it
var _apart_reading := false
const APART_MOST := 150         # ours
var _apart_next := 0


# What `a` may need: remembered from the clips read of it.
func _apart_of(a: Dictionary, clips: Dictionary) -> void:
	if clips.has("open_thrown"):
		a["open_thrown"] = clips.open_thrown
	if clips.has("thrown_at"):
		a["thrown_at"] = clips.thrown_at
	if clips.has("stages"):
		a["stages"] = clips.stages
	if clips.has("stages") or Thrown.has_any(clips.get("deaths", {}), clips.get("open_thrown", [])):
		a["apart"] = true
		_can_part.append(a)


func _apart_tick(dt: float) -> void:
	# (all of them once in APART_EVERY s, so many a frame, no more than APART_MOST: nearly every thing in Hell can)
	var n := mini(clampi(ceili(_can_part.size() * dt / APART_EVERY), 1, APART_MOST), _can_part.size())
	if _apart_next >= _can_part.size():
		_apart_next = 0
		_can_part = _can_part.filter(func(a): return is_instance_valid(a.node))
		n = mini(n, _can_part.size())
	for a in _can_part.slice(_apart_next, _apart_next + n):
		if not a.has("ready") and not a.get("dead", false) and not a.get("opened", false) and _apart_soon(a):
			_ask_apart(a)
	_apart_next += n
	if _apart_wait.is_empty() or _apart_reading:
		return
	var game := _game()
	var view := _view()
	if game == null or view == null or game.busy:
		return
	var actor: int = _apart_wait.keys()[0]
	var one: Dictionary = _apart_wait[actor][0]
	var deaths: Dictionary = one.get("deaths", {})
	var opens: Array = one.get("open_thrown", [])
	var stages: Array = one.get("stages", [])
	if not stages.is_empty():
		deaths = deaths.duplicate()
		for i in stages.size():
			deaths["stage%d" % i] = stages[i]
	var tex: int = game.scene_texture_size() if int(view.tex_max) < 0 else int(view.tex_max)
	var l := int(view.lod)
	var t := Time.get_ticks_msec()
	_apart_reading = game.run(func():
		var fight = load("res://viewer/combat.gd").new(game.storage)
		var made = Thrown.read(view, game, fight, deaths, opens, l, tex)
		if not stages.is_empty():
			made.shows = stage_shows(game.storage, view, stages, fight.topology_of(actor))
		return made, func(r):
		_apart_reading = false
		if r is Thrown:
			_apart[actor] = weakref(r)
			print("ambient: %d can come apart: %d looks, %d things to put out, read in %d ms" % [actor, r.looks.size(), r.things.size(), Time.get_ticks_msec() - t])
		for a in _apart_wait.get(actor, []):
			a["ready"] = r if r is Thrown else null
			if a.has("throw_late"):
				var late: Array = a.throw_late
				a.erase("throw_late")
				if is_instance_valid(a.get("node")) and Time.get_ticks_msec() - int(late[2]) < Rules.num("play.break_wait", 2.0) * 1000.0:
					_throw(a, late[0], late[1])
				a.erase("ready")
		_apart_wait.erase(actor))


func _apart_soon(a: Dictionary) -> bool:
	if not is_instance_valid(a.get("node")):
		return false
	if a.has("life_max") and float(a.life) < float(a.life_max):
		return true
	if a.has("fight") and not (String(a.fight.get("state", "idle")) in ["idle", "home", "dead"]):
		return true
	if hero == null or not is_instance_valid(hero) or hero.position.distance_to((a.node as Node3D).position) > Rules.num("world.apart_within", 12.0):
		return false
	var facts := _facts(int(a.get("actor", -1)))
	return not facts.has("unread") and not bool(facts.get("monster", false))


func _ask_apart(a: Dictionary) -> void:
	var actor := int(a.get("actor", -1))
	var had = (_apart[actor] as WeakRef).get_ref() if _apart.has(actor) else null
	if had != null:
		a["ready"] = had
	elif not _apart_wait.has(actor):
		_apart_wait[actor] = [a]
	elif not (_apart_wait[actor] as Array).any(func(b): return is_same(a, b)):
		_apart_wait[actor].append(a)


# The things of a death or an opening come out; when they are not read yet, as soon as they are (play.break_wait s at the most).
func _throw(a: Dictionary, list: Array, from: Vector3) -> void:
	if list.is_empty() or not is_instance_valid(a.get("node")) or not Rules.flag("world.thrown", true):
		return
	if a.get("ready") == null:
		a.erase("ready")
		_ask_apart(a)
		if not a.has("ready"):
			a["throw_late"] = [list, from, Time.get_ticks_msec()]
			return
	var n: int = a.ready.show(self, a.node, list, from, a.get("thrown_at", {}))
	print("ambient: %d puts out %d things" % [int(a.get("actor", -1)), n])


# The death of the kind of damage that killed `a` (its own clip put in the player's "death"),
# or the plain one; {} when the actor has none listed (its loaded "death" clip plays as it is).
# Returns the death's entry {clip, fx, key}.
func _death_of(a: Dictionary, damage_type: int) -> Dictionary:
	var all: Dictionary = a.get("deaths", {})
	var d: Dictionary = all.get(damage_type, all.get(-1, {}))
	if d.is_empty() or a.get("player") == null or not is_instance_valid(a.get("node")):
		return d
	var skels := (a.node as Node3D).find_children("*", "Skeleton3D", true, false)
	var player: AnimationPlayer = a.player
	if skels.is_empty() or not player.has_animation_library(""):
		return d
	var kind: int = damage_type if all.has(damage_type) else -1
	var anim: Animation = _ahead(a.get("deaths_made", {}), kind, a.node, skels[0])
	if anim == null:
		anim = ClipAnim.build(d.clip, a.node, skels[0])[0]
	anim.loop_mode = Animation.LOOP_NONE
	var lib := player.get_animation_library("")
	if lib.has_animation("death"):
		lib.remove_animation("death")
	lib.add_animation("death", anim)
	a["death_key"] = String(d.get("key", ""))   # which death plays under "death" (clip_sound.gd _follow)
	print("ambient: %d dies by %s (damage kind %d)" % [int(a.get("actor", -1)), String(d.get("key", "")), damage_type])
	return d


# The body handed to physics when the death's effects say so (TriggerEventEnableRagdoll, after
# its delay) and the actor's bones have solids (ragdoll.gd). The push is away from `from`.
func _fall(a: Dictionary, death: Dictionary, from: Vector3) -> void:
	var fx: Dictionary = death.get("fx", {})
	if not (fx.get("ragdoll", false) or fx.has("falls")) or not a.has("ragdoll") or not is_instance_valid(a.get("node")):
		return
	var wait := float(fx.get("delay", 0.0))
	if not fx.get("ragdoll", false):      # (combat.gd deaths: a clip that leaves it on its feet)
		wait = float(fx.falls)
		var bones: Array = (a.node as Node3D).find_children("*", "Skeleton3D", true, false)
		if bones.is_empty() or a.get("player") == null or not (a.player as AnimationPlayer).has_animation("death") \
				or not Ragdoll.stands_after((a.player as AnimationPlayer).get_animation("death"), bones[0]):
			return
	var node: Node3D = a.node
	var push := Vector3.ZERO
	if from != Vector3.INF:
		push = global_transform.basis * (node.position - from)
	var go := func():
		if not is_instance_valid(node) or not node.visible:
			return
		var skels := node.find_children("*", "Skeleton3D", true, false)
		if skels.is_empty():
			return
		# the ground under it from the walk grid, and the things standing by that still break
		# (OURS, ragdoll.near: within this many metres), so the pieces do not fall into them
		var ground := func(at: Vector3):
			var f = storage.nav_floor(to_local(at) + Vector3(0, 0, 0.25), 0) if storage != null else null
			return to_global(f) if f is Vector3 else null
		var near := []
		var reach := Rules.num("ragdoll.near", 3.0)
		for b in actors:
			if b != a and b.has("breaks") and b.has("ragdoll") and is_instance_valid(b.get("node")) \
					and (b.node as Node3D).visible and (b.node as Node3D).position.distance_to(node.position) < reach:
				near.append({"xf": (b.node as Node3D).global_transform, "data": b.ragdoll})
		var dies: Animation = (a.player as AnimationPlayer).get_animation("death") if is_instance_valid(a.get("player")) and (a.player as AnimationPlayer).has_animation("death") else null
		var going: Vector3 = global_transform.basis * (a.get("died_going", Vector3.ZERO) as Vector3)
		var n: int = Ragdoll.start(skels[0], a.ragdoll, a.get("physics", {}), push, fx, node.global_position,
			{"ground": ground, "near": near, "clip": dies, "at": wait, "going": going})
		if n > 0 and stats != null:
			GroundSounds.listen(skels[0], stats.facts(int(a.get("actor", -1))).get("strikes_ground", {}), self)
		print("ambient: %d falls by physics: %d bodies of %d bones" % [int(a.get("actor", -1)), n, (skels[0] as Skeleton3D).get_bone_count()])
		# the clip no longer poses the bones the bodies hold
		if n > 0 and a.get("player") != null and is_instance_valid(a.player):
			(a.player as AnimationPlayer).pause()
	if wait > 0.0:
		get_tree().create_timer(wait).timeout.connect(go)
	else:
		go.call_deferred()


# A body takes the look its death changes it to (the death's "look_glb", scenes.gd
# _read_ambient): that look's meshes are put on the body's own bones (the same appearance, the
# same bones in the same order) and the meshes it had are hidden. A look with nothing to draw (a wall
# of vines: 1929297's 99) leaves nothing to be seen: what its death puts out comes in its place (thrown.gd).
# Nothing changes when the model cannot be made or its meshes have no skin. `made`: the look's model the worker made.
func _dead_look(a: Dictionary, glb: PackedByteArray, look: int, made = null) -> void:
	var node: Node3D = a.get("node")
	if glb.is_empty() or not is_instance_valid(node):
		return
	var skels := node.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skel: Skeleton3D = skels[0]
	var scene := _made_of(made, glb) as Node3D
	if scene == null:
		return
	if scene.find_children("*", "MeshInstance3D", true, false).is_empty():
		scene.free()
		for m in node.find_children("*", "MeshInstance3D", true, false):
			var bones = (m as MeshInstance3D).get_node_or_null((m as MeshInstance3D).skeleton)
			if not m.has_meta(OneSkeleton.WORN) and not (bones is Skeleton3D and bones != skel):      # (what a person wears stays: his body is never drawn)
				(m as MeshInstance3D).visible = false
		print("ambient: %d is not seen any more: the look %d of its death has nothing to draw" % [int(a.get("actor", -1)), look])
		return
	var own := scene.find_children("*", "Skeleton3D", true, false)
	var fresh := []
	for m in scene.find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).skin != null and (m as MeshInstance3D).visible:
			fresh.append(m)
	if fresh.is_empty() or own.is_empty() or (own[0] as Skeleton3D).get_bone_count() != skel.get_bone_count():
		print("ambient: %d keeps its look: the look %d has %d skinned meshes, its bones %d against %d" % [int(a.get("actor", -1)), look, fresh.size(),
			(own[0] as Skeleton3D).get_bone_count() if not own.is_empty() else 0, skel.get_bone_count()])
		scene.free()
		return
	var had := 0
	var names := {}
	for m in node.find_children("*", "MeshInstance3D", true, false):
		# the meshes on these bones only (what a person wears stays)
		if (m as MeshInstance3D).visible and not m.has_meta(OneSkeleton.WORN) and (m as MeshInstance3D).get_node_or_null((m as MeshInstance3D).skeleton) == skel:
			(m as MeshInstance3D).visible = false
			had += 1
			if m.get_parent() == skel:      # its name goes to the mesh in its place: the clip's shapes are found by it (clip_anim.gd)
				names[String(m.name)] = true
				m.name = String(m.name) + "_was"
	for m in fresh:
		var mi: MeshInstance3D = m
		var called := String(mi.name)
		mi.get_parent().remove_child(mi)
		mi.owner = null
		skel.add_child(mi)
		if names.has(called):
			mi.name = called
		mi.transform = Transform3D.IDENTITY
		mi.skeleton = NodePath("..")
	scene.free()
	LaidOver.begin(node, fresh)
	print("ambient: %d takes the look %d of its death: %d meshes in place of %d" % [int(a.get("actor", -1)), look, fresh.size(), had])


# A thing breaks into its other look: the placed model's meshes are hidden, the broken look's
# model (its skinned pieces) is put in their place and gets the player with the death clip.
# False when that model cannot be made or has no bones.
func _break(a: Dictionary) -> bool:
	var clips: Dictionary = a.breaks
	a.erase("breaks")
	var node: Node3D = a.node
	if not is_instance_valid(node):
		return false
	var scene := _made_of(clips.get("break_made"), clips.break_glb) as Node3D
	if scene == null:
		return false
	var own := scene.find_children("*", "Skeleton3D", true, false)
	if own.is_empty():
		scene.free()
		return false
	# as the scene viewer's templates: the GLB's Y-up turn undone (the world node turns it all)
	for c in scene.get_children():
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	for m in node.find_children("*", "VisualInstance3D", true, false):
		(m as Node3D).visible = false
	node.add_child(scene)
	LaidOver.begin(node, scene.find_children("*", "MeshInstance3D", true, false))
	var player := AnimationPlayer.new()
	node.add_child(player)
	var lib := AnimationLibrary.new()
	var anim: Animation = ClipAnim.build(clips.death, node, own[0])[0]
	anim.loop_mode = Animation.LOOP_NONE
	lib.add_animation("death", anim)
	player.add_animation_library("", lib)
	a.player = player
	print("ambient: %d breaks into look %d" % [int(a.get("actor", -1)), int(clips.get("break_look", -1))])
	return true


# A foe whose body is a box (scenes.gd _box_of_foe) is kept off by it as a thing of bodies.gd is: `xf` the frame of its
# marker, `box` its middle and half sides. Its radius holds the box round the place of its node.
func _box_on(a: Dictionary, xf: Transform3D, box: Array) -> void:
	var mid := xf * Vector3(box[0].x, box[0].y, 0)
	var bx := Vector2(xf.basis.x.x, xf.basis.x.y)
	var by := Vector2(xf.basis.y.x, xf.basis.y.y)
	var half := Vector2(box[1].x * bx.length(), box[1].y * by.length())
	a["box"] = {"at": Vector2(mid.x, mid.y), "x": bx.normalized(), "y": by.normalized(), "half": half}
	a["radius"] = Vector2(mid.x - a.home.x, mid.y - a.home.y).length() + half.length()


# Half the model's widest side on the ground, from its meshes' boxes (0.2 to 1.5 m).
# The actor's body radius: ActorDefinition.wcylBounds.wdRadius (10 M13; 0.38 in actors 176832, 72908 and 1230326),
# times the marker's scale; the model's bounds when the actor has none.
# A portal keeps nobody off: it is used by walking into it. (The coffin out of the Temple of the Deathspeaker, 1094645, has a
# circle of 1.65 m, and held the hero 2 m from its middle with a reach of 1.5 m.)
func _body(actor: int, node: Node3D) -> float:
	var f := _facts(actor)
	if f.get("portal", false) or f.has("off"):      # (OURS: a body beside its marker keeps nobody off at the marker)
		return 0.0
	var r := float(f.radius)      # (-1 too while its record is not known: the model's bounds then)
	if r <= 0.0:
		return _radius(node)
	var s := node.transform.basis.get_scale()
	return r * maxf(s.x, s.y)


# Whom an actor holds up and who him (collision_flags.gd); null while his record is not known.
func flags_of(a: Dictionary):
	if int(a.get("actor", -1)) <= 0 or storage == null:
		return null
	if not a.has("coll"):
		var f := _facts(int(a.get("actor", -1)))
		if f.has("unread"):
			return null
		a["coll"] = f.get("coll")
	return a.coll


# Whether `a`, moving, is held up by `b`, both of this list. OURS (rule play.collision_flags): off, by everybody.
func _held_by(a: Dictionary, b: Dictionary) -> bool:
	return not Rules.flag("play.collision_flags", true) or CollisionFlags.meets(flags_of(a), flags_of(b), a.has("player") and b.has("player") and harmable(a) == harmable(b))


static func body_flags(p_storage, actor: int):
	var r = JSON.parse_string(p_storage.record_json(actor)) if actor > 0 else null
	return CollisionFlags.of_actor(p_storage, r) if r is Dictionary else null


static func body_radius(p_storage, actor: int) -> float:
	var r = JSON.parse_string(p_storage.record_json(actor))
	if r is Dictionary and r.get("wcylBounds") is Dictionary:
		return float(r.wcylBounds.get("wdRadius", -1.0))
	return -1.0


func _radius(node: Node3D) -> float:
	var box := AABB()
	var first := true
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var b := (node.global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb() if node.is_inside_tree() else mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return 0.4
	var s := node.transform.basis.get_scale()
	return clampf(maxf(box.size.x * s.x, box.size.y * s.y) * 0.5, 0.2, 1.5)


# An actor walks to a place and stays there (a person leading the hero, sent by the quest):
# along a found path at its walk speed; `led` when it stands there. False when no path is found.
signal led(a: Dictionary)
# `via`: a place on the way (a door she goes through): when no way is found in one piece, the way
# there and the way on from there are joined.
func lead(a: Dictionary, dest: Vector3, via = null) -> bool:
	a.erase("way_asked")      # (an answer still to come for him is out of date)
	if via == null and _no_way(a, dest):
		return false
	_route_over = []
	var path := _route((a.node as Node3D).position, dest)
	if path.size() < 2 and via != null:
		var p1 := _route((a.node as Node3D).position, via)
		var p2 := _route(p1[p1.size() - 1] if p1.size() >= 2 else (via as Vector3), dest)
		print("ambient: way in two parts: %d and %d points; floor at the place %s" % [p1.size(), p2.size(), storage.nav_floor(dest, 0)])
		if p1.size() >= 2 and p2.size() >= 2:
			path = p1
			path.append_array(p2)
	if path.size() < 2:
		if via == null:
			a["no_way"] = {"to": dest, "from": (a.node as Node3D).position, "grid": _grid_no()}
		return false
	_led_by(a, path, _route_over)
	return true


func _led_by(a: Dictionary, path: PackedVector3Array, over: Array) -> void:
	a.path = path
	a.path_i = 1
	a["crossings"] = over
	if traversal != null:
		traversal.want(int(a.actor), over)
	a.leading = true
	a["led_once"] = true
	_play(a, "walk")


func _grid_no() -> int:
	return int(storage.nav_version()) if storage != null and storage.has_method("nav_version") else 0


# Whether no way was found for him to about this place (1 m, ours) from about where he stands, on this very grid: what
# nothing leads to sends a search over all the ground that stands (24700 places, 250 to 600 ms in world 69068), and it is
# asked for again and again.
func _no_way(a: Dictionary, dest: Vector3) -> bool:
	var n = a.get("no_way")
	return n is Dictionary and int(n.grid) == _grid_no() and (n.to as Vector3).distance_to(dest) < 1.0 \
		and (n.from as Vector3).distance_to((a.node as Node3D).position) < 1.0


# ---- the same for those who ask again and again (the hero's companions), looked for beside the play ----
# The way is the one lead() finds; till it is there he goes on as he did. True: he goes, or his way is being looked for;
# false: there is none (told at the asking after it was looked for). The answer counts for one who still asks, or who goes
# as he went when he asked: one who meanwhile has come, or strikes, is not sent off by it. Ours, all of it.
const LEADS_AT_ONCE := 2      # ours: searches under way together
const LEAD_ASKS := 0.5        # ours: s, one who asked no longer ago than that, or in the last frames, still asks
const LEAD_PLACES := 1000     # ours: places gone through at most to take a way up from where he has come to
const Pool = preload("res://viewer/pool.gd")
var _lead_jobs := []          # [{a, no, from, to, out, task, leading, grid}]
var _lead_no := 0

func lead_soon(a: Dictionary, dest: Vector3) -> bool:
	if not HeroWay.beside(storage) or not is_inside_tree():
		return lead(a, dest)
	if a.has("way_asked"):
		a.way_asked.at = Time.get_ticks_msec()
		a.way_asked.frame = Engine.get_process_frames()
		return true
	if _no_way(a, dest):
		return false
	if _lead_jobs.size() >= LEADS_AT_ONCE:
		return true
	_lead_no += 1
	a["way_asked"] = {"no": _lead_no, "at": Time.get_ticks_msec(), "frame": Engine.get_process_frames()}
	var from: Vector3 = (a.node as Node3D).position
	var q := _route_asked(from, dest)
	var grid = storage
	var finder = HeroWay
	var out := []
	_lead_jobs.append({"a": a, "no": _lead_no, "from": from, "to": dest, "out": out, "leading": a.get("leading", false), "grid": _grid_no(),
		"task": Pool.add(func(): out.append(finder.find(grid, q)), "a companion's way")})
	return true


func _lead_tick() -> void:
	for i in range(_lead_jobs.size() - 1, -1, -1):
		var job: Dictionary = _lead_jobs[i]
		if not Pool.ended(job.task):
			continue
		Pool.take(job.task)
		_lead_jobs.remove_at(i)
		var a: Dictionary = job.a
		var asked = a.get("way_asked")
		if not (asked is Dictionary) or int(asked.no) != int(job.no):
			continue
		a.erase("way_asked")
		if (job.out as Array).is_empty() or not is_instance_valid(a.get("node")) or a.get("dead", false) or a.get("held", false):
			continue
		var still: bool = Time.get_ticks_msec() - int(asked.at) <= LEAD_ASKS * 1000.0 or Engine.get_process_frames() - int(asked.frame) <= 2
		if a.get("leading", false) != job.leading or not job.leading and not still:
			continue
		var path := _route_of(job.out[0], job.to)
		if path.size() < 2:
			a["no_way"] = {"to": job.to, "from": job.from, "grid": job.grid}
			continue
		var at := (a.node as Node3D).position
		if at.distance_to(job.from) > 0.05:      # he went on meanwhile
			path = HeroWay.join(storage, at, path, at.distance_to(job.from) * 2.0 + 3.0, LEAD_PLACES)
			if path.size() < 2:
				continue      # (he asks again)
		_led_by(a, path, job.out[0].get("crossings", []))


func _exit_tree() -> void:
	for job in _lead_jobs:
		Pool.take(job.task)


## The same along given places, each by the way there; where none is found (ground not in the grid yet) straight on.
func lead_along(a: Dictionary, points: PackedVector3Array) -> void:
	_route_over = []
	var path := PackedVector3Array([(a.node as Node3D).position])
	for p in points:
		var on := _route(path[path.size() - 1], p)
		if on.size() >= 2:
			path.append_array(on.slice(1))
		else:
			path.append(p)
	a.path = path
	a.path_i = 1
	a["crossings"] = _route_over
	if traversal != null:
		traversal.want(int(a.actor), _route_over)
	a.leading = true
	a["led_once"] = true
	_play(a, "walk")


var _route_over := []    # the traversals of the ways lead() has taken
const HeroWay = preload("res://viewer/hero_way.gd")
# The way to the place `dest`, or, when the person or the place is in a pocket of the grid, to the nearest place by it
# (LEAD_REACH m, ours; hero_way.gd find). (The place itself may lie under a prop, where the grid's nearest floor is the
# prop's top: the way must end at the place's own height, LEVEL m.) Every pair of 8 points round the one and 9 round the
# other used to be tried, each a search over all the ground when nothing leads there: 28 to 40 ms, 360 times.
func _route(from: Vector3, dest: Vector3) -> PackedVector3Array:
	var r := HeroWay.find(storage, _route_asked(from, dest))
	var path := _route_of(r, dest)
	if path.size() >= 2:
		_route_over.append_array(r.get("crossings", []))
	return path


func _route_asked(from: Vector3, dest: Vector3) -> Dictionary:
	const LEAD_REACH := 2.5
	return {"from": from, "targets": [dest], "near_by": LEAD_REACH, "over": Traversal.on(storage)}


static func _route_of(r: Dictionary, dest: Vector3) -> PackedVector3Array:
	const LEVEL := 0.5
	var path: PackedVector3Array = r.path
	return PackedVector3Array() if path.size() < 2 or (not r.reached and absf(path[-1].z - dest.z) > LEVEL) else path


## A monster's way (combat.gd): one search, held to `most` places; where none leads to `dest` or it was cut short, the way
## to the place nearest to it that was come to. {path, reached, cut, expanded}. Not over traversals (HYPOTHESIS): the powers
## that cross them are the player's and his mount's (Player_Traversal_*, Mount_Traversal_Jump), a monster has none.
func way_near(from: Vector3, dest: Vector3, most: int) -> Dictionary:
	return HeroWay.search(storage, from, dest, from.distance_to(dest), false, most)


# ---------------------------------------------------------------- the breaking of a thing of bodies.gd
# Nothing of it is read with the world (there are thousands): only once the hero has to do with
# one (bodies.gd wake), once for each kind of actor. What the records give:
#   the death clip, its effects, the broken look's model, the solids of its bones, how long the
#   pieces lie: scenes.gd _read_ambient, as for a barrel read with the world
#   ActorDefinition.ptMsgTriggeredEvents of dwMsgKey MSG_BREAK: the sounds (group 40) and the
#   particles (group 27) it names, itself or by an effect group (TriggerEventAddEffectGroup)
# A thing whose records give no clip and no pieces is gone at the blow, with its sound and particles.
# HYPOTHESIS: 17 is the message of the breaking. No record says so: the records of the 405 kinds of
# things in the prologue's world that stand in the way hold 369 sounds under it, and those looked
# at are nearly all named "..._Break".
const MSG_BREAK := 17
const GROUP_SOUND := 40
const GROUP_PARTICLE := 27
var _broken := {}        # actor -> what _breaking_read gave
var _to_read := []       # actors whose breaking waits for the worker
var _reading := false
var _late := []          # actors struck before their breaking was read


func _game() -> Node:
	var loop = Engine.get_main_loop()
	return loop.root.get_node_or_null("Game") if loop is SceneTree else null


# scenes.gd, which reads the clips of an actor and makes the emitters.
func _view() -> Node:
	var v := get_parent()
	while v != null and not v.has_method("_read_ambient"):
		v = v.get_parent()
	return v


# `a` (bodies.gd wake) breaks by its records: they are read from now on, when not read yet.
func breaking(a: Dictionary) -> void:
	var actor := int(a.get("actor", -1))
	if actor <= 0 or _view() == null or _game() == null:
		return
	a["breaking"] = true
	if not _broken.has(actor):
		_ask_breaking(actor, false)


# The kind waits for the worker, a struck one before the others. Its turn comes as the job in
# flight ends (_worker_free): asked for in _process alone it came after the world's next cells and
# chunk, which scenes.gd, the parent, asks for first in every frame.
var _asked_at := {}      # actor -> when it was asked for (ms)
func _ask_breaking(actor: int, first: bool) -> void:
	if not _asked_at.has(actor):
		_asked_at[actor] = Time.get_ticks_msec()
		_to_read.append(actor)
	if first and not _reading and _to_read.has(actor):
		_to_read.erase(actor)
		_to_read.push_front(actor)
	var game := _game()
	if game != null and not game.busy_changed.is_connected(_worker_free):
		game.busy_changed.connect(_worker_free)


# Deferred: the ended job's own `done` runs first (it may read the storage on the main thread),
# and still before the next frame's jobs are asked for.
func _worker_free(is_busy: bool) -> void:
	if not is_busy and not _to_read.is_empty():
		_breaking_tick.call_deferred()


func _breaking_tick() -> void:
	var game := _game()
	var view := _view()
	if not _to_read.is_empty() and not _reading and game != null and view != null and not game.busy:
		var actor: int = _to_read[0]
		var st = storage
		var tex: int = game.scene_texture_size() if int(view.tex_max) < 0 else int(view.tex_max)
		var t := Time.get_ticks_msec()
		var waited: int = t - int(_asked_at.get(actor, t))
		_reading = game.run(func(): return _breaking_read(st, view, game, actor, int(view.lod), tex), func(r):
			_reading = false
			_to_read.erase(actor)
			_broken[actor] = r if r is Dictionary else {}
			print("ambient: the breaking of %d waited %d ms for the worker, read in %d ms: %s" % [actor, waited, Time.get_ticks_msec() - t, _broken[actor].get("note", "nothing")]))
	for a in _late.duplicate():
		if not is_instance_valid(a.get("node")):
			_late.erase(a)
		elif _broken.has(int(a.actor)):
			_late.erase(a)
			_break_late(a)
		elif Time.get_ticks_msec() - int(a.broke_at) > Rules.num("play.break_wait", 2.0) * 1000.0:
			# OURS: so long a thing struck stands for its pieces to be read (the worker is busy
			# with the world); then it is gone without them
			_late.erase(a)
			a.erase("breaking")
			(a.node as Node3D).visible = false
			print("ambient: %d is gone without its pieces: the worker is busy" % int(a.actor))


# Worker: what the records give of an actor's breaking.
func _breaking_read(st, view: Node, game: Node, actor: int, l: int, tex: int) -> Dictionary:
	var out := {"clips": {}, "sounds": [], "streams": {}, "particles": [], "defs": {}}
	st.set_texture_max_size(tex)
	var amb := {}
	view._read_ambient([{"instance_actors": PackedInt32Array([actor]), "world_layers": true}], {}, amb, l, tex, true)
	if (amb.get(actor, {}) as Dictionary).has("death"):
		out.clips = amb[actor]
		var deaths: Dictionary = out.clips.get("deaths", {})
		if Thrown.has_any(deaths, []):
			out["apart"] = Thrown.read(view, game, load("res://viewer/combat.gd").new(st), deaths, [], l, tex)
	var rec := ClipSound._record(st, actor)
	var topology := int(rec.get("eTopology", -1))
	for m in rec.get("ptMsgTriggeredEvents", []):
		if m is Dictionary and int(m.get("dwMsgKey", -1)) == MSG_BREAK:
			_break_events(st, m.get("ptTriggerEvent", []), 0.0, topology, 0, out)
	_break_read(st, view, out)
	out["note"] = "%s, look %d, %d sounds (%d can be played), %d particles" % ["a clip" if out.clips.has("death") else "no clip",
		int(out.clips.get("break_look", -1)), (out.sounds as Array).size(), (out.streams as Dictionary).size(), (out.particles as Array).size()]
	return out


# Worker: the sounds and the particles themselves.
static func _break_read(st, view: Node, out: Dictionary) -> void:
	for e in out.sounds:
		var got: Array = AreaSound.read_shot(st, int(e.sound))
		if got[0] != null:
			out.streams[int(e.sound)] = got[0]
	for e in out.particles:
		if not out.defs.has(int(e.particle)):
			var d: Dictionary = st.particle(int(e.particle))
			if d.has("id"):
				view._particle_extra(d)   # its record is read here, not at the breaking
			out.defs[int(e.particle)] = d


# The sounds and particles of trigger events, into `out`; an effect group's effects count as in
# clip_sound.gd _group_events (by arTopology; one for other weapons, archetypes, variants does not).
static func _break_events(st, events, t0: float, topology: int, depth: int, out: Dictionary) -> void:
	if not (events is Array) or depth > ClipSound.GROUP_DEPTH:
		return
	for ev in events:
		if not (ev is Dictionary):
			continue
		var c: Dictionary = ev.get("tConditions") if ev.get("tConditions") is Dictionary else {}
		if int(c.get("bMute", 0)) != 0:
			continue
		var t := t0 + float(c.get("tDelay", 0.0))
		match String(ev.get("__type", "")):
			"TriggerEventAddEffectGroup":
				for fx in ClipSound._record(st, ClipSound._sno(ev.get("snoEffectGroup"))).get("ptEffects", []):
					if not (fx is Dictionary) or not (fx.get("tMsgTriggeredEvents") is Dictionary):
						continue
					var mine := true
					for k in ["arWeaponItemTypes", "arMonsterArchetypes", "arActorVariantTypes"]:
						mine = mine and not (fx.get(k) is Array and not (fx.get(k) as Array).is_empty())
					if fx.get("arTopology") is Array and not (fx.arTopology as Array).is_empty():
						mine = mine and (fx.arTopology as Array).any(func(x): return int(x) == topology)
					if mine:
						_break_events(st, fx.tMsgTriggeredEvents.get("ptTriggerEvent", []), t, topology, depth + 1, out)
			"TriggerEventSpawnObject", "TriggerEventAddObject":
				var n = ev.get("snoname")
				if not (n is Dictionary) or int(n.get("sno", -1)) <= 0:
					continue
				var e := {"t": t, "chance": float(c.get("flChance", 1.0))}
				if int(n.get("group", -1)) == GROUP_SOUND:
					e["sound"] = int(n.sno)
					(out.sounds as Array).append(e)
				elif int(n.get("group", -1)) == GROUP_PARTICLE:
					e["particle"] = int(n.sno)
					var w = ev.get("transform").get("wp", []) if ev.get("transform") is Dictionary else []
					e["at"] = Vector3(float(w[0]), float(w[1]), float(w[2])) if w is Array and w.size() >= 3 else Vector3.ZERO
					e["scale"] = float(ev.get("flScale", 1.0))
					(out.particles as Array).append(e)


# What was read is put on the actor that breaks (as add() does for one read with the world), and
# its sounds and particles begin.
func _break_shown(a: Dictionary) -> void:
	a.erase("breaking")
	var d: Dictionary = _broken.get(int(a.actor), {})
	var node: Node3D = a.node
	var clips: Dictionary = d.get("clips", {})
	if clips.has("death"):
		if clips.has("deaths"):
			a["deaths"] = clips.deaths
		_apart_of(a, clips)
		if d.get("apart") != null:
			a["ready"] = d.apart
		if clips.has("ragdoll"):
			a["ragdoll"] = clips.ragdoll
			a["physics"] = clips.get("physics", {})
		a["corpse"] = clips.get("corpse", {})
		var skels := node.find_children("*", "Skeleton3D", true, false)
		if skels.is_empty() and not (clips.get("break_glb", PackedByteArray()) as PackedByteArray).is_empty():
			a["breaks"] = clips.duplicate()
		elif not skels.is_empty():
			var player := AnimationPlayer.new()
			node.add_child(player)
			var lib := AnimationLibrary.new()
			var anim: Animation = ClipAnim.build(clips.death, node, skels[0])[0]
			anim.loop_mode = Animation.LOOP_NONE
			lib.add_animation("death", anim)
			player.add_animation_library("", lib)
			a.player = player
	_shown(a, d)


# The sounds and particles that _break_read gave, at the actor's place.
func _shown(a: Dictionary, d: Dictionary) -> void:
	var node: Node3D = a.node
	var view := _view()
	if view == null:
		return
	if view.area_sound != null and is_instance_valid(view.area_sound):
		view.area_sound.take_streams(d.get("streams", {}))
	var at := node.position
	var xf := node.transform
	for e in (d.get("sounds", []) as Array) + (d.get("particles", []) as Array):
		if randf() > float(e.chance):
			continue
		var go := func():
			if not is_instance_valid(view) or not is_inside_tree():
				return
			if e.has("sound"):
				if view.clip_sound != null and is_instance_valid(view.clip_sound) and not view.clip_sound.muted:
					view.clip_sound._play(int(e.sound), at, "%d breaks" % int(a.actor))
			else:
				_break_particle(view, int(e.particle), d.defs[int(e.particle)], xf, e)
		if float(e.t) > 0.0:
			get_tree().create_timer(float(e.t)).timeout.connect(go)
		else:
			go.call()


# OURS: a breaking's emitter gives its particles once and is freed when they are gone.
func _break_particle(view: Node, sno: int, def: Dictionary, xf: Transform3D, e: Dictionary) -> void:
	if not view.particle_defs.has(sno):
		view.particle_defs[sno] = def
	var em: CPUParticles3D = view._emitter({"particle": sno, "position": xf * (e.at as Vector3), "rotation": xf.basis.get_rotation_quaternion(), "scale": float(e.scale), "burst": true})
	print("ambient: a breaking's particle %d: %s" % [sno, "%d at once, %.1f s" % [em.amount, em.lifetime] if em != null else "not drawn (a model's, no sprite, or no count, rate or burst in its record)"])
	if em == null:
		var m: Node3D = view._model_particle({"particle": sno, "position": xf * (e.at as Vector3), "rotation": xf.basis.get_rotation_quaternion(), "scale": float(e.scale)}, true) if view.has_method("_model_particle") else null
		if m != null:
			add_child(m)
		return
	em.one_shot = true
	em.preprocess = 0.0
	add_child(em)
	em.finished.connect(em.queue_free)
	em.restart()


# One struck before its breaking was read breaks now. combat.gd _died has counted it already,
# without its times: they are given here by the same rule (the clip's fade event, else the record's).
func _break_late(a: Dictionary) -> void:
	var by: Array = a.get("killed_by", [0, Vector3.INF])
	print("ambient: %d breaks %d ms after the blow" % [int(a.actor), Time.get_ticks_msec() - int(a.broke_at)])
	_break_shown(a)
	_come_apart(a, int(by[0]), by[1])
	var times: Dictionary = a.get("corpse", {})
	var fx: Dictionary = (a.get("deaths", {}) as Dictionary).get(-1, {}).get("fx", {})
	var stay := float(times.get("corpse_stay", 0.0))
	var fade := float(times.get("corpse_fade", 0.0))
	if float(fx.get("fade", 0.0)) > 0.0:
		stay = float(fx.get("fade_delay", 0.0))
		fade = float(fx.fade)
	if a.has("fight"):
		a.fight.t = stay
		a.fight.fade = fade
		a.fight.fade_left = fade


# Where the actors stand, by cells (near.gd): put right as each frame's work here begins, or as the first asks.
var _where := Near.new()
var _where_frame := -1
var _unseen := UnseenRest.new()   # the clips of those out of the picture go on by leaps
func _look_where() -> void:
	_where_frame = Engine.get_process_frames()
	_where.refresh(actors)


# The actor `a`, the list's `n` when the look at them all began, went on; the list may be another since.
var feet := Feet.new()   # its own node: it looks after everyone has been moved in the frame
func _init() -> void:
	add_child(feet)


func _went(a: Dictionary, n: int) -> void:
	if _where.other(actors) or n >= actors.size() or not is_same(actors[n], a):
		_look_where()
	else:
		_where.moved(n)


## The actors within `r` of `p` seen from above and some a little farther, in the list's order: the caller
## measures each. One that another script moved in this very frame is looked for where it may have come from.
func near(p: Vector3, r: float) -> Array:
	if _where_frame != Engine.get_process_frames() or _where.other(actors):
		_look_where()
	return _where.near(p, r + Near.CELL).map(func(n): return actors[n])


# The cloth pieces of a model (hero_body.gd cloth_of) on its skeleton; at rest until _cloth_tick wakes them.
func _cloth_on(a: Dictionary, skel: Skeleton3D, pieces: Array) -> void:
	if skel == null:
		return
	for pc in pieces:
		var m = ClothModifierScript.new()
		m.setup(pc[0], skel, pc[1])
		m.active = false
		skel.add_child(m)
		if not a.has("cloth"):
			a["cloth"] = []
			_clothed.append(a)
		a.cloth.append(m)


# Which cloth moves: that of the actors shown within "world.cloth_within" m of the hero, the "world.cloth_most"
# nearest of them, looked at twice a second; it comes and goes over "world.cloth_blend" s, so nothing jerks.
# OURS, all of it: where the game stops its cloth is not in the records. The dead keep theirs still (physics or
# the death's clip has the body). One put elsewhere in a frame (over a metre: OURS) begins anew where it stands.
const CLOTH_JUMP := 1.0
var _cloth_look := 0.0
# Those with cloth, and those that can come apart (_apart_of): kept by themselves, the thousands of plain things of a part of
# the world were gone through for them twice a second, 80 ms of a frame in Hell.
var _clothed := []
var _can_part := []
var _cloth_live := {}      # node -> {a, on, at}: those whose cloth moves or is on its way to rest
func _cloth_tick(dt: float) -> void:
	_cloth_look -= dt
	if _cloth_look <= 0.0:
		_cloth_look = 0.5
		var within := Rules.num("world.cloth_within", 20.0)
		var close := []
		if hero != null and is_instance_valid(hero):
			_clothed = _clothed.filter(func(a): return is_instance_valid(a.node))
			for a in _clothed:
				if not a.get("dead", false) and (a.node as Node3D).is_visible_in_tree():
					var far: float = (a.node as Node3D).position.distance_to(hero.position)
					if far < within:
						close.append([far, a])
		close.sort_custom(func(x, y): return x[0] < y[0])
		for n in _cloth_live:
			_cloth_live[n].on = false
		for c in close.slice(0, maxi(0, Rules.whole("world.cloth_most", 4))):
			var a: Dictionary = c[1]
			if not _cloth_live.has(a.node):
				_cloth_live[a.node] = {"a": a, "at": (a.node as Node3D).global_position}
				for m in a.cloth:
					if is_instance_valid(m):
						m.reset()
						m.influence = 0.0
						m.move(true)
			_cloth_live[a.node]["on"] = true
	var step := dt / maxf(0.01, Rules.num("world.cloth_blend", 0.5))
	for n in _cloth_live.keys():
		if not is_instance_valid(n):
			_cloth_live.erase(n)
			continue
		var e: Dictionary = _cloth_live[n]
		var at: Vector3 = (n as Node3D).global_position
		var jumped: bool = at.distance_to(e.at) > CLOTH_JUMP
		e.at = at
		var rests := true
		for m in e.a.cloth:
			if not is_instance_valid(m):
				continue
			if jumped:
				m.reset()
			m.influence = move_toward(m.influence, 1.0 if e.on and not e.a.get("dead", false) else 0.0, step)
			if m.influence > 0.0 or e.on:
				rests = false
			else:
				m.move(false)
		if rests:
			_cloth_live.erase(n)


func _process(dt: float) -> void:
	var tp := Time.get_ticks_usec()
	_lead_tick()
	if not _going.is_empty():
		_free_going(Rules.num("load.actors_free_ms", 3.0))
		tp = _told("actors: those gone", tp)
	_cloth_tick(dt)
	_shy_tick(dt)
	_apart_tick(dt)
	if not _to_read.is_empty() or not _late.is_empty():
		_breaking_tick()
	tp = _told("actors: cloth, the broken", tp)
	_look_where()
	tp = _told("actors: where they stand", tp)
	_unseen.tick(actors, get_viewport(), dt)
	tp = _told("actors: those out of the picture", tp)
	if traversal != null and get_tree() != null:
		traversal.tick(get_tree().root.get_node_or_null("Game"))
	var n := -1
	for a in actors:
		n += 1
		if a.get("leading", false) and not a.held:
			if a.has("crossing") or not _crossing_ahead(a).is_empty():
				_cross(a, dt)
				_went(a, n)
				continue
			_doors_for(a)
			var was: Vector3 = (a.node as Node3D).position
			_step(a, dt)
			_went(a, n)
			# she walks round the others' bodies (her path knows the props, not the people)
			var at: Vector3 = (a.node as Node3D).position
			var push := Vector3.ZERO
			for i in _where.near(at, float(a.radius) + Near.WIDE):
				var b: Dictionary = actors[i]
				if not is_same(b, a) and float(b.radius) > 0.0 and is_instance_valid(b.node) and (b.node as Node3D).visible and not _only_a_thing(b) and _held_by(a, b):
					push += _push_of(b, at, float(a.radius))
			if push.length() > 1e-3:
				push *= minf(1.0, dt * 8.0)
				# Not back against her step: the push of one beside whom her way leads held her where she stood (Neyrelle by
				# Lorath at the altar, 769422 phase 107), for as long as he did.
				var on := Vector3(at.x - was.x, at.y - was.y, 0.0)
				if on.length() > 1e-5 and push.dot(on.normalized()) < 0.0:
					push -= on.normalized() * push.dot(on.normalized())
				var aim := at + push
				var f = storage.nav_floor(aim + Vector3(0, 0, 0.25), 0)
				if f != null and absf((f as Vector3).z - at.z) <= CLIMB:
					(a.node as Node3D).position = Vector3(aim.x, aim.y, (f as Vector3).z)
					_went(a, n)
			if a.path_i >= (a.path as PackedVector3Array).size():
				a.leading = false
				a.home = (a.node as Node3D).position
				a.rest = randf_range(3.0, 9.0)
				_play(a, "idle")
				led.emit(a)
			continue
		if not a.walk or a.held or not (a.node as Node3D).visible:   # held: a cutscene drives it (S9 G6); hidden: G8
			continue
		if a.path_i < (a.path as PackedVector3Array).size():
			_step(a, dt)
			_went(a, n)
			if a.path_i >= (a.path as PackedVector3Array).size():
				a.rest = randf_range(3.0, 9.0)
				_play(a, "idle")
		else:
			a.rest -= dt
			if a.rest <= 0.0:
				_pick_goal(a)
	tp = _told("actors: their ways", tp)
	_separate(dt)
	_told("actors: kept apart", tp)
	if hero != null and is_instance_valid(hero):
		feet.walked(hero)
	feet.storage = storage


# Those the hero's coming breaks (bodies.gd has the ones with no clips): looked at ten times a second.
var _shy := []
var _shy_in := 0.0
func _shy_tick(dt: float) -> void:
	_shy_in -= dt
	if _shy_in > 0.0 or not (hero is Node3D) or not is_instance_valid(hero):
		return
	_shy_in = 0.1
	_shy = _shy.filter(func(a): return not a.get("dead", false) and is_instance_valid(a.get("node")))
	for a in _shy:
		if (a.node as Node3D).visible and not a.get("held", false) and not ("down" in hero and hero.down) \
				and Reach.apart((a.node as Node3D).position, hero.position) <= float(a.near) + (float(hero.radius) if "radius" in hero else 0.0):
			if not a.has("breaks"):
				breaking(a)
			hurt(a, 1.0, 0, hero.position)


func _told(what: String, t0: int) -> int:
	var game := _game()
	return game.part(what, t0) if game != null else 0


func _play(a: Dictionary, name: String) -> void:
	var p: AnimationPlayer = a.player
	if name == "walk" and p != null and p.has_animation(String(a.get("gait", "walk"))):
		name = a.get("gait", "walk")      # one who goes with the hero runs or sprints (followers.gd _pace)
	if p != null and p.has_animation(name) and p.current_animation != name:
		p.play(name, ClipAnim.blend(p, name, 0.2))
		tempo_off(a)


# The steps go with the ground: the gait's clip runs as much faster or slower as the actor goes (combat.gd: by its record's
# flSpeedWalking, flSpeedRunning) than the clip itself does, within the clip's own limits: flMinimumAnimationScale 0.1 and
# flMaximumAnimationScale 1.2 in every one of the 509 animation records read.
const TEMPO_LEAST := 0.1
const TEMPO_MOST := 1.2
static func tempo_of(speed: float, own: float) -> float:
	return clampf(speed / own, TEMPO_LEAST, TEMPO_MOST) if own > 0.1 else 1.0


func _tempo(a: Dictionary) -> void:
	if not a.has("clip_pace") or a.get("player") == null or not Rules.flag("fight.steps_by_speed", true):
		return
	var own := float((a.clip_pace as Dictionary).get(String((a.player as AnimationPlayer).current_animation), 0.0))
	if own > 0.0:
		(a.player as AnimationPlayer).speed_scale = tempo_of(float(a.speed), own)
		a["paced"] = true


# Whatever clip follows the gait plays at its own tempo again.
static func tempo_off(a: Dictionary) -> void:
	if a.get("paced", false) and not (String((a.player as AnimationPlayer).current_animation) in ["walk", "run", "sprint"]):
		a.erase("paced")
		(a.player as AnimationPlayer).speed_scale = 1.0


func _pick_goal(a: Dictionary) -> void:
	var node: Node3D = a.node
	for tries in 4:
		var ang := randf() * TAU
		var r := randf_range(1.5, WANDER)
		var aim: Vector3 = a.home + Vector3(cos(ang) * r, sin(ang) * r, 0.5)
		var f = storage.nav_floor(aim, 2)
		if f == null or absf((f as Vector3).z - (a.home as Vector3).z) > 2.0:
			continue
		var path: PackedVector3Array = HeroWay.search(storage, node.position, f, 0.0, false, WANDER_PLACES).path
		if path.size() < 2:
			continue
		var length := 0.0
		for i in range(1, path.size()):
			length += path[i].distance_to(path[i - 1])
		if length > WANDER * 2.0:
			continue
		a.path = path
		a.path_i = 1
		_play(a, "walk")
		return
	a.rest = randf_range(2.0, 5.0)


func _crossing_ahead(a: Dictionary) -> Dictionary:
	return Traversal.ahead(a.get("crossings", []), a.path, a.path_i)


# One who leads goes over a traversal on his way.
func _cross(a: Dictionary, dt: float) -> void:
	if not a.has("crossing"):
		a["crossing"] = traversal.begin(_crossing_ahead(a), a.node, a.player, a.node, int(a.actor))
	if traversal.step(a.crossing, a.node, dt, func(m: Vector3): _face(a, m.normalized())):
		var over: Vector3 = a.crossing.of.to
		a.erase("crossing")
		# told to stand, or sent another way, while he was on it (followers.gd): he goes on from where he came down
		var path: PackedVector3Array = a.path
		if a.path_i < path.size() and path[a.path_i].is_equal_approx(over):
			(a.node as Node3D).position = over
			a.path_i += 1
		_play(a, "walk" if a.path_i < path.size() else "idle")


func _step(a: Dictionary, dt: float) -> void:
	var node: Node3D = a.node
	feet.walked(node, a)   # (a monster that fights is stepped by combat.gd)
	if a.has("fight") or a.get("walk", false):      # (followers.gd and quest_runner.gd set the tempo of those they lead)
		_tempo(a)
	var left: float = a.speed * dt
	var path: PackedVector3Array = a.path
	while left > 0.0 and a.path_i < path.size():
		var to: Vector3 = path[a.path_i]
		var delta := to - node.position
		var d := Vector2(delta.x, delta.y).length()
		if d <= maxf(left, 1e-3):
			node.position = to
			left -= d
			a.path_i += 1
			if not _crossing_ahead(a).is_empty():
				return
		else:
			var flat := Vector3(delta.x, delta.y, 0) / d
			node.position += flat * left + Vector3(0, 0, delta.z * left / d)
			_face(a, flat)
			left = 0.0


func _face(a: Dictionary, m: Vector3) -> void:
	# the model's forward is +X (10 M1); its own scale kept
	var node: Node3D = a.node
	node.basis = Basis(Vector3(0, 0, 1), atan2(m.y, m.x)).scaled(a.scale)


# M9: walkers pushed out of each other, of resting actors and of the hero.
# Those nobody sees (unseen_rest.gd) are pushed by turns, each in every UNSEEN_TURNS-th frame, by as much as those frames took.
const UNSEEN_TURNS := 5      # ours
var _turn := 0
var _turns_dt := []

func _separate(dt: float) -> void:
	_turn = (_turn + 1) % UNSEEN_TURNS
	_turns_dt.append(dt)
	if _turns_dt.size() > UNSEEN_TURNS:
		_turns_dt.pop_front()
	var k_seen := minf(1.0, dt * 8.0)
	var k_unseen := minf(1.0, _turns_dt.reduce(func(s, x): return s + x, 0.0) * 8.0)
	if _where.other(actors):
		_look_where()   # some came or went since the frame's work began
	for n in actors.size():
		var a: Dictionary = actors[n]
		if not a.walk or a.held or a.has("crossing") or not (a.node as Node3D).visible:   # held: a cutscene drives it (S9 G6); hidden: G8
			continue
		var k := k_seen
		if not a.get("leading", false) and _unseen.unseen(a):
			if n % UNSEEN_TURNS != _turn:
				continue
			k = k_unseen
		var node: Node3D = a.node
		var push := _pushed(n)
		# a leading person is not held up by the hero: he is the one who steps aside (hero.gd)
		if hero != null and not a.get("leading", false) and (not "coll" in hero or not Rules.flag("play.collision_flags", true) or CollisionFlags.meets(flags_of(a), hero.coll, a.has("player") and not harmable(a))):
			push += _push(node.position, hero.position, a.radius + float(hero.get("radius") if "radius" in hero else HERO_RADIUS))
		if push.length() < 1e-3:
			continue
		var aim := node.position + push * k
		var f = storage.nav_floor(aim + Vector3(0, 0, 0.25), 0)
		if f != null and absf((f as Vector3).z - node.position.z) <= CLIMB:
			node.position = Vector3(aim.x, aim.y, (f as Vector3).z)
			_where.moved(n)
			feet.walked(a.node, a)


# How the others' bodies push the actor `n` of the list (checks/check_near.gd holds it against a look at all).
func _pushed(n: int) -> Vector3:
	var a: Dictionary = actors[n]
	var at: Vector3 = (a.node as Node3D).position
	var push := Vector3.ZERO
	for i in _where.near(at, a.radius + Near.WIDE):
		var b: Dictionary = actors[i]
		if i != n and b.radius > 0.0 and is_instance_valid(b.node) and (b.node as Node3D).visible and not (a.get("leading", false) and _only_a_thing(b)) \
				and _push_of(b, at, a.radius) != Vector3.ZERO and _held_by(a, b):
			push += _push_of(b, at, a.radius)
	return push


# OURS: a thing (its record names neither a monster nor a person) does not push one who leads or follows. Every skull and scrap
# of Hell has the circle of a man (wcylBounds.wdRadius 0.38), and a heap of them held Donan for good (1120730 phase 355); what
# stands in the way for certain is in the grid his way was looked for on.
var _things := {}      # actor kind -> whether it is one
func _only_a_thing(b: Dictionary) -> bool:
	var id := int(b.get("actor", -1))
	if id <= 0 or not Rules.flag("play.leaders_pass_things", true):
		return false
	if not _things.has(id):
		var f := _facts(id)
		if f.has("unread"):
			return false
		_things[id] = not bool(f.get("monster", false)) and not bool(f.get("npc", false))
	return _things[id]


# How the body of `b` pushes one of radius `r` at `p`: a circle, or the box of its record.
func _push_of(b: Dictionary, p: Vector3, r: float) -> Vector3:
	var o: Vector3 = (b.node as Node3D).position
	if b.has("box"):
		return BodyShape.push_out(b.box, p, r) if absf(p.z - o.z) <= 2.0 else Vector3.ZERO
	return _push(p, o, r + b.radius)


func _push(p: Vector3, o: Vector3, reach: float) -> Vector3:
	var d := Vector2(p.x - o.x, p.y - o.y)
	var l := d.length()
	if l >= reach or absf(p.z - o.z) > 2.0:
		return Vector3.ZERO
	if l < 1e-3:
		d = Vector2(1, 0)
		l = 1e-3
	var out := d / l * (reach - l)
	return Vector3(out.x, out.y, 0)


# For checks: how far each wanderer is from home, and the closest two walkers' gap.
func report() -> String:
	var moved := 0
	var far := 0.0
	var gap := INF
	for a in actors:
		if not a.walk or a.held:   # held: a cutscene drives it (S9 G6)
			continue
		var d: float = (a.node as Node3D).position.distance_to(a.home)
		far = maxf(far, d)
		if d > 0.5:
			moved += 1
		for b in actors:
			if b != a and b.walk:
				var g: float = Vector2((a.node as Node3D).position.x - (b.node as Node3D).position.x,
					(a.node as Node3D).position.y - (b.node as Node3D).position.y).length() - a.radius - b.radius
				gap = minf(gap, g)
	return "%d actors, %d moved from home (farthest %.1f m), closest walkers' gap %.2f m" % [actors.size(), moved, far, gap]


# A part model (GLB bytes) under the actor, its skeleton following `skel` by bone name.
# What one holds (scenes.gd "held"): at its hardpoint, moved by that bone, which the clips key.
func _in_hand(skel: Skeleton3D, h: Dictionary) -> Node3D:
	var place: Dictionary = h.place
	var hand: Dictionary = h.get("hand", {})      # kept to the hand (held.gd)
	var bone := String(hand.bone) if not hand.is_empty() else String(place.bone)
	var b := skel.find_bone(bone) if bone != "" else -1
	var scene := _made_of(h.get("made"), h.glb) if b >= 0 else null
	if scene == null:
		return null
	for c in scene.get_children():
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	var att := BoneAttachment3D.new()
	att.name = "Held"
	att.bone_name = bone
	skel.add_child(att)
	var inner := Node3D.new()
	var at: Transform3D = hand.xf if not hand.is_empty() else skel.get_bone_global_rest(b).affine_inverse() * Transform3D(Basis(place.rotation as Quaternion), place.position as Vector3)
	inner.transform = at * (h.at as Transform3D)
	if h.has("points"):      # its own hardpoints, for the trails of its blows (more_effects.gd)
		inner.set_meta("weapon_points", h.points)
	att.add_child(inner)
	inner.add_child(scene)
	return att


# A copy of a model the worker made (scenes.gd _packed), else the model from its bytes; null when it cannot be read.
static func _made_of(made, glb: PackedByteArray) -> Node:
	if made is PackedScene:
		return (made as PackedScene).instantiate()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if glb.is_empty() or doc.append_from_buffer(glb, "", state) != OK:
		return null
	return preload("res://viewer/worn_effects.gd").sign(doc.generate_scene(state))


# `kind`: the actor whose skeleton the piece may hang on (one_skeleton.gd); "": the piece keeps its own, which is given back.
func _wear(node: Node3D, skel: Skeleton3D, glb: PackedByteArray, made = null, kind := "") -> Skeleton3D:
	var scene := _made_of(made, glb)
	if scene == null:
		return null
	var own := scene.find_children("*", "Skeleton3D", true, false)
	if own.is_empty():
		scene.free()
		return null
	# as the scene viewer's templates: the GLB's Y-up turn undone (the world node turns it all)
	for c in scene.get_children():
		if c is Node3D:
			(c as Node3D).transform = Transform3D.IDENTITY
	node.add_child(scene)
	if kind != "" and Rules.flag("actors.one_skeleton", true) and OneSkeleton.hang(skel, scene, own[0], kind):
		return null
	var follow = PoseFollowerScript.new()
	scene.add_child(follow)
	follow.setup(skel, own[0])
	return own[0]


# ---- saving (save_game.gd's "objects" part) ----
# What the hero changed in the world, by world: the doors opened and the actors felled or broken.
# An actor is named by its record and the place its marker gave it (`home`): the scene's actors
# carry no id of their own here. How long the felled stay felled: felled.gd. SAVE_AT is ours.
const SAVE_AT := 0.5             # ours: m within which a saved place is that of a scene's actor
var save_world := -1             # the world's SNO (the prologue sets it)
var _saved_objects := {}
const Felled = preload("res://viewer/felled.gd")
const BodyShape = preload("res://viewer/body_shape.gd")
var felled := Felled.new()           # of this world, those of the parts left behind too
var brings_back := Callable()        # (actor, when it fell) -> the quest wants it alive (prologue.gd)


func _note_felled(a: Dictionary) -> void:
	if not a.get("dead", false) or a.has("put") or a.has("summoned_by"):
		return
	var kind := "thing" if a.has("breaks") or a.get("destroyable", false) or float(a.get("life_max", 0.0)) <= 0.0 else "boss" if int(a.get("rarity", 0)) == RANK_BOSS else "foe"
	felled.note(int(a.get("actor", -1)), a.get("home", Vector3.ZERO), kind, float(a.get("died_at", INF)))

signal still_felled(actor: int, at: Vector3)
const RANK_BOSS := 4                 # ptMonsterData.eOverriddenMonsterRarity of a boss


## One who leaves the scene without falling (a foe who flees): no death, no spoils.
func goes(a: Dictionary) -> void:
	a.dead = true
	a.radius = 0.0
	a.walk = false
	a.path = PackedVector3Array()
	if is_instance_valid(a.get("node")):
		(a.node as Node3D).visible = false


# One whose part of the world is read again, or a save's: its body is gone, as after the game's fade.
func _stays_felled(a: Dictionary) -> bool:
	if a.get("dead", false) or a.has("put") or not felled.lies(int(a.get("actor", -1)), a.get("home", Vector3.ZERO), brings_back):
		return false
	a.dead = true
	a.radius = 0.0
	a.walk = false
	if is_instance_valid(a.node):
		(a.node as Node3D).visible = false
	still_felled.emit(int(a.get("actor", -1)), a.get("marker_at", a.get("home", Vector3.ZERO)))
	return true


func to_save() -> Dictionary:
	var out: Dictionary = _saved_objects.duplicate(true)
	if save_world <= 0:
		return out
	var opened: Array = []
	for a in actors:
		var h: Vector3 = a.get("home", Vector3.ZERO)
		if a.get("opened", false) and not (devices != null and devices.handles(a)):      # (devices.gd keeps its own)
			opened.append([int(a.get("actor", -1)), h.x, h.y, h.z])
		_note_felled(a)
	if not (out.get("worlds") is Dictionary):
		out["worlds"] = {}
	out.worlds[str(save_world)] = {"opened": opened, "dead": felled.list()}
	return out


func from_save(d: Dictionary) -> void:
	_saved_objects = d
	var w = (d.get("worlds", {}) as Dictionary).get(str(save_world)) if d.get("worlds") is Dictionary else null
	if not (w is Dictionary):
		return
	var n := [0, 0]
	felled.take(w.get("dead"))
	if hero != null and "bodies" in hero and hero.get("bodies") != null:
		hero.get("bodies").wake_saved(felled.list())   # felled things that stand in bodies.gd
	for a in actors:
		if _saved_has(w.get("opened"), a) and _open(a):
			open_already(a)
			n[0] += 1
		if _stays_felled(a):
			n[1] += 1
	print("ambient: from the save: %d doors open, %d actors felled" % n)


func _saved_has(list, a: Dictionary) -> bool:
	if not (list is Array):
		return false
	var h: Vector3 = a.get("home", Vector3.ZERO)
	for e in list:
		if e is Array and e.size() >= 4 and int(e[0]) == int(a.get("actor", -1)) and Vector3(e[1], e[2], e[3]).distance_to(h) <= SAVE_AT:
			return true
	return false


# What its marker lays over its materials (laid_values.gd), on what it wears since it was put down.
static func _laid_again(node: Node) -> void:
	if node.has_meta("laid_again") and (node.get_meta("laid_again") as Callable).is_valid():
		(node.get_meta("laid_again") as Callable).call()
