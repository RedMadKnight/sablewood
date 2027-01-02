# The bars of the hero's own over his head: his resource (and the second one), his life. The game has an option for each
# (GameOptions OwnResourceOption "a bar of the resource over your character", OwnHealthBarOption).
#
# From the records:
#   PlayerClassDefinition.snoResourceBarForegroundTiledStyle, hResourceBarFillLineImage: the picture that fills the bar and the bright
#       line at its end, a pair for each class; ...SecondaryResource...: the warlock's second one. The rogue has a second resource
#       (combo points) and no bar of it, so it gets none;
#   the dialog Nameplate (57449), NameplateTemplate_Party: HealthWrapper, Player_Resource, Player_SecondaryResource one under the other,
#       each of its named style's size, with a ground, the bar within its insets, a frame over it.
# HYPOTHESIS: this template (of players in one's party) is the hero's own too: no other holds these controls.
# OURS: shown or not (hud.own_resource, hud.own_life: what the option is at first is in no record), the height over his feet (hud.own_bars_up).
extends RefCounted

const Stagger = preload("res://viewer/stagger.gd")      # (its readers of a dialog's record)
const NAMEPLATE := 57449
const TEMPLATE := "NameplateTemplate_Party"
const WRAPPERS := {"life": "HealthWrapper", "resource": "Player_Resource", "second": "Player_SecondaryResource"}


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


static func _rec(storage, id: int) -> Dictionary:
	var r = JSON.parse_string(storage.record_json(id)) if id > 0 else null
	return r if r is Dictionary else {}


## What to draw for the class: [{"of": "life" / "resource" / "second", "wide", "high", "in": [left, top, right, bottom], "back",
## "fill", "line", "frame" (pictures' handles)}], from the top down.
static func read(storage, cls: int) -> Array:
	var c := _rec(storage, cls)
	var n := _rec(storage, NAMEPLATE)
	var root := Stagger._named(n.get("tTemplates", []), TEMPLATE)
	var out := []
	for of in WRAPPERS:
		var w := Stagger._named(root, WRAPPERS[of])
		if w.is_empty() or not (w.get("ptInlineStyle") is Array) or (w.arChildren as Array).size() < 2:
			continue
		var style = Stagger._field(w.ptInlineStyle, "hParentStyle")
		var size := {}
		for st in n.get("ptStyles", []):
			if style is Dictionary and int(st.nKey) == int(style.get("szControlName", 0)):
				size = st
		var bar: Dictionary = w.arChildren[0]
		var tiled := _sno(Stagger._field(bar, "snoProgressForegroundTiledStyle"))
		var line := _handle(Stagger._field(bar, "hProgressFillLineImage"))
		if of != "life":
			var second: bool = of == "second"
			tiled = _sno(c.get("snoSecondaryResourceBarForegroundTiledStyle" if second else "snoResourceBarForegroundTiledStyle"))
			line = _handle(c.get("hSecondaryResourceBarFillLineImage" if second else "hResourceBarFillLineImage"))
		if tiled <= 0:
			continue
		var pieces = _rec(storage, tiled).get("ptWindowPiece", [])
		var inside := ["nLeft", "nTop", "nRight", "nBottom"].map(func(k): return Stagger._number(bar, k))
		out.append({"of": of, "wide": Stagger._number(size, "nWidth"), "high": Stagger._number(size, "nHeight"), "in": inside, "line": line,
			"back": Stagger._picture(w.ptInlineStyle[0]), "fill": int(pieces[0].get("hBackground", 0)) if pieces is Array and not pieces.is_empty() else 0,
			"frame": Stagger._picture(w.arChildren[1])})
	return out


## The bar over one he called (NameplateTemplate_Follower: HealthBarWrapper_Follower 80 x 24, in it ProgressWrapper, HP_Follower, HealthBarFrame_Follower), as
## read() has them. HYPOTHESIS: this one, "HealthBar_Friendly", is a servant's: no template is named after them.
static func read_servant(storage) -> Array:
	var root := Stagger._named(_rec(storage, NAMEPLATE).get("tTemplates", []), "NameplateTemplate_Follower")
	var w := Stagger._named(root, "HealthBarWrapper_Follower")
	var of := Stagger._named(w, "ProgressWrapper")
	var hp := Stagger._named(of, "HP_Follower")
	var frame := Stagger._named(w, "HealthBarFrame_Follower")
	if w.is_empty() or of.is_empty() or hp.is_empty() or frame.is_empty():
		return []
	var high := Stagger._number(w.get("ptInlineStyle"), "nHeight")
	var thick := Stagger._number(of.get("ptInlineStyle"), "nHeight")
	var top := (high - thick) * 0.5 + Stagger._number(of.get("ptInlineStyle"), "nTop")      # (centred, eVerticalAnchoring 1, and moved by nTop)
	var side := func(k: String) -> float: return Stagger._number(hp.get("ptInlineStyle"), k)
	var pieces = _rec(storage, _sno(Stagger._field(hp, "snoProgressForegroundTiledStyle"))).get("ptWindowPiece", [])
	return [{"of": "life", "wide": Stagger._number(w.get("ptInlineStyle"), "nWidth"), "high": high, "line": _handle(Stagger._field(hp, "hProgressFillLineImage")),
		"in": [side.call("nLeft"), top + side.call("nTop"), side.call("nRight"), high - top - thick + side.call("nBottom")], "back_in": [0.0, top, 0.0, high - top - thick],
		"back": Stagger._picture(of.ptInlineStyle[0]), "fill": int(pieces[0].get("hBackground", 0)) if pieces is Array and not pieces.is_empty() else 0,
		"frame": Stagger._picture(frame), "frame_in": [0.0, Stagger._number(frame.get("ptInlineStyle"), "nTop"), 0.0, Stagger._number(frame.get("ptInlineStyle"), "nBottom")]}]


static func _handle(v) -> int:
	if v is Dictionary and v.has("value"):
		v = v.value
	return int(v.get("hImageHandle", 0)) if v is Dictionary else 0


## Draws them on `list` with the lowest one's foot at `foot`. `parts`: {of: 0..1}, one without is not shown; `picture`: (handle) -> Texture2D or false.
static func draw(list, bars: Array, parts: Dictionary, foot: Vector2, k: float, picture: Callable) -> void:
	var shown := bars.filter(func(b): return parts.has(b.of))
	var y: float = foot.y
	for b in shown:
		y -= float(b.high) * k
	for b in shown:
		var whole := Rect2(foot.x - float(b.wide) * k * 0.5, y, float(b.wide) * k, float(b.high) * k)
		y += whole.size.y
		_put(list, picture.call(int(b.back)), _within(whole, b.get("back_in", []), k), Color(0, 0, 0, 0.7))
		var at := whole.position + Vector2(float(b.in[0]), float(b.in[1])) * k
		var room := whole.size - Vector2(float(b.in[0]) + float(b.in[2]), float(b.in[1]) + float(b.in[3])) * k
		var long := room.x * clampf(float(parts[b.of]), 0.0, 1.0)
		if long > 0.0:
			_put(list, picture.call(int(b.fill)), Rect2(at, Vector2(long, room.y)), Color(0.7, 0.7, 0.75))
			var line = picture.call(int(b.line))
			if line is Texture2D and long < room.x:
				var thick: float = room.y * line.get_width() / maxf(1.0, line.get_height())
				list.draw_texture_rect(line, Rect2(at + Vector2(long - thick * 0.5, 0.0), Vector2(thick, room.y)), false)
		var frame = picture.call(int(b.frame))
		if frame is Texture2D:
			list.draw_texture_rect(frame, _within(whole, b.get("frame_in", []), k), false)


static func _within(r: Rect2, by: Array, k: float) -> Rect2:
	return r if by.is_empty() else Rect2(r.position + Vector2(float(by[0]), float(by[1])) * k, r.size - Vector2(float(by[0]) + float(by[2]), float(by[1]) + float(by[3])) * k)


static func _put(list, t, r: Rect2, plain: Color) -> void:
	if t is Texture2D:
		list.draw_texture_rect(t, r, false)
	else:
		list.draw_rect(r, plain)
