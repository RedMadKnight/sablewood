# One area's weather going over into the next (weather.gd mix).
#
#   Godot --headless --path <repo> --script res://viewer/checks/check_weather_turn.gd
extends SceneTree

var _bad := 0


func ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])
	_bad += 0 if cond else 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var W = load("res://viewer/weather.gd")
	var day := {"fogged": true, "sun": true, "azimuth": 350.0, "altitude": 40.0, "tod": 0.5, "sky_white": false, "fog_color": Color(1, 0, 0), "fog_max": 0.8,
		"sun_intensity": 100.0, "exposure": 0.0, "wind": Vector3(2, 0, 0), "vfx": [1], "vignette": {"intensity": 1.0}, "underground": false}
	var cave := {"fogged": false, "sun": false, "azimuth": 10.0, "altitude": 60.0, "tod": 0.5, "sky_white": false, "fog_color": Color(0, 0, 1), "fog_max": 0.6,
		"sun_intensity": 50.0, "exposure": 1.0, "wind": Vector3.ZERO, "vfx": [2], "vignette": {"intensity": 2.0}, "underground": true}
	var half: Dictionary = W.mix(day, cave, 0.5)
	ok((half.fog_color as Color).is_equal_approx(Color(0.5, 0, 0.5)) and half.wind == Vector3(1, 0, 0) and half.vfx_wind == Vector3.ZERO and is_equal_approx(half.vignette.intensity, 1.5), "colours, the wind and the rim stand half way")
	ok(is_equal_approx(fposmod(half.azimuth + 180.0, 360.0), 180.0) and is_equal_approx(half.altitude, 50.0), "the sun goes the shorter way round")
	ok(half.sun and is_equal_approx(half.sun_intensity, 50.0) and half.fogged and is_equal_approx(half.fog_max, 0.4), "a sun and a fog the next one has not go out by and by")
	ok(half.vfx == [2] and half.underground and is_equal_approx(W.mix(day, cave, 0.3).exposure, 0.25), "the next one's particles; the exposure by quarters")
	ok(W.mix(day, cave, 1.0) == cave and W.mix({}, cave, 0.2) == cave, "at the end, and from nothing, it is the next one")
	ok(W.turned(1.0, 0.0) == 1.0 and W.turned(0.995, 1.0) == 1.0 and is_equal_approx(W.turned(0.5, 1.0), 0.5) and is_equal_approx(W.turned(0.5, 2.0), 0.75)
		and W.turned(0.15, 5.0) < 0.6 and W.turned(0.15, 40.0) == 1.0, "each comes as fast as its record says")
	print("weather turn: %s" % ("all well" if _bad == 0 else "%d wrong" % _bad))
	quit(0 if _bad == 0 else 1)
