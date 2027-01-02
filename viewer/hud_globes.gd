# The globes' liquids on the bottom bar, and what the mouse reads over a globe.
#
# From the game: PlayerClassDefinition.snoActorResourceGlobe: the class's globe actor; its snoAppearance and
#   tDefaultLook.dwLookHash, found among ptAppearanceLooks by szLookName: the look; that look's material in
#   ptAppearanceMaterials. The life's: the action bar's HealthBallActor (480638), its first look. Of the material:
#   two colour textures (eShaderTex 11, 13), the bright line at the surface (15), the shadow (17), the light spot (43),
#   the flow (88), each with its scale, start and speed (ptTexAnim); the values "...highResource_brightnessMultiplier",
#   "...lowResource_brightnessMultiplier" (the life's: "...Health_..."), "resourceOrb_AddColor",
#   "healthGlobe_innerGlow_multiplier", "resourceOrb_rimMultiplyColor", "particle flow power".
#   The words: UIToolTips (4280) LifeDescription and ResourceDesc_<kind>; their look: ToolTip (4046), template "text_fixedwidth".
# HYPOTHESIS: the material's shader is not read. How its values meet is ours: the two textures multiplied, made brighter
#   from the low value to the high one with the fill, the add colour lit by the spot, the rim's colour where the shadow
#   mask is dark. The first number of a texture's speed is taken as turns in a second.
# OURS (rules.gd hud.globe_*): the flat disc in place of the globe's 3D model, the light's strength, the shadow's, the
#   flow's, the wave of the surface, the glass of the empty part tinted with the liquid (so an empty globe is seen to be
#   a globe with 0 in it), "now/most" as the text's number, the tooltip's place.
# The second resource (hero.gd second_resource): the globe's model has a left half, a right half and a whole, and
#   ptAppearanceMaterials[].ptSOAs[].dwFlags says which of them a look has on: the two halves for the warlock alone (the
#   record's divider ManaBallFrame_Warlock_Divider over them), the whole for the rest. The rogue's combo points are the
#   action bar's Rogue_Pips, Rogue_Pip1..3. HYPOTHESIS: the right half is the second resource's (SecondaryResourceTooltip
#   stands at the globe's right edge).
# NOT DONE: Rogue_FX_Point1..3 and the pips' sounds; LowResource, the fortify and barrier overlays, the injured life, the unlimited resource.
extends Control

const Rules = preload("res://viewer/rules.gd")
const PanelKit = preload("res://viewer/ui_panel_kit.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const LIFE_ACTOR := 480638      # ActionBar HealthBallActor
const TOOLTIPS := 4280
const TIP_DIALOG := 4046
const TIP_TEMPLATE := "text_fixedwidth"
const TIP_WIDTH := 474.0         # that template's text_stack nWidth
const TIP_SIDE := 25.0           # that template's tMargins.flLeft 10 and flTextInsetX 15, which the dialog builder leaves out at the sides
# PlayerClassDefinition.tPrimaryResource.eType -> the end of its texts' names in UIToolTips
const KINDS := {0: "Mana", 1: "Fury", 3: "Energy", 4: "ComboPoints", 5: "Spirit", 6: "Essence", 7: "Vigor", 9: "Faith", 10: "Wrath", 11: "Dominance"}
const PIPS := {4: ["Rogue_Pips", "Rogue_Pip"]}      # a second resource counted in points -> its control, its marks' name
const DIVIDER := "ManaBallFrame_Warlock_Divider"
const SLOTS := {11: "one", 13: "two", 15: "line", 17: "shade", 43: "spot", 88: "flow"}
const ROUND := 0.42             # the disc's radius in its square, as hud.gd's ROUND_SHADER
const SHADER := "shader_type canvas_item;
uniform float fill = 1.0;
uniform sampler2D t_one : repeat_enable, filter_linear;
uniform sampler2D t_two : repeat_enable, filter_linear;
uniform sampler2D t_line : repeat_disable, filter_linear;
uniform sampler2D t_shade : repeat_disable, filter_linear;
uniform sampler2D t_spot : repeat_disable, filter_linear;
uniform sampler2D t_flow : repeat_enable, filter_linear;
uniform vec4 at_one = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 at_two = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 at_flow = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec2 go_one;
uniform vec2 go_two;
uniform vec2 go_flow;
uniform bool has_line = false;
uniform bool has_shade = false;
uniform bool has_spot = false;
uniform bool has_flow = false;
uniform float low = 1.0;
uniform float high = 1.0;
uniform float spot_much = 0.0;
uniform vec3 add_color;
uniform vec3 rim_color = vec3(1.0);
uniform float line_at = 0.5;
uniform float flow_much = 0.0;
uniform float shine = 1.0;
uniform float shadow = 0.5;
uniform float wave = 0.01;
uniform float glass = 0.1;
uniform vec2 part = vec2(0.0, 1.0);      // the slice of the globe, left to right
vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
void fragment() {
	vec2 uv = (UV - 0.5) / 0.84 + 0.5;
	float d = distance(uv, vec2(0.5));
	float round_a = 1.0 - smoothstep(0.476, 0.5, d);
	vec2 off = vec2(0.0);
	if (has_flow) {
		off = (texture(t_flow, uv * at_flow.xy + at_flow.zw + fract(go_flow * TIME)).rg - 0.5) * flow_much;
	}
	vec3 c = lin(texture(t_one, uv * at_one.xy + at_one.zw + fract(go_one * TIME) + off).rgb)
		* lin(texture(t_two, uv * at_two.xy + at_two.zw + fract(go_two * TIME) + off).rgb) * mix(low, high, fill);
	if (has_spot) {
		c *= 1.0 + add_color * lin(texture(t_spot, uv).rgb) * spot_much;
	}
	if (has_shade) {
		c *= mix(vec3(1.0), mix(rim_color, vec3(1.0), lin(texture(t_shade, uv).rgb)), shadow);
	}
	float moving = step(0.001, fill) * step(fill, 0.999);
	float level = 1.0 - fill + moving * wave * (sin(uv.x * 9.0 + TIME * 2.1) + 0.6 * sin(uv.x * 17.0 - TIME * 3.3));
	float full = smoothstep(level - 0.006, level + 0.006, uv.y) * step(0.001, fill);
	vec3 seen = 1.0 - exp(-c * shine);
	vec3 line = vec3(0.0);
	float lv = uv.y - level + line_at;
	if (has_line && lv > 0.0 && lv < 1.0) {
		line = lin(texture(t_line, vec2(uv.x, lv)).rgb) * moving;
	}
	float bright = clamp(max(line.r, max(line.g, line.b)), 0.0, 1.0);
	float a = max(max(full, glass), bright);
	COLOR = vec4(pow(clamp(seen + line, 0.0, 1.0), vec3(1.0 / 2.2)), a * round_a * step(part.x, uv.x) * step(uv.x, part.y));
}"

var hud = null                 # hud.gd: its view, bar_root, _life_mat, _resource_mat, _on_worker
var words := {}                # "life", "resource", "second" -> the game's text with {s1}
var _halves := false           # the globe shows two liquids
var _second_mat: ShaderMaterial = null
var _pips: Control = null      # the marks of the points, when the class has them
var kit = null
var tip: Control = null
var _actor := 0
var _asked_tip := false
var _on := ""                  # the globe the mouse is on: "life", "resource", ""
var _since := 0.0
var _said := ""
var held := ""                 # for the checks: shown as if the mouse were there


func setup(p_hud) -> void:
	hud = p_hud
	name = "globes"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ---- the records (on the worker) ----

static func _json(storage, id: int) -> Dictionary:
	var text: String = storage.record_json(id) if id > 0 else ""
	var r = JSON.parse_string(text) if text != "" else null
	return r if r is Dictionary else {}


static func _sno(v) -> int:
	return int(v.get("sno", 0)) if v is Dictionary else 0


## The materials of the parts an actor's own look has on: one, a globe whole; two, its left half and its right one.
static func liquids_of(storage, actor: int) -> Array:
	var a := _json(storage, actor)
	var app := _json(storage, _sno(a.get("snoAppearance")))
	var looks: Array = app.get("ptAppearanceLooks", [])
	var look := int((a.get("tDefaultLook", {}) as Dictionary).get("dwLookHash", 0)) & 0xffffffff
	var at := 0
	for i in looks.size():
		if looks[i] is Dictionary and (int(looks[i].get("szLookName", 0)) & 0xffffffff) == look:
			at = i
	var out := []
	for p in app.get("ptAppearanceMaterials", []):
		var per_look: Array = p.get("ptSOAs", [])
		if at >= per_look.size() or not (per_look[at] is Dictionary) or int(per_look[at].get("dwFlags", 0)) & 1 == 0:
			continue
		var id := _sno(per_look[at].get("snoMaterial"))
		if id > 0 and _has_colours(_json(storage, id)):
			out.append(id)
	return out


static func _has_colours(m: Dictionary) -> bool:
	var slots := []
	for t in (m.get("tUberMaterial", {}) as Dictionary).get("ptMatTexList", []):
		if t.get("tMatTex") is Dictionary and _sno(t.tMatTex.get("snoTex")) > 0:
			slots.append(int(t.eShaderTex))
	return 11 in slots and 13 in slots


static func _first(v) -> float:
	return float(v[0]) if v is Array and not v.is_empty() else 0.0


## The shader's parameters from the material's record; {} when it has not what a liquid needs.
static func liquid(storage, material: int) -> Dictionary:
	var um: Dictionary = _json(storage, material).get("tUberMaterial", {})
	var out := {}
	for t in um.get("ptMatTexList", []):
		var slot := int(t.get("eShaderTex", 0))
		if not SLOTS.has(slot) or not (t.get("tMatTex") is Dictionary):
			continue
		var d: Dictionary = storage.texture_image(_sno(t.tMatTex.get("snoTex")), 0) if _sno(t.tMatTex.get("snoTex")) > 0 else {}
		if d.is_empty():
			continue
		var n: String = SLOTS[slot]
		out["t_" + n] = ImageTexture.create_from_image(Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba))
		out["has_" + n] = true
		if n == "line":
			out["line_at"] = _brightest_row(d)
		var an = t.tMatTex.get("ptTexAnim")
		var m: Dictionary = an[0] if an is Array and not an.is_empty() and an[0] is Dictionary else {}
		out["at_" + n] = Vector4(float(m.get("flUScale", 1.0)), float(m.get("flVScale", 1.0)), float(m.get("flUTransInitial", 0.0)), float(m.get("flVTransInitial", 0.0)))
		out["go_" + n] = Vector2(_first(m.get("unk_803e8a7")), _first(m.get("unk_42b1708")))
	if not out.has("t_one") or not out.has("t_two"):
		return {}
	var val := {}
	for w in (um.get("ptRunTimeMaterialValues", []) as Array).slice(0, 1):
		for list in ["arMaterialScalarValues", "arMaterialVectorValues"]:
			for e in w.get(list, []):
				var v = e.get("tValue")
				if v is Dictionary and v.get("snoMaterialValue") is Dictionary:
					val[String(v.snoMaterialValue.get("name", ""))] = v.get("value")
	out["high"] = float(val.get("resourceOrb_highResource_brightnessMultiplier", val.get("healthGlobe_highHealth_brightnessMultiplier", 1.0)))
	out["low"] = float(val.get("resourceOrb_lowResource_brightnessMultiplier", val.get("healthGlobe_lowHealth_brightnessMultiplier", 1.0)))
	out["spot_much"] = float(val.get("healthGlobe_innerGlow_multiplier", 0.0))
	out["add_color"] = _color(val.get("resourceOrb_AddColor"), Vector3.ZERO)
	out["rim_color"] = _color(val.get("resourceOrb_rimMultiplyColor"), Vector3.ONE)
	out["flow_much"] = float(val.get("particle flow power", 0.0))
	return out


## Where in the line's picture its bright edge is (0 top, 1 bottom): that row goes on the surface. Ours: the life's
## picture holds it higher than the resources', with a start of its own whose sense is not known.
static func _brightest_row(d: Dictionary) -> float:
	var w := int(d.width)
	var h := int(d.height)
	var best := -1
	var at := 0.5
	for y in h:
		var i := (y * w + w / 2) * 4
		var b: int = d.rgba[i] + d.rgba[i + 1] + d.rgba[i + 2]
		if b > best:
			best = b
			at = (y + 0.5) / h
	return at


static func _color(v, other: Vector3) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and v.size() >= 3 else other


## Everything the globes of a hero need: {life, resource: shader parameters, words, class, materials}.
static func read(storage, actor: int) -> Dictionary:
	var cls: int = load("res://viewer/inventory.gd").class_of_actor(storage, actor)
	var c := _json(storage, cls)
	var of := {"life": liquids_of(storage, LIFE_ACTOR), "resource": liquids_of(storage, _sno(c.get("snoActorResourceGlobe")))}
	var kind := int((c.get("tPrimaryResource", {}) as Dictionary).get("eType", -1))
	var second := int((c.get("tSecondaryResource", {}) as Dictionary).get("eType", -1))
	return {"class": cls, "bars": load("res://viewer/own_bars.gd").read(storage, cls), "servant": load("res://viewer/own_bars.gd").read_servant(storage), "materials": of, "life": liquid(storage, of.life[0]) if not of.life.is_empty() else {},
		"resource": liquid(storage, of.resource[0]) if not of.resource.is_empty() else {},
		"second": liquid(storage, of.resource[1]) if of.resource.size() == 2 else {}, "second_type": second,
		"words": {"life": String(storage.text(TOOLTIPS, "LifeDescription")),
			"resource": String(storage.text(TOOLTIPS, "ResourceDesc_" + String(KINDS[kind]))) if KINDS.has(kind) else "",
			"second": String(storage.text(TOOLTIPS, "ResourceDesc_" + String(KINDS[second]))) if KINDS.has(second) else ""}}


static func dress(mat: ShaderMaterial, params: Dictionary) -> void:
	if mat == null or params.is_empty():
		return                       # the plain disc stays
	var was = mat.get_shader_parameter("fill")
	var sh := Shader.new()
	sh.code = SHADER
	mat.shader = sh
	for k in params:
		if not k in ["has_one", "has_two", "at_line", "at_shade", "at_spot", "go_line", "go_shade", "go_spot"]:
			mat.set_shader_parameter(k, params[k])
	mat.set_shader_parameter("flow_much", float(params.flow_much) * Rules.num("hud.globe_flow", 0.25))
	mat.set_shader_parameter("shine", Rules.num("hud.globe_light", 2.0))
	mat.set_shader_parameter("shadow", Rules.num("hud.globe_shadow", 0.5))
	mat.set_shader_parameter("wave", Rules.num("hud.globe_wave", 0.006))
	mat.set_shader_parameter("glass", Rules.num("hud.globe_glass", 0.22))
	mat.set_shader_parameter("fill", was if was != null else 0.0)


# ---- each frame ----

func _process(dt: float) -> void:
	if hud == null or hud.view == null or hud.view.get("hero") == null:
		return
	var actor := int(hud.view.play_actor) if "play_actor" in hud.view else 0
	if actor > 0 and actor != _actor:
		_actor = actor
		var storage = hud.bar.storage
		hud._on_worker(read.bind(storage, actor), func(got):
			if not is_instance_valid(self) or not (got is Dictionary) or actor != _actor:
				return
			words = got.words
			hud.own_bars = got.bars
			hud.servant_bars = got.servant
			dress(hud._life_mat, got.life)
			dress(hud._resource_mat, got.resource)
			_set_second(got)
			print("hud: globes of class %d, materials %s, life's liquid %s, resource's %s" % [int(got["class"]), got.materials, not got.life.is_empty(), not got.resource.is_empty()]))
	_second_tick()
	_hover(dt)


# The class's second resource is given its place: the globe's right half, or the marks over the bar.
func _set_second(got: Dictionary) -> void:
	var disc := _disc("resource")
	_halves = disc != null and not (got.second as Dictionary).is_empty() and not (got.resource as Dictionary).is_empty()
	var other := _disc("second") as ColorRect
	if _halves and other == null:
		other = ColorRect.new()
		other.name = "second_disc"
		other.mouse_filter = Control.MOUSE_FILTER_IGNORE
		other.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		disc.add_sibling(other)
	if other != null:
		other.visible = _halves
	if _halves:
		_second_mat = ShaderMaterial.new()
		other.material = _second_mat
		dress(_second_mat, got.second)
		_second_mat.set_shader_parameter("part", Vector2(0.5, 1.0))
	if hud._resource_mat != null:
		hud._resource_mat.set_shader_parameter("part", Vector2(0.0, 0.5 if _halves else 1.0))
	var line := _shown(DIVIDER)
	if line != null:
		line.visible = _halves
	if _pips != null and is_instance_valid(_pips):
		_pips.visible = false        # another class's
	_pips = _shown(String(PIPS[int(got.second_type)][0])) if PIPS.has(int(got.second_type)) else null


# A control of the layout on the screen, itself shown or not.
func _shown(control: String) -> Control:
	for n in hud.bar_root.find_children(control, "Control", true, false):
		if hud._shown_in(n.get_parent(), hud.bar_root):
			return n
	return null


func _second() -> Dictionary:
	var hero = hud.view.hero
	return hero.second_resource() if hero.has_method("second_resource") else {}


func _second_tick() -> void:
	if not _halves and _pips == null:
		return
	var s := _second()
	if _halves and _second_mat != null:
		_second_mat.set_shader_parameter("fill", clampf(float(s.now) / float(s.most), 0.0, 1.0) if not s.is_empty() and float(s.most) > 0.0 else 0.0)
	if _pips != null and is_instance_valid(_pips):
		_pips.visible = bool(s.get("points", false))
		if _pips.visible:
			for m in _pips.get_children():
				var at := String(m.name).trim_prefix(String(PIPS[int(s.type)][1]))
				if at.is_valid_int():
					(m as Control).visible = int(at) <= int(s.now)


func _disc(which: String) -> Control:
	return hud.bar_root.find_child(which + "_disc", true, false) if hud.bar_root != null and is_instance_valid(hud.bar_root) else null


# What the open windows leave free of the screen at its left (the group "side_windows", as talk_ui.gd asks it). A page over
# the whole screen (covers_all) leaves nothing, though its free_left says the whole width.
func _free() -> float:
	var out := size.x
	for n in get_tree().get_nodes_in_group("side_windows"):
		if n.has_method("covers_all") and n.covers_all():
			return 0.0
		if n.has_method("free_left"):
			out = minf(out, float(n.free_left()))
	return out


func _under() -> String:
	if held != "":
		return held
	# a window opened under a mouse that stands still: the engine asks again what lies under it only when told to
	if _on != "":
		get_viewport().update_mouse_cursor_state()
	var over := get_viewport().gui_get_hovered_control()
	if over != null and not hud.is_ancestor_of(over) and not hud.view.is_ancestor_of(over):
		return ""                    # a window lies over the bar (the world's picture lies under it)
	for which in ["life", "resource"]:
		var c := _disc(which)
		if c != null and c.is_visible_in_tree():
			var r := c.get_global_rect()
			if r.end.x > _free():
				continue                 # a window lies over the globe
			if get_global_mouse_position().distance_to(r.get_center()) <= r.size.x * ROUND:
				return "second" if which == "resource" and _halves and get_global_mouse_position().x > r.get_center().x else which
	if _pips != null and is_instance_valid(_pips) and _pips.is_visible_in_tree() and _pips.get_global_rect().has_point(get_global_mouse_position()) \
			and _pips.get_global_rect().end.x <= _free():
		return "second"
	return ""


## The text's number: what there is now and the most of it.
func said(which: String) -> String:
	var hero = hud.view.hero
	if String(words.get(which, "")) == "":
		return ""
	var now := float(hero.life if which == "life" else hero.resource)
	var most := float(hero.life_max if which == "life" else hero.resource_max)
	if which == "second":
		var s := _second()
		now = float(s.get("now", 0.0))
		most = float(s.get("most", 0.0))
	if most <= 0.0:
		return ""
	# a hero alive has at least 1; of a resource only the whole points can be paid with
	return String(words[which]).replace("{s1}", "%d/%d" % [ceili(now) if which == "life" else floori(now), roundi(most)])


func _hover(dt: float) -> void:
	var on := _under()
	if on != _on:
		_on = on
		_since = 0.0
	_since += dt
	var text := said(on) if on != "" and _since >= Rules.num("skills.tip_wait", 0.15) else ""
	if text == "":
		_said = ""
		if tip != null:
			tip.visible = false
		return
	if tip == null:
		if not _asked_tip:
			_asked_tip = true
			hud._on_worker(_make_tip, func(made):
				if is_instance_valid(self) and made is Array and made.size() == 2:
					kit = made[0]
					tip = made[1]
					tip.visible = false
					add_child(tip))
		return
	if text != _said or not tip.visible:
		_said = text
		_fill(text)
	var by := _pips if on == "second" and not _halves else _disc(on)
	if by != null:
		_place(by.get_global_rect())


func _make_tip() -> Array:
	var k = PanelKit.new(hud.bar.storage, hud.ui, TIP_DIALOG)
	var p: Control = k.panel(TIP_TEMPLATE, "globe_tip") if k.ok() else null
	var c = p.find_child("text_tooltip", true, false) if p != null else null
	if not (c is Label):
		print("hud: the globes' tooltip is not read")
		return []
	var style: Dictionary = (c.get_meta("ui_style", {}) as Dictionary).duplicate()
	var num: Dictionary = (style.get("num", {}) as Dictionary).duplicate()
	num["nWidth"] = TIP_WIDTH - 2.0 * TIP_SIDE
	num["nMaxWidth"] = num["nWidth"]      # the template's own is wider than the text's place in this box
	style["num"] = num
	c.set_meta("ui_style", style)
	k.dlg.rich_text(c, "{icon:bullet,1.2}{b}x{/b}{i}x{/i}")      # its fonts are read here, not in a frame
	for n in p.find_children("*", "Control", true, false):
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		if String(n.name) == "text_instructionstack":
			(n as Control).visible = false
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return [k, p]


func _fill(text: String) -> void:
	var c: Label = tip.find_child("text_tooltip", true, false)
	c.visible = true
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kit.dlg.rich_text(c, text)
	tip.visible = true
	for i in 2:                      # a text's height is known once its width is
		kit.dlg._place(tip, {}, UiDialog.DESIGN)
	c.position.x = TIP_SIDE
	if c.has_meta("rich"):           # the drawn text as wide as the place it was measured for
		var r: Control = c.get_meta("rich")
		r.set_anchors_preset(Control.PRESET_TOP_LEFT)
		r.position = Vector2.ZERO
		r.size = Vector2(minf(c.size.x, TIP_WIDTH - 2.0 * TIP_SIDE), c.size.y)


func _place(by: Rect2) -> void:
	var k := size.y / UiDialog.DESIGN.y if size.y > 0.0 else 1.0
	tip.scale = Vector2(k, k)
	var stack: Control = tip.find_child("text_stack", true, false)
	var at := Vector2.ZERO
	var n: Node = stack
	while n != null and n != tip:
		at += (n as Control).position
		n = n.get_parent()
	var box: Vector2 = (stack.size if stack != null else tip.size) * k
	var gap := 40.0 * k              # over the globe's frame
	var p := Vector2(by.get_center().x - box.x * 0.5, by.position.y - gap - box.y)
	var room := _free() - box.x - 12.0 * k
	tip.visible = room >= 12.0 * k   # no room beside the window: not shown
	p.x = clampf(p.x, 12.0 * k, maxf(12.0 * k, room))
	p.y = maxf(12.0 * k, p.y)
	tip.position = p - at * k
