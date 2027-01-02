extends RefCounted
# The single numbers and the lists of GlobalData (group 21, "globals" 1360, ptContent[0]) the play asks for, kept once: the
# record is half a megabyte of text, and stats.gd reads it anyway (take() from there). See docs/17_globals.md for which
# fields are used, where, and which are not and why.

const GLOBALS := 1360
const PORTALS := 359510
# the lists and blocks kept beside the plain numbers
const LISTS := ["arCurrencyCaps", "flShapeshiftFormScaleBonus"]
const Reading = preload("res://viewer/reading.gd")

static var _portals := {}
static var _nums := {}
static var _lists := {}


## Given GlobalData as read.
static func take(of: Dictionary) -> void:
	var nums := {}
	for k in of:
		var v = of[k]
		if v is float or v is int or v is bool:
			nums[k] = float(v)
	for k in LISTS:
		if of.get(k) is Array:
			_lists[k] = of[k]
	_nums = nums


## A number of GlobalData; `otherwise` when the record does not have it or may not be read now.
static func num(st, field: String, otherwise := 0.0) -> float:
	_have(st)
	return float(_nums.get(field, otherwise))


static func list(st, field: String) -> Array:
	_have(st)
	return _lists.get(field, [])


## How long at least a loading screen stands: GlobalPortalData.<info>.flLoopMinDuration (tInitialLoadingInfo: into the game).
static func loop_seconds(st, info: String, otherwise: float) -> float:
	if _portals.is_empty() and st != null and st.has_method("record_json") and Reading.may():
		var rec = JSON.parse_string(st.record_json(PORTALS))
		var c = rec.get("ptContent") if rec is Dictionary else null
		if c is Array and not (c as Array).is_empty() and c[0] is Dictionary:
			_portals = c[0]
	var of = _portals.get(info)
	return float((of as Dictionary).get("flLoopMinDuration", otherwise)) if of is Dictionary else otherwise


static func _have(st) -> void:
	if not _nums.is_empty() or st == null or not st.has_method("record_json") or not Reading.may():
		return
	var rec = JSON.parse_string(st.record_json(GLOBALS))
	var c = rec.get("ptContent") if rec is Dictionary else null
	if c is Array and not (c as Array).is_empty() and c[0] is Dictionary:
		take(c[0])
