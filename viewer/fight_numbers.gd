extends Control
# The numbers over those the hero strikes, and the words of what befalls them and him.
#
# From the records:
#   GlobalData.nFloatingDamageNumberFontSize      a number's size (40), times a scale between flFloatingDamageTextScaleMin, ...Average and
#     ...Max (all three 0.5 now). HYPOTHESIS: the scale goes by the blow's part of the foe's whole life, which is set against
#     flFloatingDamageAmountMin, ...Average, ...Max (0.01, 0.4, 1.5)
#   flFloatingDamageTextBossBonusScale            what is added to a boss's scale (0 now)
#   flFloatingDamageTextEliteOffset               HYPOTHESIS: metres a champion's or an elite's numbers stand higher (0.25)
#   nFloatingTextFontSize * flFloatingTextScale * flFloatingNonDamageTextScale     a word's size; HYPOTHESIS that the three go together
#   Callouts (string list 4107)                   the words: a state laid (Stun, Root, ...), a dodge, a block, a blow that does nothing
#   GlobalUIData.arFontColorsExt                  the colours' values, by the tokens of game_text.gd
#   the texts of the options (GameOptions, CombatText_*)   which kinds are told apart: plain, critical, overpowering, both, the vulnerable,
#     the hero's guarding, the states that hold; each is a rule here (fight_numbers.show_*)
#   Game_FloatingText (314790)                    only a full-screen root with a hook of the program's (eDrawHook 3): no font, no colour, no motion
# The program draws them, so the records have no colour of each kind, no time and no way they go: OURS, fight_numbers.* in rules_default.json.
# The font is the interface's own (SansSerif, 1300), as no record names one: HYPOTHESIS.

const Ranks = preload("res://viewer/ranks.gd")
const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const GameText = preload("res://viewer/game_text.gd")
const HeroNumbers = preload("res://viewer/hero_numbers.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const States = preload("res://viewer/states.gd")
const Stats = preload("res://viewer/stats.gd")
const CALLOUTS := 4107
const FONT := 1300
# the kinds of states (states.gd) -> their words; a chill and a knock down have none there
const WORDS := {0: "Snare", 1: "Root", 2: "Stun", 4: "Taunt", 5: "Weakened", 7: "Disabled", 10: "Frozen", 13: "Fear", 100: "Vulnerable"}

var hud = null
var shown := []           # {text, kind, at (scene space), px, age, lasts, side}
var _fight = null
var _words := {}
var _hero := {"rank": 0}
var _colors := {}
var _font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(dt: float) -> void:
	_tie()
	if shown.is_empty():
		return
	for one in shown:
		one.age += dt
	shown = shown.filter(func(one): return one.age < one.lasts)
	queue_redraw()


# The fight's events; the fight is another in each world.
func _tie() -> void:
	var fight = hud.view.get("combat") if hud != null and hud.get("view") != null else null
	if fight == null or is_same(fight, _fight):
		return
	_fight = fight
	shown.clear()
	queue_redraw()
	fight.dealt.connect(_dealt)
	fight.told.connect(_told)


func _storage():
	return _fight.storage if _fight != null else Game.storage


func _dealt(a: Dictionary, amount: float, how: Dictionary) -> void:
	if how.get("hired", false):      # what a mercenary deals is not the hero's
		return
	if amount <= 0.0:
		_word(a, "Absorb" if not (a.get("boons", {}) as Dictionary).get("shield", {}).is_empty() else "Immune", "guard")
		return
	var kind := "over_crit" if how.get("over", false) and how.get("crit", false) else "over" if how.get("over", false) else "crit" if how.get("crit", false) else "plain"
	if not Rules.flag("fight_numbers.show_" + kind, true):
		return
	_put(a, HeroNumbers.written(maxf(1.0, amount), 0, false, true), kind, number_px(amount / maxf(1.0, float(a.get("life_max", 1.0))), _rank(a)))


# His rank (ranks.gd).
func _rank(a: Dictionary) -> int:
	return int(a.get("rank", _fight.monster(int(a.get("actor", -1))).get("rarity", 0) if a.has("fight") and not Game.busy else 0))


func _told(event: String, use: Dictionary, a: Dictionary) -> void:
	match event:
		"control":
			_word(a, String(WORDS.get(int(use.get("cc", -1)), "")), "state")
		"vulnerable":
			_word(a, "Vulnerable", "vulnerable")
		"dodge", "block":
			if _fight.hero is Node3D:
				_hero.node = _fight.hero
				_word(_hero, "Dodged" if event == "dodge" else "Block", "guard")


## The size of a number in the interface's pixels (1200 of them in the screen's height), for a blow that takes `part` of the foe's whole life.
func number_px(part: float, rank := 0) -> float:
	var st = _storage()
	var least := Globals.num(st, "flFloatingDamageAmountMin", 0.01)
	var mid := Globals.num(st, "flFloatingDamageAmountAverage", 0.4)
	var most := Globals.num(st, "flFloatingDamageAmountMax", 1.5)
	var k := lerpf(Globals.num(st, "flFloatingDamageTextScaleMin", 0.5), Globals.num(st, "flFloatingDamageTextScaleAverage", 0.5), clampf(inverse_lerp(least, mid, part), 0.0, 1.0)) if part < mid \
		else lerpf(Globals.num(st, "flFloatingDamageTextScaleAverage", 0.5), Globals.num(st, "flFloatingDamageTextScaleMax", 0.5), clampf(inverse_lerp(mid, most, part), 0.0, 1.0))
	return Globals.num(st, "nFloatingDamageNumberFontSize", 40.0) * (k + (Globals.num(st, "flFloatingDamageTextBossBonusScale", 0.0) if rank == Stats.RANK_BOSS else 0.0))


func word_px() -> float:
	var st = _storage()
	return Globals.num(st, "nFloatingTextFontSize", 20.0) * Globals.num(st, "flFloatingTextScale", 1.0) * Globals.num(st, "flFloatingNonDamageTextScale", 1.0)


# A word of the list over someone; the same word is not put again while it stands over him.
func _word(a: Dictionary, key: String, kind: String) -> void:
	if key == "" or not Rules.flag("fight_numbers.show_" + kind, true):
		return
	if _words.is_empty() and _storage() != null and not Game.busy:
		_words = _storage().texts(CALLOUTS)
	var text := String(_words.get(key, ""))
	if text == "" or not is_instance_valid(a.get("node")):
		return
	var who: int = a.node.get_instance_id()
	if shown.any(func(one): return one.who == who and one.text == text):
		return
	_put(a, text, kind, word_px())


func _put(a: Dictionary, text: String, kind: String, px: float) -> void:
	if not is_instance_valid(a.get("node")) or not is_visible_in_tree():
		return
	var up := top_of(a) + (Globals.num(_storage(), "flFloatingDamageTextEliteOffset", 0.25) if Ranks.is_elite(_rank(a)) else 0.0)
	var most := Rules.whole("fight_numbers.most", 60)
	while shown.size() >= most:
		shown.pop_front()
	shown.append({"text": text, "kind": kind, "at": (a.node as Node3D).position + Vector3(0, 0, up), "px": px, "age": 0.0, "lasts": maxf(0.1, Rules.num("fight_numbers.seconds", 1.0)),
		"side": randf_range(-1.0, 1.0), "who": a.node.get_instance_id()})
	queue_redraw()


## How high over his feet the numbers begin: the top of his meshes, kept on him.
static func top_of(a: Dictionary) -> float:
	if a.has("top"):
		return a.top
	var node := a.node as Node3D
	var high := 0.0
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.is_inside_tree() and mi.mesh != null:
			high = maxf(high, ((node.global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()).end.z)
	high *= node.transform.basis.get_scale().z
	a["top"] = clampf(high, 1.0, Rules.num("fight_numbers.top_most", 4.0))
	return a.top


func color_of(kind: String) -> Color:
	if _colors.is_empty() and _storage() != null and not Game.busy:
		_colors = GameText.font_colors(_storage())
	var token := Rules.text("fight_numbers.color_" + kind, {"crit": "c_yellow", "over": "c_blue", "over_crit": "c_legendary"}.get(kind, "c_white"))
	return _colors.get(GameText.token_hash(token, false), Color.WHITE)


func _draw() -> void:
	if shown.is_empty() or hud == null or hud.get("view") == null:
		return
	if _font == null:
		_font = hud.tracker.font(FONT) if hud.get("tracker") is UiDialog and not Game.busy else null
	var font: Font = _font if _font != null else get_theme_default_font()
	var k := size.y / UiDialog.DESIGN.y
	var rise := Rules.num("fight_numbers.rise", 90.0) * k
	var aside := Rules.num("fight_numbers.aside", 40.0) * k
	var fades := clampf(Rules.num("fight_numbers.fades_from", 0.6), 0.0, 0.99)
	for one in shown:
		var s = hud._to_screen(one.at)
		if s == null:
			continue
		var t: float = one.age / one.lasts
		var gone := 1.0 - (1.0 - t) * (1.0 - t)      # quick at first, then slower
		var px := maxi(8, int(one.px * k))
		var at: Vector2 = s + Vector2(one.side * aside * gone - font.get_string_size(one.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * 0.5, -rise * gone)
		var c := color_of(one.kind)
		c.a *= 1.0 - smoothstep(fades, 1.0, t)
		draw_string_outline(font, at, one.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, maxi(2, px / 6), Color(0, 0, 0, 0.85 * c.a))
		draw_string(font, at, one.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)
