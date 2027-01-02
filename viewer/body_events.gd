# What an effect group does to the body it is played on and to the picture, and how it ends its own effects (docs/14_effects.md E7).
# From the game:
#   TriggerEventFade (1,326): tDuration; fFadeOwner 1 the body itself, else dwObjectID one of the group's own objects; dwTriggerFlags 32: it
#       comes in instead of going (55 of the 71 named "FadeIn", "summon", "spawn" have it, 13 of the 296 + 209 of deaths and openings);
#   TriggerEventScreenFade (507, 113 of them in cutscenes: igc_player.gd): rgbaFadeColor, tDuration; flag 32: to the colour, else from it;
#   TriggerEventChangeLook (3,880), ..ChangeLookDuration (312, for tDuration), TriggerEventCancelLook (55): tLookLink.dwLookHash, a look's
#       szLookName; snoAppearance (none in more than half: any); fAffectOwner 1 the body, else dwActorID;
#   TriggerEventDeleteObject (612), TriggerEventOutroObject (325): dwID, the number an effect was begun with (its event's dwID): away at
#       once, or out by its own outro. Two of three name one their own group does not begin: it is any on the same body.
#   TriggerEventChangeClothParameters (367): the cloth piece szSubObjectName (SubObject.dwSubObjectHash; 0: every one) of the body, or of the
#       object dwActorID without fPlayOnOwner, goes in flBlendTime over to the terms of snoNewClothParameters, with the numbers of
#       paramsOverride whose fOverride.. is 1 in their place; without a record it has its own terms back;
#   TriggerEventRelaxCloth (237, all but 8 in cutscenes, at a cut): unk_54489ef (20 to 300).
# HYPOTHESIS: paramsOverride.unk_7a4300b is the fOverride.. of flBlendHertz (it is 1 where that is not 0), unk_a16bcb3 keeps the terms the
#   piece has, for the overrides alone (1 in 22, next to all of them without a record); unk_54489ef is a number of steps, so that the cloth
#   hangs from its new pose before the picture is seen.
# HYPOTHESIS: what has faded stays so until a fade the other way; a look for a time goes back by itself; a look without snoAppearance is
#   looked for in the body's own appearance and left out where that has none of the name.
# OURS: a fade begun with "back" (state_looks.gd: a monster's own powers, rule effects.fades_end) is undone when what it belongs to ends:
#   the event that brings the body back may be in a clip that is not played.
# NOT READ: their dwTriggerFlags 8192, unk_*. "object" (dwObjectID, dwActorID), one of the group's own objects: cutscenes only (igc_player.gd).
extends Node

const Curves = preload("res://viewer/effect_curves.gd")
const LaidOver = preload("res://viewer/laid_over.gd")
const Rules = preload("res://viewer/rules.gd")
const WORN := "worn"                      # one_skeleton.gd: what a person wears is no part of the body's own look
const COMES_IN := 32

var _kind := ""
var _m := {}
var _body: Node3D = null
var _age := 0.0
var _put := []                           # a look's meshes, and
var _hid := []                           # those they stand for
var _names := {}                         # mesh of the body -> its name, which its stand-in bears: a clip finds its shapes by it
var _sheet: ColorRect = null


static func of_event(ev: Dictionary) -> Dictionary:
	var type := String(ev.get("__type", ""))
	var seconds := maxf(0.0, float(ev.get("tDuration", 0.0)))
	var back := int(ev.get("dwTriggerFlags", 0)) & COMES_IN != 0
	match type:
		"TriggerEventFade":
			return {"kind": "fade", "id": 0, "in": back, "seconds": seconds, "object": 0 if int(ev.get("fFadeOwner", 0)) != 0 else int(ev.get("dwObjectID", 0))}
		"TriggerEventScreenFade":
			var c = ev.get("rgbaFadeColor")
			return {"kind": "screen", "id": 0, "to": back, "seconds": seconds, "color": Color8(int(c[0]), int(c[1]), int(c[2])) if c is Array and (c as Array).size() >= 3 else Color.BLACK}
		"TriggerEventChangeLook", "TriggerEventChangeLookDuration", "TriggerEventCancelLook":
			var link = ev.get("tLookLink")
			if not (link is Dictionary):
				return {}
			return {"kind": "look", "id": int(link.get("dwLookHash", 0)), "appearance": Curves.sno(ev.get("snoAppearance")), "cancel": type == "TriggerEventCancelLook",
				"object": 0 if int(ev.get("fAffectOwner", 1)) != 0 else int(ev.get("dwActorID", 0)),
				"seconds": seconds if type == "TriggerEventChangeLookDuration" else 0.0}
		"TriggerEventDeleteObject", "TriggerEventOutroObject":
			return {"kind": "end", "id": int(ev.get("dwID", 0)), "at_once": type == "TriggerEventDeleteObject"}
		"TriggerEventChangeClothParameters":
			var p = ev.get("paramsOverride")
			p = p if p is Dictionary else {}
			var over := {}
			for k in OVERRIDES:
				if int(p.get(k, 0)) != 0:
					over[OVERRIDES[k]] = float(p.get(OVERRIDES[k], 0.0))
			var id := maxi(Curves.sno(ev.get("snoNewClothParameters")), 0)
			var keeps := id <= 0 and int(p.get("unk_a16bcb3", 0)) != 0
			return {"kind": "cloth", "id": id, "piece": int(ev.get("szSubObjectName", 0)), "seconds": maxf(0.0, float(ev.get("flBlendTime", 0.0))),
				"over": over if id > 0 or keeps else {}, "object": _object(ev)}
		"TriggerEventRelaxCloth":
			return {"kind": "relax", "id": 0, "steps": int(ev.get("unk_54489ef", 0)), "object": _object(ev)}
	return {}


const OVERRIDES := {"fOverrideActorTrackingFactor": "flActorTrackingFactor", "fOverrideAnimBlendFraction": "flAnimBlendFraction",
	"fOverrideBoneTrackingFactor": "flBoneTrackingFactor", "unk_7a4300b": "flBlendHertz"}


static func _object(ev: Dictionary) -> int:
	return 0 if int(ev.get("fPlayOnOwner", 0)) != 0 else int(ev.get("dwActorID", 0))


## The cloth pieces a body wears (cloth_modifier.gd).
static func cloth_of(body: Node) -> Array:
	return body.find_children("*", "SkeletonModifier3D", true, false).filter(func(m): return m.has_method("tell")) if body != null and is_instance_valid(body) else []


## The cloth events; how many pieces they reached.
static func to_cloth(body: Node, m: Dictionary, d: Dictionary) -> int:
	var n := 0
	for c in cloth_of(body):
		if m.kind == "relax":
			c.relax(int(m.steps))
		elif int(m.piece) != 0 and int(m.piece) != int(c.cloth.get("piece", 0)):
			continue
		else:
			c.tell(d.get("tuning"), float(m.seconds), m.over)
		n += 1
	return n


## The number of the look `hash` of an appearance's record, -1 without it.
static func look_of(rec: Dictionary, hash: int) -> int:
	var looks = rec.get("ptAppearanceLooks")
	for i in (looks as Array).size() if looks is Array else 0:
		if looks[i] is Dictionary and int(looks[i].get("szLookName", -1)) == hash:
			return i
	return -1


## A look for a body of `appearance` (the worker): {"look", "glb"}; {} when it has none of that name.
static func read_look(st, m: Dictionary, appearance: int) -> Dictionary:
	if m.cancel:
		return {"look": -1}
	if appearance <= 0 or (int(m.appearance) > 0 and int(m.appearance) != appearance):
		return {}
	var look := look_of(Curves.record(st, appearance), int(m.id))
	return {"look": look, "glb": st.model_glb(appearance, 0, look)} if look >= 0 else {}


## A fade of `body`, or of the picture (`body` null).
static func begin(parent: Node, m: Dictionary, body: Node3D) -> Node:
	if parent == null or not (m.kind in ["fade", "screen"]) or (m.kind == "fade" and body == null):
		return null
	var b = load("res://viewer/body_events.gd").new()
	b._start(m, body)
	if m.kind == "fade":
		var had = body.get_meta("fading") if body.has_meta("fading") else null
		if is_instance_valid(had):      # (the new one goes on from here)
			had._body = null
			had.queue_free()
		body.set_meta("fading", b)
	parent.add_child(b)
	b.step(0.0)
	return b


## The model `scene` (freed) put on the bones of `body` in place of its own meshes; null when the bones are not the same. With `seconds`
## it goes back by itself, else by let_go.
static func wear(parent: Node, m: Dictionary, body: Node3D, scene: Node) -> Node:
	var mine := body.find_children("*", "Skeleton3D", true, false)
	var its := scene.find_children("*", "Skeleton3D", true, false) if scene != null else []
	var nothing := scene != null and scene.find_children("*", "MeshInstance3D", true, false).is_empty()      # a look with nothing to draw
	if mine.is_empty() or not nothing and (its.is_empty() or (mine[0] as Skeleton3D).get_bone_count() != (its[0] as Skeleton3D).get_bone_count()):
		if scene != null:
			scene.free()
		return null
	take_off(body)
	var b = load("res://viewer/body_events.gd").new()
	b._start(m, body)
	for x in body.find_children("*", "MeshInstance3D", true, false):
		if (x as MeshInstance3D).visible and not x.has_meta(WORN) and (x as MeshInstance3D).get_node_or_null((x as MeshInstance3D).skeleton) == mine[0]:
			(x as MeshInstance3D).visible = false
			b._hid.append(x)
			if x.get_parent() == mine[0]:
				b._names[x] = String(x.name)
				x.name = String(x.name) + "_was"
	for x in scene.find_children("*", "MeshInstance3D", true, false):
		if (x as MeshInstance3D).skin != null and (x as MeshInstance3D).visible:
			var called := String(x.name)
			x.get_parent().remove_child(x)
			x.owner = null
			mine[0].add_child(x)
			if b._names.values().has(called):
				x.name = called
			(x as MeshInstance3D).transform = Transform3D.IDENTITY
			(x as MeshInstance3D).skeleton = NodePath("..")
			b._put.append(x)
	scene.free()
	body.set_meta("worn_look", b)
	parent.add_child(b)
	LaidOver.begin(b, b._put)
	return b


## The body's own look again (CancelLook).
static func take_off(body: Node3D) -> void:
	var had = body.get_meta("worn_look") if body.has_meta("worn_look") else null
	if is_instance_valid(had):
		had.let_go()


func _start(m: Dictionary, body: Node3D) -> void:
	_m = m
	_kind = m.kind
	_body = body
	name = _kind
	if _kind == "screen":
		var over := CanvasLayer.new()
		over.layer = Rules.whole("effects.screen_layer", 90)
		_sheet = ColorRect.new()
		_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
		_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		over.add_child(_sheet)
		add_child(over)


func _process(dt: float) -> void:
	step(dt)


func step(dt: float) -> void:
	if _kind != "screen" and not is_instance_valid(_body):
		queue_free()
		return
	_age += dt
	var part := clampf(_age / float(_m.seconds), 0.0, 1.0) if float(_m.seconds) > 0.0 else 1.0
	match _kind:
		"fade":
			for x in _body.find_children("*", "GeometryInstance3D", true, false):
				(x as GeometryInstance3D).transparency = 1.0 - part if _m["in"] else part
			if part >= 1.0 and (_m["in"] or not _m.get("back", false)):
				queue_free()
		"screen":
			_sheet.color = Color(_m.color, part if _m.to else 1.0 - part)
			if part >= 1.0 and not _m.to:
				queue_free()
		"look":
			if float(_m.seconds) > 0.0 and part >= 1.0:
				let_go()


## A colour over the picture goes; a look is taken off; a fade ends where it would.
func let_go() -> void:
	if is_queued_for_deletion():
		return
	if _kind == "fade" and _m.get("back", false) and not _m["in"] and is_instance_valid(_body):
		for x in _body.find_children("*", "GeometryInstance3D", true, false):
			(x as GeometryInstance3D).transparency = 0.0
		queue_free()
		return
	if _kind == "fade":
		_age = INF if float(_m.seconds) <= 0.0 else float(_m.seconds)
		step(0.0)
		return
	for x in _put:
		if is_instance_valid(x):
			x.name = String(x.name) + "_gone"
			x.queue_free()
	for x in _names:
		if is_instance_valid(x):
			x.name = _names[x]
	for x in _hid:
		if is_instance_valid(x):
			(x as MeshInstance3D).visible = true
	if is_instance_valid(_body) and _body.has_meta("worn_look") and is_same(_body.get_meta("worn_look"), self):
		_body.remove_meta("worn_look")
	queue_free()
