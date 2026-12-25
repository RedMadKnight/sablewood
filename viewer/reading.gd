extends RefCounted
# Whether the game's records may be read here and now. The storage serves one thread at a time: on the main thread nothing is
# read while the worker's job runs (Game.run); read there more than once it took the game down. What the play asks of the
# records is read ahead by the worker and kept in shared memory (stats.gd, combat.gd, weather.gd, area_sound.gd); what is
# not known yet waits. No autoload is named, so scripts run alone can load it.


static func may() -> bool:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return true
	var loop = Engine.get_main_loop()
	var game: Node = loop.root.get_node_or_null("Game") if loop is SceneTree and loop.root != null else null
	return game == null or not game.has_method("worker_free") or game.worker_free()
