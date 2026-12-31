# What a skill gives the hero who uses it: a shout's damage, a guard's armour, a barrier, a time in which nothing harms him,
# a healing; and what it gives while it is only on the bar ("Passive: ...").
# From the game:
#   PowerDefinition.arBuffs: tDuration, how long; bHasDamageShield with tDamageShield (eType, tHitpointScalar), a barrier;
#       ptScriptFormulas, the numbers;
#   the skill's description (Power_<name>, "desc"): "{shield:ICE_BARRIER}" and "{buffduration:SHOUT}" name those buffs (the name's
#       hash is their dwID), "increasing your damage dealt by [{SF_1}*100|1%x|] for [{SF_2}|1|] seconds" says what a number is for;
#   PowerKeywords (227393): what a word the descriptions use means: "Berserking grants 25% increased damage and 15% increased
#       Movement Speed", "Immune characters cannot be damaged and are Unstoppable".
# No field of the record names the attribute a buff changes (power_lines.gd), so the description says it. A sentence with a
# condition that is not one of ON is left out whole.
# HYPOTHESIS: eType 5 of a tDamageShield is a share of the whole life (its texts say "of your Maximum Life"); it begins when the
#   skill is used, a "Passive:" holds while the skill is on the bar and its level reached; a barrier or a state laid again takes
#   the greater amount and the longer time.
# NOT COUNTED: the allies' part; the place such a thing is bound to ("Bathe in the Light", "protects an area"): it goes with him; the
#   words Shadowform, Volatility, Demonform (Resolve, Ferocity, Fortify, Overpower: skill_stacks.gd). The texts of the tree's upgrades
#   are read too (power_lines.gd _adds), but not their sentences with a word of UPGRADE_WAITS.
extends RefCounted

const GameText = preload("res://viewer/game_text.gd")
const KEYWORDS := 227393

# A number's kind by the words beside it -> what stats.gd's sums call it; "move" and "regen" are asked for in combat.gd.
const KINDS := {"movement speed": "move", "damage reduction": "reduction", "armor": "armor", "block chance": "block", "dodge chance": "dodge",
	"maximum life": "life", "attack speed": "speed", "cast speed": "speed", "critical strike chance": "crit_chance", "all resistances": "resist",
	"resistance to all elements": "resist", "increased damage": "damage", "damage dealt": "damage", "damage": "damage"}
# A state's word -> [what it is here, its keyword]
const STATES := {"immune": ["immune", "IMMUNE"], "unstoppable": ["free", "UNSTOPPABLE"], "unhindered": ["unhindered", ""], "stealth": ["hidden", "STEALTH"],
	"concealment": ["", ""], "berserking": ["", "BERSERK"], "berserk": ["", "BERSERK"]}
const RESOURCE := "(mana|fury|spirit|energy|essence|vigor|faith|wrath|dominance)"
# What a sentence may wait for: the pattern of its beginning -> the event of combat.gd _tell
const ON := [["^if (?<me>[^<,]+) hits an enemy, ", "hit"], ["^striking enemies with (?<me>[^<]+?) (?=grants )", "hit"], ["^spending " + RESOURCE + " ", "spend"]]
const WAITS := "\\b(?:if|when|whenever|each time|every time|against|after|per active|for every|until|while(?! channeling| gaining))\\b"

# More of the kind in an upgrade's text, where more is said of the foes and of the blow (`own_name` given): such sentences are left out.
const UPGRADE_WAITS := "\\b(?:each|per affected|may execute|lucky hit|evading|\\d+(?:st|nd|rd|th) attack|every soul|these additional|killing|causes them|enemies from|hiding them)\\b|<\\d+> \\d+:|^\\d+:"
const UPGRADE_HITS := "\\b(?:on hit|hitting an enemy|the first time it hits an enemy)\\b"
# "Rend gains <n> increased Cast Speed.", "Hurricane's Critical Strike Chance is increased by <n>"
const ALWAYS := "^\\Q%s\\E(?:'s? (cast speed|attack speed|critical strike chance) is increased by <(\\d+)>| (?:now )?gains (?:an additional )?<(\\d+)> (?:increased |additional )?(cast speed|attack speed|critical strike chance))(?=\\s*\\.?$| and )"
const BLOWS_OWN := "\\b(?:deals?|dealing|takes?|for) <\\d+> increased damage|to other players"

static var _made := {}
static func _rx(p: String) -> RegEx:
	if not _made.has(p):
		_made[p] = RegEx.create_from_string(p)
	return _made[p]


## `raw`: the description without its upgrades (power_lines.gd bare), in English; `shown`: a number as written -> its formula
## (power_lines.gd _shown); `keywords`: the string list PowerKeywords. [{what, f (formula), times, percent, seconds (formula), ...}]:
##   what     damage, armor, reduction ...: a line for the sums; move, regen: shares of his speed, of a resource's regeneration
##            barrier: f a share of his life, or "shield" the dwID of the record's buff; heal: f a share of his life;
##            immune, free (no control takes hold), unhindered (no foe's body in his way), hidden, undying (his life does not go below 1): states
##            give: f of the resource "type" at once; with "every" (a formula, s) again and again while it lasts
##   passive  holds while it is on the bar; "on" hit, spend: begins then, up to "most" times over ("total": most is a sum)
##   fades    grows less until its time is over
##   held     lasts as long as its swing; "own": for this skill alone
static func read(raw: String, shown: Callable, keywords: Dictionary, types: Dictionary, own_name := "") -> Array:
	var out := []
	var numbers := []
	var s := _rx("\\{(?:/?[cub](?:_\\w+)?|c:\\w+|icon[^}]*)\\}").sub(raw, "", true)
	s = _rx("\\|4\\w+:(\\w+);").sub(s, "$1", true)
	var plain := ""
	var from := 0
	for m in _rx("\\[+[^\\]]*\\]+|\\{[^}]*\\}").search_all(s):
		plain += s.substr(from, m.get_start() - from) + "<%d>" % numbers.size()
		numbers.append(m.get_string())
		from = m.get_end()
	plain = (plain + s.substr(from)).replace("\r", "")
	var nth := 0
	var time := ""               # the last one said: "for its duration"
	for paragraph in plain.split("\n"):
		var p := paragraph.strip_edges().to_lower()
		var passive := p.begins_with("passive:")
		p = _rx("^(?:passive|active)\\s*:?\\s*:? ").sub(p, "")
		if _rx("^[a-z ]+:\\s*<\\d+>").search(p) != null:      # "Cooldown: 25 seconds": the record's own fields
			continue

		for q in _rx("(?<=[.!])(?<!max\\.)\\s+").sub(p, "\n", true).split("\n"):
			nth += 1
			var also := {"s": nth}
			if passive:
				also["passive"] = true
			for on in ON:
				var m := _rx(on[0]).search(q)
				if m != null:
					also["on"] = on[1]
					also["me"] = m.get_string("me") if m.names.has("me") else ""
					q = q.substr(m.get_end())
					break
			if own_name != "":
				if _rx(UPGRADE_WAITS).search(q) != null:
					continue
				if not also.has("on") and _rx(UPGRADE_HITS).search(q) != null:
					also["on"] = "hit"
					also["me"] = ""
				var always := _rx(ALWAYS % own_name.to_lower()).search(q)
				if always != null:       # the skill's own, without an end
					var written: String = numbers[int(always.get_string(2) + always.get_string(3))]
					out.append({"what": KINDS[always.get_string(1) + always.get_string(4)], "s": nth, "own": true, "passive": true, "seconds": "",
						"f": String(shown.call(written)), "percent": written.contains("%"), "times": written.contains("x")})
					continue
			if _rx(WAITS).search(q) != null:
				continue
			var of_blow := own_name != "" and _rx(BLOWS_OWN).search(q) != null
			if q.contains("while channeling"):
				also["held"] = true
			var said := []           # the times of the sentence: [where, formula]
			for m in _rx("\\b(?:for|over) (?:the next )?<(\\d+)> seconds?").search_all(q):
				said.append([m.get_start(), String(shown.call(numbers[int(m.get_string(1))]))])
			var time_at := func(at: int) -> String:      # the first after the word, else the last before it, else the paragraph's
				for t in said:
					if t[0] >= at:
						return t[1]
				return said[-1][1] if not said.is_empty() else time
			var put := func(one: Dictionary, at: int, n := -1) -> void:
				one.merge(also)
				one["seconds"] = time_at.call(at)
				if n >= 0:
					var written: String = numbers[n]
					one["f"] = String(shown.call(written))
					one["percent"] = written.contains("%")
					one["times"] = written.contains("x")
				out.append(one)
			for k in KINDS:
				if of_blow and KINDS[k] == "damage":
					continue
				for form in ["<(\\d+)> (?:increased |bonus )?(?:on |to )?%s\\b(?! dealt)", "\\b(?:increasing|increase|increases) (?:your |its )?%s by <(\\d+)>", "\\b(?:your|its) %s is increased by <(\\d+)>"]:
					for m in _rx(form % k).search_all(q):
						if KINDS[k] == "damage" and (k == "damage" and String(form).begins_with("<") or _rx("\\b(?:gain\\w*|grant\\w*|your)\\b").search(q) == null):
							continue      # "deals <n> increased damage to frozen enemies": a blow's own
						if k == "maximum life" and String(form).begins_with("<"):
							continue      # "healing you for <n> maximum life": a share of it
						var one := {"what": KINDS[k]}
						if m.get_string().contains("its ") or k == "cast speed":
							one["own"] = true
						if q.contains("which decays over"):
							one["fades"] = true
						if also.has("on"):
							var most := _rx("up to (?:a max(?:imum)? of )?<(\\d+)>( times)?").search(q)
							one["most"] = String(shown.call(numbers[int(most.get_string(1))])) if most != null else "1"
							one["total"] = most != null and most.get_string(2) == ""
						put.call(one, m.get_start(), int(m.get_string(1)))
			for m in _rx("\\b(?:increasing|increase) %s regeneration by <(\\d+)>" % RESOURCE).search_all(q):
				put.call({"what": "regen", "type": int(types.get(m.get_string(1), -1))}, m.get_start(), int(m.get_string(2)))
			for m in _rx("\\bgenerating <(\\d+)> %s" % RESOURCE).search_all(q):
				put.call({"what": "give", "type": int(types.get(m.get_string(2), -1))}, m.get_start(), int(m.get_string(1)))
			for m in _rx("\\bgain <(\\d+)> %s once every <(\\d+)> seconds?" % RESOURCE).search_all(q):
				put.call({"what": "give", "type": int(types.get(m.get_string(2), -1)), "every": String(shown.call(numbers[int(m.get_string(3))]))}, m.get_start(), int(m.get_string(1)))
			for m in _rx("\\bdodge all (?:direct )?attacks\\b").search_all(q):
				put.call({"what": "dodge", "f": "1", "percent": false, "times": false}, m.get_start())
			if q.contains("preventing your life from being reduced below"):
				put.call({"what": "undying"}, 0)
			if q.contains("barrier"):
				for n in numbers.size():
					var name := _rx("(?i)\\{shield:([^}]+)\\}").search(numbers[n])
					if name != null and q.contains("<%d>" % n):
						put.call({"what": "barrier", "shield": GameText.token_hash(name.get_string(1))}, q.find("<%d>" % n))
				for m in _rx("\\bbarrier for <(\\d+)> of your maximum life(?: \\(<\\d+>\\))?(?: every <(\\d+)> seconds?)?").search_all(q):
					var one := {"what": "barrier"}
					if m.get_string(2) != "":
						one["every"] = String(shown.call(numbers[int(m.get_string(2))]))
					put.call(one, m.get_end(), int(m.get_string(1)))
			for m in _rx("\\bheal(?:ing|s)? (?:you |yourself )?(?:and your allies )?for <(\\d+)> (?:of your )?maximum life(?: \\(<\\d+>\\))?( per second| over the duration)?").search_all(q):
				var one := {"what": "heal"}
				if m.get_string(2) == " per second":
					one["every"] = "1"
				elif m.get_string(2) != "":
					one["spread"] = true
				put.call(one, m.get_start(), int(m.get_string(1)))
			for w in STATES:
				var m := _rx("\\b%s\\b" % w).search(q)
				if m == null or _rx("\\b(?:becom\\w+|gain\\w*|makes you|making you|grants?)\\b").search(q) == null:
					continue
				var when: String = time_at.call(m.get_start())
				if when == "" or STATES[w][0] + STATES[w][1] == "":      # without a time it is another's: "command your wolves ..."
					continue
				if STATES[w][0] != "":
					put.call({"what": STATES[w][0]}, m.get_start())
				elif keywords.has("POWER_KEYWORD_" + STATES[w][1]):
					var meant := _rx("(\\d+)%").sub(String(keywords["POWER_KEYWORD_" + STATES[w][1]]), "[$1|%|]", true)
					for l in read(meant.get_slice(".", 0) + ".", shown, {}, types):
						l.merge(also, true)
						l["seconds"] = when
						l["word"] = w
						out.append(l)
			if not said.is_empty():
				time = said[-1][1]
	return out
