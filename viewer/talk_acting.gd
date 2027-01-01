extends RefCounted
# What a conversation's record says of how its people behave while they talk (docs/11_conversations.md CV8). Decisions
# only: quest_runner.gd plays them.
#
# Counted over the 23 161 line sets of all 8 443 conversations: 497 name an animation, 113 whom the speaker turns to, 319
# whom they look at, 17 a listener's reaction. The rest leave it to the game, by flags that stand at 1 in nearly all:
#   unk_ecabee0  0 in 861 sets, some 380 of them with an animation of their own (of 497). HYPOTHESIS: the speaker plays their
#                Talk clip by itself; 0 without a named animation: the speaker plays none.
#   unk_b882e13  0 in 579 sets (a monk talking to himself); unk_f95422b, a list of speakers, is filled only where the flag
#                is 1, with those who had better keep still (a cat, one tied up, the hero listening unseen). HYPOTHESIS:
#                those who take part turn by themselves, but for the listed.
#   unk_748463e, unk_aae0113  the same pair again. HYPOTHESIS: for the look (talk_look.gd).
# ConversationLineNode.eSpeakerTarget: 8 is on 6 290 lines, one of them the hero's: the hero is spoken to. Where one other
# has lines too, 1 is on 173 of the lines said to Lorath and 3 on 3 of them; 3 on 104 and 1 on none of those to Lilith.
# HYPOTHESIS: 1 a man, 3 a woman; 0 (most) tells nothing.

const PLAYER := {"sno": 47844, "name": "Player"}
const TO_MAN := 1
const TO_WOMAN := 3
const TO_HERO := 8


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1


## The line sets in the order they stand in the record: [{"node", "speaker": {sno, name}, "lset"}].
static func cast(c) -> Array:
	var out := []
	if c is Dictionary:
		_walk(c.get("arRootNodes"), out)
	return out


static func _walk(nodes, out: Array) -> void:
	for n in (nodes if nodes is Array else []):
		if not (n is Dictionary):
			continue
		if String(n.get("__type", "")) == "ConversationLineSetNode" and _sno(n.get("snoSpeaker")) > 0:
			out.append({"node": int(n.get("dwNodeID", -1)), "speaker": n.snoSpeaker, "lset": n})
		else:
			_walk(n.get("arChildNodes"), out)


## Whether the speaker of the set moves as one who talks.
static func plays(lset: Dictionary) -> bool:
	var ref = lset.get("snonameAnim")
	return int(lset.get("unk_ecabee0", 1)) != 0 or ref is Dictionary and String(ref.get("name", "")) != ""


## Whether `speaker` turns by himself during the set.
static func turns(lset: Dictionary, speaker: int) -> bool:
	if int(lset.get("unk_b882e13", 1)) == 0:
		return false
	var still = lset.get("unk_f95422b")
	return not (still is Array and (still as Array).any(func(e): return _sno(e) == speaker))


## Whether `speaker` looks at the other by himself during the set.
static func looks(lset: Dictionary, speaker: int) -> bool:
	if int(lset.get("unk_748463e", 1)) == 0:
		return false
	var still = lset.get("unk_aae0113")
	return not (still is Array and (still as Array).any(func(e): return _sno(e) == speaker))


## Whom the set is said to, {sno, name}; {} when that is not known. `female`: speaker sno -> 1 a woman, 0 a man, -1 not
## known. OURS where the target tells nothing: the other who spoke last before the set, else the first other after it; one
## who has all the lines of a panel talk speaks to the hero.
static func whom(order: Array, lset: Dictionary, panel: bool, female := Callable()) -> Dictionary:
	var me := _sno(lset.get("snoSpeaker"))
	var target := -1
	for l in (lset.get("arChildNodes") if lset.get("arChildNodes") is Array else []):
		if l is Dictionary and l.has("eSpeakerTarget"):
			target = int(l.eSpeakerTarget)
			break
	if target == TO_HERO and me != int(PLAYER.sno):
		return PLAYER
	var at := 0
	for i in order.size():
		if int(order[i].node) == int(lset.get("dwNodeID", -1)):
			at = i
	var others := []
	for i in range(at - 1, -1, -1) + range(at + 1, order.size()):
		var who: Dictionary = order[i].speaker
		if _sno(who) != me and not others.any(func(o): return _sno(o) == _sno(who)):
			others.append(who)
	if target in [TO_MAN, TO_WOMAN]:
		var people := others.filter(func(o): return _sno(o) != int(PLAYER.sno))
		if people.size() > 1 and female.is_valid():
			for o in people:
				if int(female.call(_sno(o))) == (1 if target == TO_WOMAN else 0):
					return o
		if not people.is_empty():
			return people[0]
	if not others.is_empty():
		return others[0]
	return PLAYER if panel and me != int(PLAYER.sno) else {}
