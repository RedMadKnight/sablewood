extends RefCounted
## The two bars under an event's objective (docs/11_quests.md QD9).
##   QuestPhase.dwForegroundProgressBarSourceCallbackUID (43 phases), dwBackgroundProgressBarSourceCallbackUID (49): the callback each shows; 0 or -1: none
##   QuestPhase.flProgressBarFlashThreshold (84: 0.9)   HYPOTHESIS: the share from which the first one blinks
##   QuestCallback: nNeeded, and of a wait (eEventType 14 after, 66 before the end) flTime
## The dialog 271765 has objectiveProgressBarStack for them: objectiveProgressBar (14 high) and objectiveProgressBar2 (8 high), each with a picture of its
## full part. HYPOTHESIS: the foreground's is the first, the background's the second.
## Not read: eProgressBarSource (1 on 79 of 31,595 callbacks), flProgressMin -1 of the first bar. OURS: both are filled from the left, from nothing.

const Rules = preload("res://viewer/rules.gd")
const BARS := [["objectiveProgressBar", "objectiveProgressForeground"], ["objectiveProgressBar2", "objectiveProgress2Foreground"]]
const NONE := -1.0
const BLINK := 2.0      # a second, OURS


static func _named(v) -> int:
	var u := int(v) if v != null else 0
	return u if u > 0 and u < 0xFFFFFFFF else -1


## How far callback `cb` is, 0 to 1. `had`: the events it counted; `passed`: s the phase lasts; `lasts`: s of its countdown.
static func share(cb: Dictionary, had: int, passed: float, lasts: float) -> float:
	var mm: Dictionary = cb.get("tScriptMessageMap", {}) if cb.get("tScriptMessageMap") is Dictionary else {}
	var type := int(mm.get("eEventType", -1))
	if type in [14, 66] and had <= 0:
		for f in mm.get("arEventFilters", []):
			for pf in f.get("pMessageFilter", []):
				if pf is Dictionary and float(pf.get("flTime", 0.0)) > 0.0:
					return clampf(passed / (float(pf.flTime) if type == 14 else maxf(lasts - float(pf.flTime), 0.1)), 0.0, 1.0)
	return clampf(float(had) / maxf(float(cb.get("nNeeded", 1)), 1.0), 0.0, 1.0)


## {first, second, blink} of phase `phase`, shares or NONE; {} where it names none that stands among its callbacks.
static func of(phase: Dictionary, counts: Dictionary, passed: float, lasts: float) -> Dictionary:
	var want := [_named(phase.get("dwForegroundProgressBarSourceCallbackUID")), _named(phase.get("dwBackgroundProgressBarSourceCallbackUID"))]
	if want == [-1, -1]:
		return {}
	var got := [NONE, NONE]
	for cs in phase.get("arCallbackSets", []):
		for cb in cs.get("arCallbacks", []):
			for i in 2:
				if want[i] > 0 and int(cb.get("dwUID", -1)) == want[i]:
					got[i] = share(cb, int(counts.get(want[i], 0)), passed, lasts)
	if got == [NONE, NONE]:
		return {}
	var at := float(phase.get("flProgressBarFlashThreshold", 0.0))
	return {"first": got[0], "second": got[1], "blink": at > 0.0 and got[0] >= at and got[0] < 1.0}


## The same of the quest that is played (quest_runner.gd).
static func now(runner) -> Dictionary:
	if runner == null or not is_instance_valid(runner) or not ("phases" in runner) or int(runner.current) < 0 or not Rules.flag("hud.quest_bars", true):
		return {}
	var phase = runner.phases.get(runner.current)
	return of(phase, runner.counts, runner._phase_time, runner.countdown()) if phase is Dictionary else {}


## Shows them in the objective's entry `o`; true when the entry's height is another than before.
static func show(o: Node, bars: Dictionary) -> bool:
	var stack = o.find_child("objectiveProgressBarStack", true, false)
	if not (stack is Control):
		return false
	var turned := false
	var any := false
	for i in 2:
		var bar = stack.find_child(BARS[i][0], true, false)
		var full = bar.find_child(BARS[i][1], true, false) if bar is Control else null
		if not (full is Control):
			continue
		var part := float(bars.get(["first", "second"][i], NONE))
		turned = turned or bar.visible != (part >= 0.0)
		bar.visible = part >= 0.0
		any = any or bar.visible
		if not bar.visible:
			continue
		full.visible = true
		_fill(full, part)
		bar.modulate.a = 0.6 + 0.4 * cos(Time.get_ticks_msec() / 1000.0 * TAU * BLINK) if i == 0 and bool(bars.get("blink", false)) else 1.0
	stack.visible = any
	return turned


# The full part's picture, cut at `part` of its width.
static func _fill(full: Control, part: float) -> void:
	var clip: Control = full.get_node_or_null("part")
	if clip == null:
		clip = Control.new()
		clip.name = "part"
		clip.set_meta("ui_piece", true)
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in full.get_children():
			if c is TextureRect:
				var tr := TextureRect.new()
				tr.texture = c.texture
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tr.modulate = c.modulate
				clip.add_child(tr)
				c.visible = false
		full.add_child(clip)
	clip.size = Vector2(full.size.x * clampf(part, 0.0, 1.0), full.size.y)
	for c in clip.get_children():
		(c as Control).size = full.size
