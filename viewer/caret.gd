extends RefCounted
# How the caret of an edit box blinks: UIEditBoxStyle.snoTextCursorAnim -> Animation2DDefinition (group 7).
#   ptFrames[] {hImage, rgbaColor}   EditBoxCursor (777) has two: white, and white with no alpha
#   tFrameAnim.tFrameRateRange[0]    frames a second: 2.4 there, 2.5 in EditBox2Cursor (776)
# HYPOTHESIS: ePlaybackMode 2 is round and round.

const EDIT_BOX := 777      # named by FrontEnd_CharacterCreate_Overlay, StashShared, StackSplit and fourteen more


## A frame's seconds; 0 when the record tells none.
static func frame_seconds(storage, anim := EDIT_BOX) -> float:
	var r = JSON.parse_string(storage.record_json(anim)) if storage != null else null
	var rate := float(((r.get("tFrameAnim", {}) as Dictionary).get("tFrameRateRange", [0.0]) as Array)[0]) if r is Dictionary else 0.0
	return 1.0 / rate if rate > 0.0 else 0.0


static func blink(edit: LineEdit, storage, anim := EDIT_BOX) -> void:
	var s := frame_seconds(storage, anim)
	edit.caret_blink = s > 0.0
	if s > 0.0:
		edit.caret_blink_interval = s
