# A check of fields of actors and markers (docs/17_actor_marker_fields.md F1, F2; 07_appearances.md A7c; 09_world.md W2b, W7f, W7g): a body of its own shape and
# place, a thing without one, the size of an actor, a look its marker forces, lamps that flicker and dance, capsules. No window.
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_actor_fields.gd -- <game dir> <definitions.json>
extends SceneTree

const BodyShape = preload("res://viewer/body_shape.gd")
const CollisionFlags = preload("res://viewer/collision_flags.gd")
const ActorSize = preload("res://viewer/actor_size.gd")
const Lamps = preload("res://viewer/lamps.gd")
const OwnLook = preload("res://viewer/own_look.gd")
var failed := 0
var s


func ok(cond: bool, what: String) -> void:
	failed += 0 if cond else 1
	print("  ok    " if cond else "  FAIL  ", what)


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func(): print("check: time limit, quitting"); quit(3))
	await process_frame
	var args := OS.get_cmdline_user_args()
	s = ClassDB.instantiate("SwStorage")
	if args.size() < 2 or s == null or not s.open(args[0]) or not s.load_definitions(args[1]):
		print("check_actor_fields: cannot open the game")
		quit(2)
		return
	_bodies()
	_sizes()
	_lamps()
	_variants()
	_looks()
	print("check_actor_fields: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _rec(id: int) -> Dictionary:
	var r = JSON.parse_string(s.record_json(id))
	return r if r is Dictionary else {}


func _bodies() -> void:
	var planks := BodyShape.box_of(BodyShape.of(_rec(2447361)))
	ok(planks.size() == 2 and (planks[0] as Vector2).is_equal_approx(Vector2(6, 0)) and (planks[1] as Vector2).is_equal_approx(Vector2(2, 2)),
		"the planks out of the hold (2447361) are a box 6 m on, 2 m to each side: %s" % [planks])
	var ice := BodyShape.of(_rec(449576))
	var square := BodyShape.box_of(ice)
	ok((ice.at as Vector2).is_equal_approx(Vector2(-0.7, -0.4)) and is_equal_approx(4.0 * square[1].x * square[1].y, PI * 0.64),
		"a cylinder beside its marker (449576) is the square of its area there: %s" % [square])
	var barrel := -1
	for e in s.toc_entries(1):
		if String(e.name) == "Barrel_Scosglen":
			barrel = int(e.id)
	ok(BodyShape.box_of(BodyShape.of(_rec(barrel))).is_empty() and is_equal_approx(float(BodyShape.of(_rec(barrel)).radius), 0.38), "a barrel stays a circle round its place")
	var socket := _rec(1302768)
	ok(BodyShape.none(socket) and CollisionFlags.of_actor(s, socket) == Vector2i.ZERO and not CollisionFlags.meets(Vector2i(8, 0xffff), CollisionFlags.of_actor(s, socket)),
		"a socket in a wall with no shape (1302768) holds nobody up")
	ok(not BodyShape.none({}) and CollisionFlags.of_actor(s, {}) == null, "a record without collision data says nothing")
	var box := {"at": Vector2(6, 0), "x": Vector2(1, 0), "y": Vector2(0, 1), "half": Vector2(2, 2)}
	ok(BodyShape.push_out(box, Vector3.ZERO, 0.5) == Vector3.ZERO and BodyShape.push_out(box, Vector3(3.8, 0, 0), 0.5).is_equal_approx(Vector3(-0.3, 0, 0))
		and BodyShape.push_out(box, Vector3(4.5, 0, 0), 0.5).is_equal_approx(Vector3(-1, 0, 0)), "it pushes at the box, not at the marker; from inside out by the nearest side")


func _sizes() -> void:
	ok(ActorSize.of({}) == Vector2(1, 0) and ActorSize.of({"tScaleRange": [0, 0]}) == Vector2(1, 0), "no size said: that of the model")
	var gull := {}
	var sets := {}
	for e in s.toc_entries(1):
		if String(e.name) == "Askari_Prop_NPC_Ambient_Seagull_Sit_01_Client_Dyn":
			gull = {"size": ActorSize.of(_rec(int(e.id)))}
	ok((gull.get("size", Vector2.ZERO) as Vector2).is_equal_approx(Vector2(0.95, 0.1)), "a seagull is 0.95 to 1.05 of its model")
	var least := 9.0
	var most := 0.0
	for i in 300:
		var p := ActorSize.pick(gull.size)
		least = minf(least, p)
		most = maxf(most, p)
	ok(least >= 0.95 and most <= 1.0501 and most - least > 0.05, "each between them: %.3f to %.3f" % [least, most])
	# in a layout: each thing placed for an actor of another size is its marker's scale times that
	for e in s.toc_entries(24):
		sets[String(e.name)] = int(e.id)
	var seen := 0
	var wrong := []
	var over := 0
	for n in SETS:
		if not sets.has(n):
			continue
		var l: Dictionary = s.marker_sets_layout(PackedInt32Array([sets[n]]))
		over += int(l.get("looks_over", 0))
		print("  %s: %d actors placed, %d of their own size, %d with a look their marker forces" % [n, l.actors, l.get("sized", -1), l.get("looks_over", -1)])
		seen += int(l.get("sized", 0))
	ok(seen > 0, "actors of their own size are placed (%d)" % seen)
	ok(over > 0, "looks forced by markers are put on (%d)" % over)


const SETS := ["Sanctuary_Eastern_Continent_S02_W03 (Merged)", "CaldBazaarVistaNE05", "Sanctuary_Eastern_Continent_N17_W02 (Lighting)", "DE_Nest_SnakeEggs_Composition_01",
	"Skov_Skartara (QST_Skov_Skartara)"]


# A7c: what an actor of a kind of its own wears
func _variants() -> void:
	var ids := {}
	for e in s.toc_entries(1):
		if String(e.name) in ["skeleton_melee_phys", "skeleton_melee_cold", "skeleton_melee_fire", "treasure_goblin_obols"]:
			ids[String(e.name)] = int(e.id)
	var worn := {}
	for n in ids:
		var app := int(_rec(ids[n]).snoAppearance.sno)
		var look := OwnLook.default_look(s, ids[n], app)
		worn[n] = [look >> 16, _materials(app, look).map(func(m): return m.name)]
		print("  %s: look %d, variant %d, %s" % [n, look & 0xffff, look >> 16, worn[n][1]])
	ok(worn.size() == 4 and worn.skeleton_melee_phys[0] == 0, "a plain skeleton has no variant")
	ok(worn.skeleton_melee_cold[0] == 11 and worn.skeleton_melee_cold[1].any(func(m): return String(m).contains("skeleton_base_mat_Cold")), "the cold one wears its own bones")
	ok(worn.skeleton_melee_fire[0] == 9 and worn.skeleton_melee_fire[1].any(func(m): return String(m).contains("skeleton_base_mat_Fire")), "so does the burning one")
	ok(worn.treasure_goblin_obols[1].any(func(m): return String(m).contains("obol")), "and the goblin of the obols")
	ok(s.worn_look(209428, 0, 27) == 0, "a kind the appearance has nothing for changes nothing")


# A9ag: the lava has its picture and its light; a material without a shader is not in the model
func _looks() -> void:
	var lava := -1
	var woman := -1
	for e in s.toc_entries(9):
		if String(e.name) == "wildlife_woodwraith_lava":
			lava = int(e.id)
		elif String(e.name) == "npcF_Tharra":
			woman = int(e.id)
	var all := []
	var plain := []
	var glows := 0
	for l in (_rec(lava).ptAppearanceLooks as Array).size():
		all.append_array(_materials(lava, l))
	for m in all:
		if String(m.get("name", "")).contains("lava"):
			if not (m.get("pbrMetallicRoughness", {}) as Dictionary).has("baseColorTexture"):
				plain.append(m.name)
			glows += 1 if m.has("emissiveTexture") else 0
	ok(lava > 0 and plain.is_empty() and glows > 0, "the lava wraith has pictures on all its lava, %d of them shine %s" % [glows, plain])
	ok(woman > 0 and not _materials(woman).any(func(m): return String(m.get("name", "")).contains("eyeShadow")), "no shadow without a shader stands before her eyes")


func _materials(app: int, look := 0) -> Array:
	var glb: PackedByteArray = s.model_glb(app, 2, look)
	var out: Array = JSON.parse_string(glb.slice(20, 20 + glb.decode_u32(12)).get_string_from_utf8()).get("materials", [])
	for m in out:      # (they are called by their number)
		m.name = String(s.sno_info(int(String(m.get("name", "")).trim_prefix("material_"))).get("name", ""))
	return out


func _lamps() -> void:
	var e := Lamps.Lamp.new()
	e.flicker = Vector2(0.1, 0.25)
	e.flicker_delay = Vector2(0.1, 0.0)
	var least := 2.0
	var most := 0.0
	var steep := 0.0
	var before := Lamps.flicker_at(e, 0.0)
	for i in range(1, 2000):
		var v := Lamps.flicker_at(e, i * 0.01)
		if i > 20:
			least = minf(least, v)
			most = maxf(most, v)
			steep = maxf(steep, absf(v - before))
		before = v
	ok(least >= 0.6499 and most <= 0.9001 and most - least > 0.15, "a flicker of [0.1, 0.25] leaves 0.65 to 0.9 of the light: %.2f to %.2f" % [least, most])
	ok(steep < 0.08, "it goes evenly, no more than %.3f in a hundredth of a second" % steep)
	e.dance = 0.5
	e.dance_delay = Vector2(0.01, 0.25)
	var far := 0.0
	for i in 2000:
		far = maxf(far, Lamps.dance_at(e, i * 0.01).length())
	ok(far <= 0.5001 and far > 0.25, "a dance of 0.5 m goes no further: %.2f" % far)
	ok(Lamps.capsule_places(5, 8, 3) == [Vector3.ZERO] and Lamps.capsule_places(10, 3, 3).size() == 3 and Lamps.capsule_places(10, 3, 0).is_empty(),
		"a capsule is one light in its middle, or a row of them")
	var w := Lamps.new()
	w.set_weather(0.0, 0.0)
	var l := {"type": 3, "position": Vector3(1, 2, 3), "rotation": Quaternion(Vector3.FORWARD, 0.0), "color": Color.WHITE, "intensity": 50.0, "radius": 3.0, "falloff": 0.0,
		"hotspot": 0.0, "bias": 0.0, "affects": 0, "width": 10.0}
	var row = w.world_light(l)
	w.tick(0.0, Vector3.ZERO)
	ok(row != null and row.get_child_count() == 2 and row.get_child(1).light_energy == row.light_energy and row.light_energy > 0.0, "its lights shine together")
	ok(((row.position + row.get_child(0).position) as Vector3).is_equal_approx(Vector3(1, 2, 3)), "and the middle one stands at its place")
	var flame = w.world_light(l.merged({"type": 1, "flicker": Vector2(0.3, 0.2), "flicker_delay": Vector2(0.1, 0.1)}, true))
	root.add_child(flame)
	w.tick(0.6, Vector3.ZERO)
	var full: float = w._all[-1].base
	w.tick(0.5, Vector3.ZERO)
	w.tick(0.5, Vector3.ZERO)
	ok(w.count().moving == 1 and flame.light_energy < full * 0.75 and flame.light_energy >= full * 0.499, "a flame's light is moved by the ticks: %.2f of %.2f" % [flame.light_energy, full])
	flame.free()
	row.free()
