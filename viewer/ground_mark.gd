# A particle that is a mark on the ground (ParticleDefinition.eType 6: footprints, blood, the rings of spells): not a card
# in the air but a picture laid on what lies under it, as the world's decals are (decals.gd). It hangs on the particles'
# own node, whose card is taken away, and is as large, as strong and as old as the one particle of it.
# HYPOTHESIS: 6 is the mark: of 200 systems read 27 have it, 19 of them called "decal", the others a glow or a splash on
# the ground; all have nSecondaryFacing 20. Drawn as a card, the ring of a knight's heal (547291, 12 m) stood behind him
# like a white sun.
# OURS: how far up and down it reaches (rule effects.mark_reach); a system of several marks at once keeps its cards, laid flat.
extends Decal

const Rules = preload("res://viewer/rules.gd")
const Decals = preload("res://viewer/decals.gd")
const MARK := 6
const PIXELS_MOST := 512

var em: CPUParticles3D
var card := Vector2.ONE
var age := 0.0
var lit := false


static func is_mark(x: Dictionary) -> bool:
	return int(x.get("type", -1)) == MARK and Rules.flag("effects.marks_on_ground", true)


## Lays the mark `d` in place of the card of `e`; false when it is no single picture.
static func lay(e: CPUParticles3D, d: Dictionary, x: Dictionary) -> bool:
	if not is_mark(x) or e.amount != 1:
		return false
	if d.has("press"):
		_press(e, d)
		return true
	if int(d.get("frames", 1)) > 1 or not (d.get("sprite") is Image):
		return false
	# (a shader that only bends the ground's light, "..._normalOnly", "..._normalAOOnly", has no colour to lay: not drawn; nor is
	# a picture without a shape of its own, whose edge is as full as its middle: it would lie there as a square. OURS)
	var kind := String(x.get("shader", "")).to_lower()
	if ["normalonly", "normalaoonly", "unique_interactives"].any(func(k): return kind.contains(k)) or _square(d.sprite):
		e.mesh = null
		return true
	var m = load("res://viewer/ground_mark.gd").new()
	m.em = e
	m.card = (e.mesh as QuadMesh).size if e.mesh is QuadMesh else Vector2.ONE
	var sh := String(x.get("shader", ""))
	m.lit = sh.contains("_lit")
	if not d.has("mark"):
		d["mark"] = _pictures(d.sprite, m.lit)
	m.texture_albedo = d.mark[0]
	m.texture_emission = d.mark[1]
	m.transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3.ZERO)
	m.cull_mask = 1 << (Decals.GROUND_LAYER - 1)
	m.upper_fade = 0.0001
	m.lower_fade = 0.0001
	e.mesh = null
	e.add_child(m)
	m.show_at(0.0)
	return true


## A mark pressed into the ground (state_looks.gd _press): one decal bends the ground's light by the normals within the shape,
## a second darkens it by the shade. OURS: how much (rule effects.press_shade); without a shade of its own it only bends.
static func _press(e: CPUParticles3D, d: Dictionary) -> void:
	if not d.has("pressed"):
		var p: Dictionary = d.press
		var side: Vector2i = (p.normal as Image).get_size().min(Vector2i(PIXELS_MOST, PIXELS_MOST))
		var at := {}
		for k in ["normal", "shape", "shade"]:
			if not p.has(k):
				continue
			var img: Image = (p[k] as Image).duplicate()
			img.resize(side.x, side.y, Image.INTERPOLATE_BILINEAR)
			at[k] = img.get_data()
		var bent := PackedByteArray()
		var dark := PackedByteArray()
		var normal := PackedByteArray()
		bent.resize(side.x * side.y * 4)
		dark.resize(bent.size())
		normal.resize(bent.size())
		var shade := Rules.num("effects.press_shade", 0.8)
		for i in range(0, bent.size(), 4):
			var a: int = at.shape[i]
			bent[i] = 255
			bent[i + 1] = 255
			bent[i + 2] = 255
			bent[i + 3] = a
			dark[i + 3] = roundi(a * (1.0 - float(at.shade[i]) / 255.0) * shade) if at.has("shade") else 0
			normal[i] = at.normal[i]
			normal[i + 1] = at.normal[i + 1]
			normal[i + 2] = 255
			normal[i + 3] = 255
		d["pressed"] = [bent, normal, dark].map(func(px):
			var one := Image.create_from_data(side.x, side.y, false, Image.FORMAT_RGBA8, px)
			one.generate_mipmaps()
			return ImageTexture.create_from_image(one))
		if not d.press.has("shade"):
			d.pressed[2] = null
	var card_size := (e.mesh as QuadMesh).size if e.mesh is QuadMesh else Vector2.ONE
	e.mesh = null
	for k in 2:
		if k == 1 and d.pressed[2] == null:
			continue
		var m = load("res://viewer/ground_mark.gd").new()
		m.em = e
		m.card = card_size
		m.lit = true
		m.texture_albedo = d.pressed[0 if k == 0 else 2]
		if k == 0:
			m.texture_normal = d.pressed[1]
			m.albedo_mix = 1.0 if d.press.has("painted") else 0.0
		m.transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3.ZERO)
		m.cull_mask = 1 << (Decals.GROUND_LAYER - 1)
		m.upper_fade = 0.0001
		m.lower_fade = 0.0001
		e.add_child(m)
		m.show_at(0.0)


static func _square(sprite: Image) -> bool:
	if sprite.is_compressed():
		return false
	var n := sprite.get_size()
	return [[0, 0], [n.x - 1, 0], [0, n.y - 1], [n.x - 1, n.y - 1], [n.x / 2, 0], [n.x / 2, n.y - 1]].all(func(p): return sprite.get_pixel(p[0], p[1]).a > 0.9)


# [what it covers the ground with, what it shines with or null]: an unlit picture shines by itself, in its own alpha.
static func _pictures(sprite: Image, by_light: bool) -> Array:
	var img: Image = sprite.duplicate()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	if maxi(img.get_width(), img.get_height()) > PIXELS_MOST:
		img.resize(mini(img.get_width(), PIXELS_MOST), mini(img.get_height(), PIXELS_MOST))
	if by_light:
		img.generate_mipmaps()
		return [ImageTexture.create_from_image(img), null]
	var cover := img.get_data()
	var shine := cover.duplicate()
	for i in range(0, cover.size(), 4):
		var a := cover[i + 3]
		for k in 3:
			shine[i + k] = shine[i + k] * a / 255
			cover[i + k] = 0
		shine[i + 3] = 255
	var out := []
	for px in [cover, shine]:
		var one := Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, px)
		one.generate_mipmaps()
		out.append(ImageTexture.create_from_image(one))
	return out


func _process(dt: float) -> void:
	if em == null or not is_instance_valid(em):
		return
	age += dt * em.speed_scale
	show_at(age)


## As the particle is `t` seconds after its birth; one that goes on is born anew at the end of its life.
func show_at(t: float) -> void:
	var life := maxf(em.lifetime, 0.01)
	if em.one_shot and t > life:
		visible = false
		return
	var u := clampf(t / life, 0.0, 1.0) if em.one_shot else fmod(t, life) / life
	var s := em.scale_amount_max * (em.scale_amount_curve.sample(u) if em.scale_amount_curve != null else 1.0)
	size = Vector3(maxf(card.x * s, 0.01), maxf(Rules.num("effects.mark_reach", 3.0), 0.1), maxf(card.y * s, 0.01))
	var c := (em.color_ramp.sample(u) if em.color_ramp != null else Color.WHITE) * em.color
	visible = c.a > 0.002 and s > 0.001
	modulate = Color(c.r, c.g, c.b, c.a)
	emission_energy = c.a
