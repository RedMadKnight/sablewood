# A still thing whose shadow cannot fall into the picture is not drawn into the sun's shadow. The engine gives a split of
# that shadow all that stands in the box round its share of the picture, 130 m across: at Meshif's 1721 of 4107 casters
# threw theirs beside the picture. native/src/sw_shade.h works it out before each frame is drawn; this says for what:
#  - the models of the world without bones (scenes.gd puts them down), alone or together as one MultiMesh. In doubt a
#    shadow stays: people, what has bones or a clip, what a shader or a blend shape moves are never left out;
#  - in play alone: a cutscene's lights cast shadows of their own (igc_player.gd), and a thing left out casts none.
# Rules world.shadows_unseen (whether), world.shadow_margin (m beside the picture and below the lowest thing seen, for the
# shadow's soft edge and for those not counted) and world.shadow_low_sun (degrees: a sun lower than this leaves all). Ours.
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
const Plants = preload("res://viewer/plants.gd")      # (the wind moves a plant about its place: its shadow falls there, within the margin)

var left_out := 0          # how many the last look left out (frame_report's reader, checks)
var _shade = null
var _view: Node = null


func _init(view: Node) -> void:
	if not ClassDB.class_exists("SwShade"):      # (a library built before it)
		return
	_view = view
	_shade = ClassDB.instantiate("SwShade")
	RenderingServer.frame_pre_draw.connect(_look)


## The meshes under `node`, just put down (itself too); `may`: they stand still, their shadows may be left out.
func came(node: Node, may: bool) -> void:
	if _shade == null:
		return
	for m in node.find_children("*", "MeshInstance3D", true, false) + ([node] if node is MeshInstance3D else []):
		if m.mesh != null:
			_shade.add(m, m.mesh.get_aabb(), may and m.skin == null and _still(m, m.mesh))


## Many of one mesh at `places` (in the node's own space).
func came_many(node: MultiMeshInstance3D, places: Array) -> void:
	if _shade == null or places.is_empty():
		return
	var mesh := node.multimesh.mesh
	var own := mesh.get_aabb()
	var box: AABB = (places[0] as Transform3D) * own
	for at: Transform3D in places:
		box = box.merge(at * own)
	_shade.add(node, box, _still(node, mesh))


## A shader moves it from now on: its shadow is its own affair.
func moves(node: GeometryInstance3D) -> void:
	if _shade != null:
		_shade.leave(node)


# Whether it casts a shadow at all, and that where its triangles stand.
static func _still(g: GeometryInstance3D, mesh: Mesh) -> bool:
	if g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or mesh is ArrayMesh and (mesh as ArrayMesh).get_blend_shape_count() > 0:
		return false
	if g.material_override is ShaderMaterial:
		return false
	for i in mesh.get_surface_count():
		if mesh.surface_get_material(i) is ShaderMaterial and not Plants.is_plant(mesh.surface_get_material(i)) or g is MeshInstance3D and g.get_surface_override_material(i) is ShaderMaterial:
			return false
	return true


func _look() -> void:
	if not is_instance_valid(_view) or not _view.is_inside_tree():
		return
	var sun: DirectionalLight3D = _view.sun
	var cam: Camera3D = _view.viewport.get_camera_3d() if _view.viewport != null else null
	if cam == null or sun == null or not sun.is_visible_in_tree() or not sun.shadow_enabled or _view.get("hero") == null \
			or _view.get_tree().get_node_count_in_group("igc_lights") > 0 or not Rules.flag("world.shadows_unseen", true):
		if left_out > 0:
			_shade.restore()
			left_out = 0
		return
	left_out = _shade.look(cam.get_frustum(), -sun.global_basis.z.normalized(), Rules.num("world.shadow_margin", 3.0),
		sin(deg_to_rad(Rules.num("world.shadow_low_sun", 10.0))))
