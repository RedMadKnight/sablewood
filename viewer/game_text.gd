# The game's text markup, turned into what our text controls draw. One converter for every string
# of the game (loading tips, dialog texts, subtitles, names, tooltips):
#
#   const GameText = preload("res://viewer/game_text.gd")
#   GameText.fill(rich_text_label, text, opts)     # a RichTextLabel, with colours, bold, icons
#   GameText.to_bbcode(text, opts)                 # the same as a BBCode string (no icons)
#   GameText.plain(text, opts)                     # no styling at all (Label, Button, logs)
#
# The forms, counted over the 220,586 Polish strings of the game's 63,966 string lists (group 42):
#
#   {c_name}..{/c}, {/c_name}   colour span. The colour is the game's: GlobalUIData.arFontColorsExt
#                               (the globals' record "ui"), the entry whose szToken is the GBID
#                               hash (DJB2 from 0, lower case) of "c_name". 62 of the 65 names
#                               used resolve; an unknown name keeps the text's own colour.
#   {c:AARRGGBB}..{/c}          colour span with the colour written out (418).
#   {b}..{/b}                   bold (502): the font record's snoBoldStyle (FontDefinition).
#   {i}..{/i}                   italic (122): snoItalicStyle, else slanted by the text control.
#   {u}..{/u}                   underline (2,562).
#   {icon:name, scale}          picture in the line (8,850; also written {Icon:..}). The frame's
#                               handle is the DJB2 hash of the name AS WRITTEN (case kept; 708 of
#                               the 783 names are in base/misc/2d_table.dat; the rest are the
#                               input device's glyphs: button1, l3, lmb). Not found: dropped.
#   \r\n                        line break (5,031).
#   {if:cond}..{else}..{/if}    condition (1,950). opts.conds[cond]; unknown is false (ours).
#   [expr|format|]              a value with a format (6,821): [8|0%|], [{VALUE}*100|1%|].
#   {s1}, {VALUE}, {SF_3}, {payload:..}, {Resource Cost}, {hotkey:..}, {ITEM}, ...
#                               value slots: every other {..}. opts.values[name]; with no value
#                               the slot shows opts.missing (default MISSING), never its braces.
#   |4one:few:many;             the form for the number before it (427): Polish plural rule.
#   |5male:female;              the form for the hero's gender (1,767): opts.female.
#   [ms]a[fs]b[ns]c[p]d         one text per grammatical gender and number (30,000 tags);
#   [m]a[f]b                    opts.form names the wanted one, else the first (ours).
#   [PH], [DNT], [WIP], [ph]    the developers' marks before a text: dropped (as Game.shown_text).
#   {creditee} {role} {group} {thirdParty} {list}   the credits screen's line styles: dropped.
#   {19845-22377}               a pair of numbers before prayer lines (1,080): dropped.
#   <..>                        plain text (chat command help), kept.
#
# opts: values {name: value}, conds {name: bool}, female bool, form String ("ms", "fs", "ns",
# "p", "m", "f"), missing String, keep_slots bool (value slots and |4 |5 forms stay as written,
# for callers that fill them in themselves), colors {token hash: Color} (font_colors),
# icon Callable(name: String) -> Texture2D (fill only), icon_height float (fill only).
extends RefCounted

const Rules = preload("res://viewer/rules.gd")
# ours (rule text.missing_value): what a value slot with no value shows
static var MISSING: String:
	get: return Rules.text("text.missing_value", "…")
const GLOBALS_GROUP := 21            # the globals; the record named "ui" is GlobalUIData
const GRAMMAR := ["ms", "fs", "ns", "p", "mp", "fp", "np", "m", "f", "n"]
const DROPPED := ["creditee", "role", "group", "thirdparty", "list", "else", "/if"]

static var _colors := {}             # token hash -> Color
static var _colors_from = null       # the storage they were read from
static var _re := {}                 # compiled patterns
static var _lock := Mutex.new()      # both memories are asked by the picture's thread and by the worker's


static func _rx(key: String, pattern: String) -> RegEx:
	_lock.lock()
	var known: RegEx = _re.get(key)
	if known == null:
		known = RegEx.create_from_string(pattern)
		_re[key] = known
	_lock.unlock()
	return known


## The game's GBID hash: DJB2 from 0. Colour tokens hash the lower-cased name, icon frames the
## name as written.
static func token_hash(s: String, lower := true) -> int:
	var h := 0
	for b in (s.to_lower() if lower else s).to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h


## The named text colours: GlobalUIData.arFontColorsExt as {szToken: Color}. Read once.
static func font_colors(storage) -> Dictionary:
	if storage == null:
		return {}
	_lock.lock()
	var known = _colors if _colors_from == storage else null
	_lock.unlock()
	if known != null:
		return known
	var made := {}
	for e in storage.toc_entries(GLOBALS_GROUP):
		if String(e.name) != "ui":
			continue
		var j = JSON.parse_string(storage.record_json(int(e.id)))
		if not (j is Dictionary and j.get("ptContent") is Array and (j.ptContent as Array).size() > 0):
			continue
		for c in (j.ptContent[0] as Dictionary).get("arFontColorsExt", []):
			var v: Array = c.get("rgbaColor", [])
			if v.size() >= 3 and not made.has(int(c.szToken)):   # the first of a token wins
				made[int(c.szToken)] = Color8(int(v[0]), int(v[1]), int(v[2]), int(v[3]) if v.size() > 3 else 255)
	_lock.lock()
	_colors = made                       # whole, for the other thread
	_colors_from = storage
	_lock.unlock()
	return made


## Whether `text` holds any markup the converter changes.
static func has_markup(text: String) -> bool:
	return text.contains("{") or text.contains("|4") or text.contains("|5") or text.contains("[") or text.contains("\r")


# ---- reading ----

# The text as a list of pieces:
#   {t = "text", s}, {t = "open", tag = "color" | "b" | "i" | "u", color}, {t = "close", tag},
#   {t = "icon", name, scale}
static func parse(text: String, opts := {}) -> Array:
	var keep: bool = bool(opts.get("keep_slots", false))
	var s := text.replace("\r\n", "\n").replace("\r", "\n")
	s = _pick_form(s, opts)
	s = _conditions(s, opts)
	var out: Array = []
	var colors: Dictionary = opts.get("colors", _colors)
	var values: Dictionary = opts.get("values", {})
	var missing := String(opts.get("missing", MISSING))
	# one pass: {tag}, [expr|format|], |4forms; and |5forms;
	var re := _rx("tok", "\\{([^{}]*)\\}|\\[([^\\[\\]|]*)(?:\\|([^\\[\\]]*))?\\]|\\|([45])([^;\\n|]*)(;|$|(?=\\n))")
	var at := 0
	var last_number = null           # the number a |4 form follows
	for m in re.search_all(s):
		if m.get_start() > at:
			var lit := s.substr(at, m.get_start() - at)
			_text(out, lit)
			var n = _last_number(lit)
			if n != null:
				last_number = n
		at = m.get_end()
		if m.get_string(4) != "":
			# |4 and |5: the forms, a leading empty one dropped ("|5:obu:oboje;")
			if keep:
				_text(out, m.get_string())
				continue
			var forms := m.get_string(5).split(":")
			if forms.size() > 1 and forms[0] == "":
				forms.remove_at(0)
			var k := 0
			if m.get_string(4) == "5":
				k = 1 if bool(opts.get("female", false)) else 0
			else:
				k = _plural(last_number, forms.size())
			_text(out, forms[clampi(k, 0, forms.size() - 1)])
			continue
		if m.get_string().begins_with("["):
			# a value: "[expr|format|]", or "[expr]" with no format when it names a value
			# ("[{VALUE}]", "[SF_3]", "[Affix_Value_1]"; ours: told from words in brackets,
			# "[muzyka cichnie]", by a brace, underscore, dot, quote, star or parenthesis)
			var is_value := m.get_start(3) >= 0 or _rx("expr", "[{_.\"*(]").search(m.get_string(2)) != null
			if keep or not is_value:
				_text(out, m.get_string())
				continue
			# after the format a few strings go on: "[Affix_Value_1|%x|*100]" (7+; HYPOTHESIS: the
			# value times 100, then the format); anything longer ("[a|1|+b|1|]") has no value here
			var tail := m.get_string(3).split("|")
			var more := "|".join(tail.slice(1)).strip_edges()
			var v = null
			if more == "":
				v = _value(m.get_string(2), values)
			elif not more.contains("|"):
				v = _value("(" + m.get_string(2) + ")" + more, values)
			if v == null:
				_text(out, missing)
			else:
				_text(out, format_value(float(v), tail[0]))
				last_number = float(v)
			continue
		var tag := m.get_string(1).strip_edges()
		var low := tag.to_lower()
		if low == "b" or low == "i" or low == "u":
			out.append({"t": "open", "tag": low})
		elif low == "/b" or low == "/i" or low == "/u":
			out.append({"t": "close", "tag": low.substr(1)})
		elif low == "/c" or low.begins_with("/c_") or low.begins_with("/c:"):
			out.append({"t": "close", "tag": "color"})
		elif low.begins_with("c:"):
			out.append({"t": "open", "tag": "color", "color": _argb(low.substr(2))})
		elif low.begins_with("c_"):
			out.append({"t": "open", "tag": "color", "color": colors.get(token_hash(low), null)})
		elif low.begins_with("icon:"):
			var parts := tag.substr(5).split(",")
			if not bool(opts.get("no_icons", false)):
				out.append({"t": "icon", "name": parts[0].strip_edges(),
					"scale": float(parts[1]) if parts.size() > 1 and parts[1].strip_edges().is_valid_float() else 1.0})
		elif low in DROPPED or low.begins_with("if:") or _rx("range", "^\\d+-\\d+$").search(low) != null:
			pass
		elif keep:
			_text(out, m.get_string())
		else:
			# a value slot: by its name as written, then without regard to case
			var v = values.get(tag, values.get(low, null))
			if v == null:
				for k in values:
					if String(k).to_lower() == low:
						v = values[k]
			_text(out, missing if v == null else str(v))
			if v != null and str(v).is_valid_float():
				last_number = float(str(v))
	if at < s.length():
		_text(out, s.substr(at))
	return _tidy(out)


static func _text(out: Array, s: String) -> void:
	if s == "":
		return
	if not out.is_empty() and out[-1].t == "text":
		out[-1].s += s
	else:
		out.append({"t": "text", "s": s})


# Runs of spaces left where an icon or a mark was dropped become one; the ends are trimmed.
static func _tidy(pieces: Array) -> Array:
	var re := _rx("spaces", " {2,}")
	var first := true
	var last_text := -1
	var after_space := true          # at the start, or the text before ended with a space
	for i in pieces.size():
		var p: Dictionary = pieces[i]
		if p.t == "icon":
			after_space = false
			first = false
			continue
		if p.t != "text":
			continue
		var s: String = re.sub(String(p.s), " ", true)
		if first:
			s = s.lstrip(" \n\t")
		elif after_space and s.begins_with(" "):
			s = s.substr(1)
		if s != "":
			first = false
			after_space = s.ends_with(" ") or s.ends_with("\n")
			last_text = i
		p.s = s
	if last_text >= 0:
		pieces[last_text].s = String(pieces[last_text].s).rstrip(" \n\t")
	return pieces.filter(func(p): return p.t != "text" or p.s != "")


# "[ms]a[fs]b[ns]c[p]d" and "[m]a[f]b": the wanted form, else the first. Then the developers'
# short marks at the start ("[PH] ", "[DNT] ") go, as in Game.shown_text.
static func _pick_form(s: String, opts: Dictionary) -> String:
	if s.contains("["):
		var re := _rx("gram", "\\[(" + "|".join(GRAMMAR) + ")\\]")
		var ms := re.search_all(s)
		if not ms.is_empty():
			# the forms follow a lead in 599 strings ("(PH) [ms]święty[fs]święta.."): the lead stays
			var lead := s.substr(0, ms[0].get_start())
			var want := String(opts.get("form", ""))
			if want == "" and opts.has("female"):
				want = "f" if bool(opts.female) else "m"
			var pick := 0
			for i in ms.size():
				if ms[i].get_string(1) == want:
					pick = i
			var from := ms[pick].get_end()
			var to := ms[pick + 1].get_start() if pick + 1 < ms.size() else s.length()
			return lead + s.substr(from, to - from)
		return _rx("lead", "^(\\[[A-Za-z0-9]{1,4}\\] ?)+").sub(s, "")
	return s


# {if:cond}a{else}b{/if}, the innermost first. An unknown condition is false (ours).
static func _conditions(s: String, opts: Dictionary) -> String:
	if not s.contains("{if:"):
		return s
	var conds: Dictionary = opts.get("conds", {})
	var re := _rx("if", "(?s)\\{if:([^}]*)\\}((?:(?!\\{if:|\\{/if\\}).)*)\\{/if\\}")
	for guard in 64:
		var m := re.search(s)
		if m == null:
			break
		var parts := m.get_string(2).split("{else}")
		var on := bool(conds.get(m.get_string(1), Rules.flag("text.unknown_condition", false)))   # ours (rule text.unknown_condition)
		var body := parts[0] if on else (parts[1] if parts.size() > 1 else "")
		s = s.substr(0, m.get_start()) + body + s.substr(m.get_end())
	return s


static func _last_number(s: String):
	var ms := _rx("num", "\\d+(?:[.,]\\d+)?").search_all(s)
	if ms.is_empty():
		return null
	return float(ms[-1].get_string().replace(",", "."))


# The form of `count` forms for the number `n`. Three forms: the Polish rule (1; 2-4 but not
# 12-14; the rest). Two: one and many. No number known: the last form (ours).
static func _plural(n, count: int) -> int:
	if n == null:
		return count - 1
	var whole := is_equal_approx(float(n), roundf(float(n)))
	var i := int(absf(float(n)))
	if count <= 2:
		return 0 if (whole and i == 1) else count - 1
	if not whole:
		return 1                      # fractions take the genitive singular: "1,5 sekundy"
	if i == 1:
		return 0
	if i % 10 >= 2 and i % 10 <= 4 and not (i % 100 >= 12 and i % 100 <= 14):
		return 1
	return 2


# An expression of a [..|..|] value: numbers, the given values and + - * / ( ). Null when it
# names anything we have no value for (the powers' formulas are not evaluated here).
static func _value(expr: String, values: Dictionary):
	var e := expr
	for m in _rx("slot", "\\{([^{}]*)\\}").search_all(expr):
		var k := m.get_string(1)
		var v = values.get(k, values.get(k.to_lower(), null))
		if v == null:
			return null
		e = e.replace(m.get_string(), str(v))
	if _rx("arith", "^[0-9.+\\-*/() ]+$").search(e) == null:
		return null
	var x := Expression.new()
	if x.parse(_rx("int", "(?<![0-9.])(\\d+)(?![0-9.])").sub(e, "$1.0", true)) != OK:
		return null
	var r = x.execute([], null, false, true)
	if x.has_execute_failed() or not (r is float or r is int):
		return null
	return float(r)


## A value in one of the game's formats: a digit is the count of decimals, "%" and "x" are
## written after and before it, "+" gives a sign. HYPOTHESIS from the texts ("[8|0%|]" beside
## "odporności", "[x|1%x|]" for multipliers); with no digit: up to two decimals (ours).
static func format_value(v: float, format: String) -> String:
	var d := _rx("digit", "\\d").search(format)
	var txt := ""
	if d != null:
		txt = String.num(v, int(d.get_string()))
	else:
		txt = String.num(v, Rules.whole("text.decimals_most", 2))
	if txt.contains("."):
		txt = txt.rstrip("0").rstrip(".")
	txt = txt.replace(".", Rules.text("text.decimal_mark", ","))      # ours (rule text.decimal_mark): the decimal comma of the Polish texts
	if format.contains("+") and v >= 0:
		txt = "+" + txt
	if format.contains("x"):
		txt = "x" + txt
	if format.contains("%"):
		txt += "%"
	return txt


static func _argb(hex: String):
	var h := hex.strip_edges()
	if h.length() == 6:
		h = "ff" + h
	if h.length() != 8 or not h.is_valid_hex_number():
		return null
	var v := h.hex_to_int()
	return Color8((v >> 16) & 255, (v >> 8) & 255, v & 255, (v >> 24) & 255)


# ---- writing ----

## The text with no styling: for Label and Button texts, names and logs.
static func plain(text: String, opts := {}) -> String:
	var out := ""
	var o := opts.duplicate()
	o["no_icons"] = true
	for p in parse(text, o):
		if p.t == "text":
			out += String(p.s)
	return _rx("spaces", " {2,}").sub(out, " ", true).strip_edges()


## The text as BBCode for a RichTextLabel's `text` (icons are left out: use fill for them).
static func to_bbcode(text: String, opts := {}) -> String:
	var out := ""
	var open: Array = []             # the spans open now, innermost last
	var o := opts.duplicate()
	o["no_icons"] = true
	for p in parse(text, o):
		match String(p.t):
			"text":
				out += String(p.s).replace("[", "[lb]")
			"open":
				open.append(p)
				out += _bb_open(p)
			"close":
				# the game's {/c} closes the last colour whatever was opened inside it: the
				# spans above it are closed and opened again
				var k := open.size() - 1
				while k >= 0 and String(open[k].tag) != String(p.tag):
					k -= 1
				if k < 0:
					continue
				for j in range(open.size() - 1, k - 1, -1):
					out += _bb_close(open[j])
				open.remove_at(k)
				for j in range(k, open.size()):
					out += _bb_open(open[j])
	for j in range(open.size() - 1, -1, -1):
		out += _bb_close(open[j])
	return out


static func _bb_open(p: Dictionary) -> String:
	if String(p.tag) == "color":
		return "[color=#%s]" % (p.color as Color).to_html() if p.get("color") != null else ""
	return "[%s]" % p.tag


static func _bb_close(p: Dictionary) -> String:
	if String(p.tag) == "color":
		return "[/color]" if p.get("color") != null else ""
	return "[/%s]" % p.tag


## Writes the text into `l` with its colours, bold, italics, underline and icons. opts.icon is a
## Callable(name) -> Texture2D for {icon:..}; opts.icon_height the height of an icon of scale 1
## (the font's size times the font record's flIconHeightScalar).
static func fill(l: RichTextLabel, text: String, opts := {}) -> void:
	l.clear()
	var open: Array = []
	var icon: Callable = opts.get("icon", Callable())
	var icon_h := float(opts.get("icon_height", 0.0))
	for p in parse(text, opts):
		match String(p.t):
			"text":
				l.add_text(String(p.s))
			"icon":
				var tex: Texture2D = icon.call(String(p.name)) if icon.is_valid() else null
				if tex != null:
					var h := maxi(1, roundi(icon_h * float(p.scale))) if icon_h > 0 else tex.get_height()
					l.add_image(tex, 0, h, Color.WHITE, INLINE_ALIGNMENT_CENTER)
			"open":
				open.append(p)
				_push(l, p)
			"close":
				var k := open.size() - 1
				while k >= 0 and String(open[k].tag) != String(p.tag):
					k -= 1
				if k < 0:
					continue
				for j in range(open.size() - 1, k - 1, -1):
					_pop(l, open[j])
				open.remove_at(k)
				for j in range(k, open.size()):
					_push(l, open[j])
	for j in range(open.size() - 1, -1, -1):
		_pop(l, open[j])


static func _push(l: RichTextLabel, p: Dictionary) -> void:
	match String(p.tag):
		"color":
			if p.get("color") != null:
				l.push_color(p.color)
		"b":
			l.push_bold()
		"i":
			l.push_italics()
		"u":
			l.push_underline()


static func _pop(l: RichTextLabel, p: Dictionary) -> void:
	if String(p.tag) != "color" or p.get("color") != null:
		l.pop()


# ---- checks ----

## The tags a shown text still holds: {..}, [..|..] values, grammar and developer marks in
## brackets, |4 |5 forms. Words in brackets ("[muzyka cichnie]", a subtitle's caption) are text.
static func leftover_tags(text: String) -> Array:
	var out := []
	for m in _rx("left", "\\{[^{}\\n]*\\}|\\[[^\\[\\]\\n]*\\|[^\\[\\]\\n]*\\]|\\[(?:" + "|".join(GRAMMAR) + "|PH|ph|DNT)\\]|\\|[45]").search_all(text):
		out.append(m.get_string())
	return out


## Every text drawn under `root` (Label, Button, RichTextLabel, LineEdit's placeholder) that still
## holds tags: [{path, text, tags}]. For the checks of a screen: print it after the screen is up.
static func sweep(root: Node, visible_only := true) -> Array:
	var out := []
	if root == null:
		return out
	var todo: Array = [root]
	while not todo.is_empty():
		var n: Node = todo.pop_back()
		todo.append_array(n.get_children())
		var t := ""
		if n is Label or n is Button or n is RichTextLabel:
			t = String(n.get("text"))
		elif n is LineEdit:
			t = String((n as LineEdit).placeholder_text)
		if t == "" or (visible_only and n is CanvasItem and not (n as CanvasItem).is_visible_in_tree()):
			continue
		if n is RichTextLabel:
			t = (n as RichTextLabel).get_parsed_text()
		var tags := leftover_tags(t)
		if not tags.is_empty():
			out.append({"path": String(root.get_path_to(n)), "text": t, "tags": tags})
	return out
