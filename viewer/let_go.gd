extends RefCounted
## Empties the static variables of the project's scripts when the game is closed.
##
## The engine frees what they hold after some of the scripts themselves. An object among it whose signal has
## a function written in place (a lambda) connected then takes the lock of a script that is gone
## (GDScript's ~UpdatableFuncPtr), and now and then the process ended with an access violation there, after
## "game: closed". Emptied while all the scripts still stand, nothing is left for that.
##
## Called last of all (game.gd _exit_tree): the worker has ended, the pool's tasks are claimed (pool.gd: the same end by
## another way) and the game has been saved.

const FOLDER := "res://viewer"


## How many variables were emptied.
static func statics(folder := FOLDER) -> int:
	var n := 0
	for file in ResourceLoader.list_directory(folder):
		var path := folder.path_join(file)
		if not file.ends_with(".gd") or not ResourceLoader.has_cached(path):
			continue
		n += of_script(load(path))
	return n


static func of_script(script: Script) -> int:
	var n := 0
	for p in script.get_property_list():
		if not (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var held = script.get(p.name)
		match typeof(held):
			TYPE_DICTIONARY, TYPE_ARRAY:
				# emptied, not replaced: what else holds the same one lets go of its things too
				if held.is_read_only() or held.is_empty():
					continue
				held.clear()
			TYPE_OBJECT:
				if held == null or held is Script or held is Mutex:   # (a lock may still be asked by what goes later)
					continue
				script.set(p.name, null)
			TYPE_CALLABLE:
				script.set(p.name, Callable())
			_:
				continue
		n += 1
	return n
