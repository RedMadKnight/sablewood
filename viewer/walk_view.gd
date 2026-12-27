extends MeshInstance3D
## For checks: the walk grid drawn on the ground round the hero, to compare with what is seen and with the minimap.
## Green: one can stand there; the hero's own reach is not asked. On with the rule debug.walk_view (DevTools) or --walk-view.

const Rules = preload("res://viewer/rules.gd")
const ROUND := 22.0       # metres round the hero
const STEP := 0.5         # the grid's cell

var asked := false        # --walk-view
var _at := Vector3.INF
var _left := 0.0


func _ready() -> void:
	name = "WalkView"
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	mesh = ImmediateMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	material_override = m


## Every frame; `st`: the storage, `hero`: hero.gd. This node is a child of the world (the game's space, Z up).
func tick(dt: float, st, hero) -> void:
	visible = asked or Rules.flag("debug.walk_view", false)
	_left -= dt
	if not visible or hero == null or (_left > 0.0 and hero.position.distance_to(_at) < 4.0):
		return
	_at = hero.position
	_left = 3.0
	var im: ImmediateMesh = mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	im.surface_set_color(Color(0, 0, 0, 0))
	for i in 3:
		im.surface_add_vertex(_at)
	var n := int(ROUND / STEP)
	var o := Vector2(floorf(_at.x / STEP), floorf(_at.y / STEP)) * STEP
	for j in range(-n, n):
		for i in range(-n, n):
			var p := Vector2(o.x + (i + 0.5) * STEP, o.y + (j + 0.5) * STEP)
			var f = null
			for up in [0.0, 1.5, -1.5, 3.0, -3.0]:
				var g = st.nav_floor(Vector3(p.x, p.y, _at.z + up), 0)
				if g != null and absf(g.z - _at.z - up) < 1.6:
					f = g
					break
			if f == null:
				continue
			im.surface_set_color(Color(0.1, 1.0, 0.3, 0.28))
			var h := STEP * 0.44
			var z: float = f.z + 0.06
			for c in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, -h), Vector2(h, h), Vector2(-h, h)]:
				im.surface_add_vertex(Vector3(p.x + c.x, p.y + c.y, z))
	im.surface_end()
