# Headless check of the list of picture sheets read ahead (ui_dialog.gd aged_list): a sheet no
# window asked for in `runs` runs in a row leaves the list, one asked for again starts anew, a
# late sheet asked for before the loading picture left becomes early, an early one stays early.
# Six "runs" on a made-up list, each through JSON as the file is. No game files are read.
#   godot --headless --path . --script res://viewer/checks/check_sheet_list.gd
extends SceneTree

var UiDialog = null   # loaded in _run: ui_dialog.gd names Game, which stands only after _init

var bad := 0
var good := 0


func ok(c: bool, what: String) -> void:
	if c:
		good += 1
	else:
		bad += 1
	print("  %s %s" % ["ok  " if c else "FAIL", what])


func _init() -> void:
	_run.call_deferred()


# One run: the list aged, then written and read as the file is.
func _next(kept: Dictionary, used: Array, early: Array, runs: int, age_late := true) -> Dictionary:
	var u := {}
	for x in used:
		u[int(x)] = true
	var e := {}
	for x in early:
		e[int(x)] = true
	var got: Dictionary = UiDialog.aged_list(kept, u, e, runs, age_late)
	var back = JSON.parse_string(JSON.stringify({"sheets": got.sheets, "late": got.late}))
	back["left"] = got.left
	back["fresh"] = got.fresh
	return back


func _has(d: Dictionary, part: String, sheet: int) -> bool:
	return (d[part] as Dictionary).has(str(sheet))


func _run() -> void:
	UiDialog = load("res://viewer/ui_dialog.gd")
	const RUNS := 5
	# 1: early every run. 2: early once, never again. 3: late every run. 4: late once, never
	# again. 5: late, then asked before the picture left in run 3. 6: early, skipped four runs,
	# asked again in run 6 (after the picture left: stays early). 7: first seen in run 4, late.
	var k := _next({}, [1, 2, 3, 4, 5, 6], [1, 2, 6], RUNS)                # run 1
	ok(_has(k, "sheets", 1) and _has(k, "sheets", 2) and _has(k, "sheets", 6), "run 1: sheets asked before the picture left are early")
	ok(_has(k, "late", 3) and _has(k, "late", 4) and _has(k, "late", 5), "run 1: the others are late")
	ok(int(k.fresh) == 6 and int(k.left) == 0, "run 1: six new, none left")
	k = _next(k, [1, 3, 5], [1], RUNS)                                     # run 2
	ok(int(k.sheets["2"]) == 1 and int(k.late["4"]) == 1 and int(k.sheets["6"]) == 1, "run 2: a sheet not asked for is a run older")
	ok(int(k.sheets["1"]) == 0 and int(k.late["3"]) == 0, "run 2: a sheet asked for is at 0")
	k = _next(k, [1, 3, 5], [1, 5], RUNS)                                  # run 3
	ok(_has(k, "sheets", 5) and not _has(k, "late", 5), "run 3: a late sheet asked before the picture left becomes early")
	k = _next(k, [1, 3, 5, 7], [1], RUNS)                                  # run 4
	ok(_has(k, "sheets", 5), "run 4: once early, asked later in the run, it stays early")
	ok(_has(k, "late", 7) and int(k.fresh) == 1, "run 4: a new sheet asked late is late")
	ok(int(k.sheets["2"]) == 3 and int(k.late["4"]) == 3, "run 4: three runs unasked")
	k = _next(k, [1, 3, 5, 7], [1], RUNS)                                  # run 5
	ok(_has(k, "sheets", 2) and _has(k, "late", 4) and int(k.sheets["2"]) == 4 and int(k.left) == 0, "run 5: four runs unasked, still listed")
	k = _next(k, [1, 3, 5, 7, 6], [1], RUNS)                               # run 6
	ok(not _has(k, "sheets", 2) and not _has(k, "late", 4) and int(k.left) == 2, "run 6: five runs unasked, both leave")
	ok(_has(k, "sheets", 6) and int(k.sheets["6"]) == 0, "run 6: a sheet asked again in time starts anew, and stays early")
	ok(_has(k, "sheets", 1) and _has(k, "late", 3) and _has(k, "sheets", 5) and _has(k, "late", 7), "run 6: the sheets asked every run are all there")
	ok((k.sheets as Dictionary).size() == 3 and (k.late as Dictionary).size() == 2, "run 6: three early and two late in all")
	# short runs (the game closed soon after the world stood): the late sheets not asked for do
	# not age, the early ones do. 10 early, 11 late; six short runs with neither asked for.
	var s := _next({}, [10, 11], [10], RUNS)
	for i in 4:
		s = _next(s, [], [], RUNS, false)
	ok(_has(s, "late", 11) and int(s.late["11"]) == 0, "four short runs: a late sheet is no older")
	ok(_has(s, "sheets", 10) and int(s.sheets["10"]) == 4, "four short runs: an early sheet is four runs older")
	s = _next(s, [], [], RUNS, false)
	ok(not _has(s, "sheets", 10) and _has(s, "late", 11) and int(s.left) == 1, "a fifth short run: the early sheet leaves, the late one stays")
	s = _next(s, [], [], RUNS, true)
	ok(int(s.late["11"]) == 1, "a long run without it: the late sheet is a run older")
	s = _next(s, [11], [], RUNS, false)
	ok(int(s.late["11"]) == 0, "asked for in a short run: at 0 again")
	print("sheet_list_check: %d ok, %d failed" % [good, bad])
	quit(1 if bad > 0 else 0)
