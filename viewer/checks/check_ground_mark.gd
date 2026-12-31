# A particle of type 6 is a mark laid on the ground (ground_mark.gd), not a card in the air. Needs no game.
extends SceneTree

var bad := 0


func _init() -> void:
	_run.call_deferred()


func _is(what: String, ok: bool) -> void:
	bad += 0 if ok else 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])


func _emitter(n: int) -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.amount = n
	e.lifetime = 0.5
	e.scale_amount_min = 12.0
	e.scale_amount_max = 12.0
	var q := QuadMesh.new()
	q.size = Vector2(1, 0.5)
	e.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.2, Color(1, 1, 1, 1))
	e.color_ramp = g
	return e


func _picture(full: bool) -> Image:
	var i := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	i.fill(Color(1, 0.5, 0, 1.0 if full else 0.0))
	i.fill_rect(Rect2i(4, 4, 8, 8), Color(1, 0.5, 0, 0.5))
	return i


func _run() -> void:
	await process_frame
	var M = load("res://viewer/ground_mark.gd")
	var x := {"type": 6, "shader": "vfx_decal_uber_unlit_emissive_polaruv"}
	var e := _emitter(1)
	_is("a mark is laid", M.lay(e, {"sprite": _picture(false), "frames": 1}, x) and e.get_child_count() == 1 and e.mesh == null)
	var m: Decal = e.get_child(0)
	_is("it looks down the scene's height", (m.transform.basis * Vector3(0, -1, 0)).is_equal_approx(Vector3(0, 0, -1)))
	m.show_at(0.1)
	_is("as large as the particle: %s" % m.size, is_equal_approx(m.size.x, 12.0) and is_equal_approx(m.size.z, 6.0))
	_is("strongest at its key", m.visible and is_equal_approx(m.modulate.a, 1.0) and is_equal_approx(m.emission_energy, 1.0))
	m.show_at(0.3)
	_is("then it goes out", m.modulate.a < 0.7 and is_equal_approx(m.emission_energy, m.modulate.a))
	e.one_shot = true
	m.show_at(0.6)
	_is("once only when given once", not m.visible)
	var shine: Image = (m.texture_emission as Texture2D).get_image()
	_is("an unlit one shines in its own alpha", absf(shine.get_pixel(8, 8).r - 0.5) < 0.02 and shine.get_pixel(0, 0).r < 0.01)
	var lit := _emitter(1)
	_is("a lit one takes the light", M.lay(lit, {"sprite": _picture(false)}, {"type": 6, "shader": "vfx_decal_uber_lit_normal"}) and (lit.get_child(0) as Decal).texture_emission == null)
	var foot := _emitter(1)
	var press := {"normal": _picture(true), "shape": _picture(true), "shade": _picture(false)}
	_is("a print bends the light and darkens", M.lay(foot, {"press": press}, {"type": 6, "shader": "deprecated_decal_ao_normalonly"}) and foot.get_child_count() == 2
		and (foot.get_child(0) as Decal).texture_normal != null and (foot.get_child(0) as Decal).albedo_mix == 0.0)
	var dirt := _emitter(1)
	_is("dirt carried on is painted", M.lay(dirt, {"press": {"normal": _picture(true), "shape": _picture(true), "painted": true}}, {"type": 6, "shader": "decal_particle_footstep_residual"})
		and dirt.get_child_count() == 1 and (dirt.get_child(0) as Decal).albedo_mix == 1.0)
	var bare := _emitter(1)
	_is("one that only bends the light is not drawn", M.lay(bare, {"sprite": _picture(false)}, {"type": 6, "shader": "vfx_decal_parallax_normalonly"}) and bare.get_child_count() == 0 and bare.mesh == null)
	var full := _emitter(1)
	_is("nor a picture without a shape", M.lay(full, {"sprite": _picture(true)}, x) and full.get_child_count() == 0)
	var many := _emitter(5)
	_is("several keep their cards", not M.lay(many, {"sprite": _picture(false)}, x) and many.mesh != null)
	var other := _emitter(1)
	_is("another type is no mark", not M.lay(other, {"sprite": _picture(false)}, {"type": 0, "shader": "particle_add"}) and other.mesh != null)
	for n in [e, lit, bare, full, many, other]:
		n.free()
	print("ground marks: %s" % ("all well" if bad == 0 else "%d FAILED" % bad))
	quit(1 if bad else 0)
