# What the hero says when he cannot do what he is asked to: "not enough fury", "I can't use that yet".
#
# From the game's records: each hero has a conversation for each reason (group 12, HRO_<class><sex>_<reason>, HRO_BarbM_NotEnoughResource
# 265074), 23 reasons for 16 heroes. Its root holds several versions, each with a dwWeight and one line set of the hero's own; one is
# drawn by the weights and said by its voice (voice_lines.gd). HYPOTHESIS: which of our reasons is which of the game's
# (REASONS), told by the names alone; that a version is drawn by its weight.
# The pause between two: GlobalData.flPlayerErrorCooldownTime, 10 s (HYPOTHESIS: that it is of these words). OURS: that he
#   keeps silent while somebody talks.
extends Node
const Rules = preload("res://viewer/rules.gd")
const Globals = preload("res://viewer/globals.gd")
const VoiceLines = preload("res://viewer/voice_lines.gd")
const TALKS := 12

# hero.gd skill_block's answers, and what other scripts give -> the game's reasons, the first that the hero has
const REASONS := {
	"resource": ["NotEnoughResource"],
	"second": ["NotEResourceSecond", "NotEResource2nd", "NotEnoughResource"],
	"cooldown": ["InCooldown"],
	"charges": ["NotEnoughCharges", "InCooldown"],
	"weapon": ["ItemRequirements"],
	"target": ["InvalidTarget"],
	"potion": ["OutOfPotions"],
	"money": ["InsufficientFunds"],
	"locked": ["ObjectLocked"],
	"class": ["ItemClass"],
	"level": ["ItemLevel"],
	"room": ["CantPickup"],
}

var storage = null
var run_async := Callable()          # Game.run
var busy := Callable()               # whether somebody else is speaking
var rng := RandomNumberGenerator.new()
var _voice = null
var _of := {}                        # reason of the game -> its conversation, for the hero `_hero`
var _hero := ""
var _versions := {}                  # conversation -> [[weight, node], ...]
var _last := -INF


# The hero's conversations by reason, out of the group's names. `tag`: the beginning of his class's name.
static func of_hero(names: Array, tag: String, female: bool) -> Dictionary:
	var out := {}
	if tag == "":
		return out
	for e in names:
		var parts := String(e.name).split("_")
		if parts.size() == 3 and parts[0] == "HRO" and parts[1].ends_with("F" if female else "M") and (parts[1].left(-1).begins_with(tag) or tag.begins_with(parts[1].left(-1))):
			out[parts[2]] = int(e.id)
	return out


# A conversation's versions: [[weight, the line set's node], ...].
static func versions(record) -> Array:
	var out := []
	var walk := func(self_call: Callable, nodes, weight: float) -> void:
		for n in nodes if nodes is Array else []:
			if not (n is Dictionary):
				continue
			var w := float(n.get("dwWeight", 0.0))
			w = w if w > 0.0 else weight
			var below: Array = n.get("arChildNodes", []) if n.get("arChildNodes") is Array else []
			if below.any(func(c): return c is Dictionary and String(c.get("__type", "")) == "ConversationLineNode"):
				out.append([w, int(n.get("dwNodeID", -1))])
			else:
				self_call.call(self_call, below, w)
	walk.call(walk, record.get("arRootNodes", []) if record is Dictionary else [], 1.0)
	return out


static func draw(from: Array, at: float) -> int:
	var all := 0.0
	for v in from:
		all += float(v[0])
	at *= all
	for v in from:
		at -= float(v[0])
		if at < 0.0:
			return int(v[1])
	return int(from[-1][1]) if not from.is_empty() else -1


func say(why: String, tag: String, female: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if storage == null or not REASONS.has(why) or not Rules.flag("sound.refusals", true) or now - _last < Globals.num(storage, "flPlayerErrorCooldownTime", 10.0):
		return
	if _voice != null and _voice.speaking() or busy.is_valid() and busy.call():
		return
	var hero := tag + ("F" if female else "M")
	var known := _of if hero == _hero else {}
	var had := _versions
	var st = storage
	var work := func():
		var of: Dictionary = known if not known.is_empty() else of_hero(st.toc_entries(TALKS), tag, female)
		for r in REASONS[why]:
			if of.has(r):
				var conv := int(of[r])
				return [of, conv, had[conv] if had.has(conv) else versions(JSON.parse_string(st.record_json(conv)))]
		return [of, -1, []]
	var done := func(got):
		_hero = hero
		_of = got[0]
		if int(got[1]) <= 0:
			return
		_versions[int(got[1])] = got[2]
		var node := draw(got[2], rng.randf())
		if node < 0:
			return
		if _voice == null:
			_voice = VoiceLines.new()
			add_child(_voice)
		_voice.storage = storage
		_voice.run_async = run_async
		_voice.say(int(got[1]), node)
	if run_async.is_valid():
		if run_async.call(work, done):      # (the worker is busy: he keeps silent, the moment is over by then)
			_last = now
		return
	_last = now
	done.call(work.call())
