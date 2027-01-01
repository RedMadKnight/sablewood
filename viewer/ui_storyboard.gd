# Plays the game's UI animations: storyboards (group 90, docs/11_ui.md UI7) on a dialog drawn by
# ui_dialog.gd. A `Storyboard2` control names a storyboard; it animates the control's parent (the
# root tracks) and that parent's descendants (the child tracks, by `szTarget`).
#
# Our readings (HYPOTHESIS where marked, docs/11 UI10):
# - nodes are sorted by flTime; a value between two nodes is interpolated, and holds outside them;
# - eEasing 0 is linear. The other numbers (1..43) have no names in the files: HYPOTHESIS, all are
#   drawn as one smooth curve until their shapes are known. A segment takes the easing of its
#   first node, else of its last;
# - the track field unk_77ed19a = 1 makes the values offsets from the control's own value (they
#   end at 0, the control's rest); 0 sets the value;
# - SetLeft/Top/Right/Bottom/Width/Height/Size/Position set the control's layout fields (nLeft, ...)
#   and lay it out again; SetScale and SetRotation (degrees) turn about the pivot, by default the
#   centre (HYPOTHESIS); SetAlpha is 0..255 (a track of fractions below 1 is 0..1);
# - SetTint is a colour 0..255 whose fourth value does not count (HYPOTHESIS: the splash fades
#   from black with alpha 255 in some tracks and alpha 0 in others);
# - Activation shows or hides; PlayStoryboard starts another storyboard on the same root;
#   PlaySound and PlayUIEffect are not played (counted in `skipped`).
# - eFinishBehavior 1 plays it again from its start (HYPOTHESIS: of the 69 storyboards named with it 53
#   end as they began, Blink_Slow, SkillTree_NodeAvailableLoop, ShieldedEffect_Loop; of the 810 with 0 only 111);
#   2, 3 and 4 are not read: nothing in the files tells them apart;
# - eActivateBehavior 1 with eFinishBehavior 1 plays like 2 (HYPOTHESIS: ShieldedEffect_Loop, Blink_Slow);
# - eActivateBehavior 2 plays when the root comes into view (HYPOTHESIS, it is set on the intros);
#   0 is played by the screen's code (play()).
extends Node

const LAYOUT := {"SetLeft": ["nLeft"], "SetTop": ["nTop"], "SetRight": ["nRight"], "SetBottom": ["nBottom"],
	"SetWidth": ["nWidth"], "SetHeight": ["nHeight"], "SetSize": ["nWidth", "nHeight"], "SetPosition": ["nLeft", "nTop"]}
const STEP := ["Activation", "PlayStoryboard", "PlaySound", "PlayUIEffect"]

static var _cache := {}          # storyboard SNO -> its record (Dictionary), or {} if not read

var dlg                          # the UiDialog
var storage                      # SwStorage
var running := []                # playing: {sno, root, t, dur, tracks}
var started := 0                 # storyboards started (checks)
var skipped := 0                 # sound and effect keys not played
var _dirty := {}                 # controls whose layout fields changed this frame
var _orig := {}                  # control -> its state before any storyboard touched it (restore())


func _init(p_dlg, p_storage) -> void:
	dlg = p_dlg
	storage = p_storage
	name = "Storyboards"


# Plays the dialog's storyboards that start on their own when their root comes into view.
func _ready() -> void:
	for e in dlg.storyboards:
		if not (int(e.activate) == 2 or (int(e.activate) == 1 and int(e.get("finish", 0)) == 1)) or dlg.hidden.has(String(e.name)):
			continue
		var root: Control = (e.control as Control).get_parent()
		if root == null:
			continue
		root.visibility_changed.connect(func():
			if root.is_visible_in_tree():
				play(int(e.sno), root, int(e.get("finish", 0)) == 1))
		if root.is_visible_in_tree():
			_start_idle.call_deferred(int(e.sno), root, int(e.get("finish", 0)) == 1)


func _start_idle(sno: int, root: Control, again := false) -> void:
	for r in running:
		if r.sno == sno and r.root == root:
			return
	play(sno, root, again)


static func record(st, sno: int) -> Dictionary:
	if not _cache.has(sno):
		var v = JSON.parse_string(st.record_json(sno)) if sno > 0 else null
		_cache[sno] = v if v is Dictionary else {}
	return _cache[sno]


static func _sno(v) -> int:
	if v is Dictionary:
		return int(v.get("sno", -1)) if v.get("sno") != null else -1
	return int(v) if v != null else -1


# Starts storyboard `sno` on `root` (from its start if it is playing); false if it cannot be read.
func play(sno: int, root: Control, again := false) -> bool:
	var sb := record(storage, sno)
	if sb.is_empty() or root == null:
		return false
	running = running.filter(func(r): return not (r.sno == sno and r.root == root))
	var tracks := []
	var groups := [[root, sb.get("tRootTracks", {}).get("arTracks", [])]]
	for c in sb.get("arChildControls", []):
		var target := _find(root, String(c.get("szTarget", "")))
		# the splash transitions stand apart from the layers they fade: a name not below the root
		# is looked for in the whole dialog (HYPOTHESIS)
		if target == null and dlg.main != null and root != dlg.main:
			target = _find(dlg.main, String(c.get("szTarget", "")))
		if target != null:
			groups.append([target, c.get("arTracks", [])])
	var dur := 0.0
	for g in groups:
		for t in g[1]:
			var kind := String(t.get("__type", "")).trim_prefix("StoryboardUIControl").trim_prefix("Storyboard").trim_suffix("Track")
			var nodes: Array = (t.get("tNodeCollection", {}).get("arNodes", []) as Array).duplicate()
			if nodes.is_empty():
				continue
			nodes.sort_custom(func(a, b): return float(a.flTime) < float(b.flTime))
			dur = maxf(dur, float(nodes[-1].flTime))
			var frac := false
			if kind == "SetAlpha":
				for n in nodes:
					var v := float(n.get("tValue", 0))
					frac = frac or (v > 0.0 and v < 1.0)
			tracks.append({"target": g[0], "kind": kind, "nodes": nodes, "rel": int(t.get("unk_77ed19a", 0)) != 0, "frac": frac})
	var r := {"sno": sno, "root": root, "t": 0.0, "dur": dur, "tracks": tracks, "prev": -1.0, "again": again and dur > 0.0}
	running.append(r)
	started += 1
	_apply(r)
	return true


# Plays the storyboard of the dialog's Storyboard2 control `name` on that control's parent.
func play_named(ctl_name: String) -> bool:
	for e in dlg.storyboards:
		if String(e.name) == ctl_name:
			return play(int(e.sno), (e.control as Control).get_parent(), int(e.get("finish", 0)) == 1)
	return false


func is_playing(root: Control = null) -> bool:
	for r in running:
		if root == null or r.root == root:
			return true
	return false


func _process(delta: float) -> void:
	if running.is_empty():
		return
	for r in running.duplicate():
		if not is_instance_valid(r.root):
			running.erase(r)
			continue
		if r.again and not (r.root as Control).is_visible_in_tree():
			running.erase(r)                  # shown again it starts again
			continue
		r.t += delta
		_apply(r)
		if r.t >= r.dur:
			if r.again:
				r.t = fmod(r.t, r.dur)
				r.prev = -1.0
			else:
				running.erase(r)
	_relayout()


# A target path: names split by '.', looked for below `root` (a leading '.' or a name not among
# the children is found deeper); "{template-instance}" stands for the instance and is passed over.
func _find(root: Control, path: String) -> Control:
	var at: Node = root
	for seg in path.split(".", false):
		if seg.begins_with("{"):
			continue
		var next: Node = null
		for k in at.get_children():
			if String(k.name) == seg:
				next = k
				break
		if next == null:
			next = _deep(at, seg)
		if next == null:
			return null
		at = next
	return at as Control


func _deep(n: Node, seg: String) -> Node:
	for k in n.get_children():
		if k.has_meta("ui_piece"):
			continue
		if String(k.name) == seg:
			return k
		var f := _deep(k, seg)
		if f != null:
			return f
	return null


static func _ease(e: int, x: float) -> float:
	if e == 0:
		return x
	return x * x * (3.0 - 2.0 * x)


func _apply(r: Dictionary) -> void:
	var t: float = r.t
	for tr in r.tracks:
		var c: Control = tr.target
		if not is_instance_valid(c):
			continue
		var nodes: Array = tr.nodes
		if String(tr.kind) in STEP:
			for n in nodes:
				var nt := float(n.flTime)
				if nt <= t and (nt > r.prev or (r.prev < 0.0 and nt <= 0.0)):
					_step(r, tr, c, n)
			continue
		_set_value(tr, c, _value(nodes, t))
	r.prev = t


# The value at time t: the nodes' values interpolated (each a number or a list of numbers).
func _value(nodes: Array, t: float):
	if t <= float(nodes[0].flTime):
		return nodes[0].get("tValue")
	for i in range(nodes.size() - 1):
		var a = nodes[i]
		var b = nodes[i + 1]
		var ta := float(a.flTime)
		var tb := float(b.flTime)
		if t <= tb:
			var e := int(a.get("eEasing", 0) if a.get("eEasing") != null else 0)
			if e == 0:
				e = int(b.get("eEasing", 0) if b.get("eEasing") != null else 0)
			var x := _ease(e, (t - ta) / (tb - ta) if tb > ta else 1.0)
			return _lerp(a.get("tValue"), b.get("tValue"), x)
	return nodes[-1].get("tValue")


static func _lerp(a, b, x: float):
	if a is Array and b is Array:
		var out := []
		for i in mini(a.size(), b.size()):
			out.append(lerpf(float(a[i]), float(b[i]), x))
		return out
	return lerpf(float(a if a != null else 0), float(b if b != null else 0), x)


func _step(r: Dictionary, tr: Dictionary, c: Control, n: Dictionary) -> void:
	_remember(c)
	_orig[c].activated = true
	match String(tr.kind):
		"Activation":
			if not dlg.hidden.has(String(c.name)):
				c.visible = int(n.get("activate", 1)) != 0
		"PlayStoryboard":
			var s := _sno(n.get("snoStoryboard"))
			if s > 0 and s != int(r.sno):
				play(s, c)
		_:
			skipped += 1


# The control's value before the storyboard touched it (for offsets), kept once per field.
func _base(c: Control, key: String, now) -> Variant:
	var b: Dictionary = c.get_meta("sb_base", {})
	if not b.has(key):
		b[key] = now
		c.set_meta("sb_base", b)
	return b[key]


func _set_value(tr: Dictionary, c: Control, v) -> void:
	_remember(c)
	var kind := String(tr.kind)
	var rel: bool = tr.rel
	if LAYOUT.has(kind):
		var s: Dictionary = c.get_meta("ui_style", {})
		if s.is_empty():
			return
		var keys: Array = LAYOUT[kind]
		var vals: Array = v if v is Array else [v]
		for i in mini(keys.size(), vals.size()):
			var k: String = keys[i]
			var own := float(s.num.get(k, c.size.x if k == "nWidth" else (c.size.y if k == "nHeight" else 0.0)))
			s.num[k] = (float(_base(c, k, own)) + float(vals[i])) if rel else float(vals[i])
		_dirty[c] = true
		return
	match kind:
		"SetAlpha":
			c.modulate.a = clampf(float(v) if tr.frac else float(v) / 255.0, 0.0, 1.0)
		"SetTint":
			var col := Color(float(v[0]) / 255.0, float(v[1]) / 255.0, float(v[2]) / 255.0)
			var pieces := c.get_children().filter(func(k): return k.has_meta("ui_piece"))
			if pieces.is_empty():
				c.modulate = Color(col.r, col.g, col.b, c.modulate.a)
			else:
				for p: CanvasItem in pieces:
					p.self_modulate = Color(col.r, col.g, col.b, 1.0)
		"SetTextColor":
			if c is Label:
				c.add_theme_color_override("font_color", Color8(int(v[0]), int(v[1]), int(v[2]), int(v[3]) if v.size() > 3 else 255))
		"SetScale":
			var sc := Vector2(float(v[0]), float(v[1])) if v is Array else Vector2(float(v), float(v))
			if rel:
				sc += _base(c, "scale", c.scale)
			_pivot(c)
			c.scale = sc
		"SetRotation":
			var deg := float(v) + (float(_base(c, "rotation", c.rotation_degrees)) if rel else 0.0)
			_pivot(c)
			c.rotation_degrees = deg
		"SetPivot":
			c.set_meta("sb_pivot", Vector2(float(v[0]), float(v[1])))
			_pivot(c)
		"SetFontScale":
			if c is Label:
				var base := int(_base(c, "font", c.get_theme_font_size("font_size")))
				c.add_theme_font_size_override("font_size", maxi(1, roundi(base * float(v))))


func _pivot(c: Control) -> void:
	c.pivot_offset = c.size * (c.get_meta("sb_pivot", Vector2(0.5, 0.5)) as Vector2)


# Lays out again the controls whose fields changed: inside a stack, the whole stack.
func _relayout() -> void:
	if _dirty.is_empty():
		return
	for c: Control in _dirty:
		if not is_instance_valid(c):
			continue
		var p := c.get_parent() as Control
		if p == null:
			continue
		var ps: Dictionary = p.get_meta("ui_style", {})
		if not ps.is_empty() and String(ps.type) in ["StackPanel", "WrapPanel"]:
			dlg._layout_children(p, ps)
		else:
			dlg._place(c, {}, p.size)
	_dirty.clear()


func _remember(c: Control) -> void:
	if _orig.has(c):
		return
	var s: Dictionary = c.get_meta("ui_style", {})
	var pieces := {}
	for k in c.get_children():
		if k.has_meta("ui_piece"):
			pieces[k] = (k as CanvasItem).self_modulate
	_orig[c] = {"modulate": c.modulate, "scale": c.scale, "rotation": c.rotation_degrees, "visible": c.visible,
		"num": (s.num as Dictionary).duplicate() if s.has("num") else {}, "pieces": pieces}


# Stops every storyboard and puts the controls back as they were before any played (a screen shown
# again starts from its rest, e.g. the title after the splash transition faded it out).
func restore() -> void:
	running.clear()
	for c in _orig:
		if not is_instance_valid(c):
			continue
		var o: Dictionary = _orig[c]
		c.modulate = o.modulate
		c.scale = o.scale
		c.rotation_degrees = o.rotation
		if o.has("activated"):
			c.visible = o.visible
		var s: Dictionary = c.get_meta("ui_style", {})
		if s.has("num"):
			s.num.clear()
			s.num.merge(o.num)
			_dirty[c] = true
		for p in o.pieces:
			if is_instance_valid(p):
				(p as CanvasItem).self_modulate = o.pieces[p]
		c.remove_meta("sb_base")
	_orig.clear()
	_relayout()
