extends RefCounted
## Tasks for the engine's pool of threads (WorkerThreadPool), all of them claimed before the game ends.
##
## The pool keeps a task, and the function it ran, until somebody waits for it. What nobody claimed goes with the
## pool, after the scripts' language itself: the function (a lambda) then lets go of its script, the script takes the
## lock of a language that is gone, and the process ends with an access violation after "game: closed". It took each
## run of the bot down that made pictures (prologue.gd _shots_every).
##
## So every task of the project's scripts is added here (checks/check_closing.gd looks), and game.gd _exit_tree calls
## end(). Group tasks, waited for where they are added, need none of this.
##
## Main thread only.

static var _held := {}      # task -> its name: added, not claimed yet
static var _loose := []     # those of them nobody will ask for


## A task whose end is asked for: ended() and take().
static func add(work: Callable, name := "") -> int:
	var id := WorkerThreadPool.add_task(work, false, name)
	_held[id] = name
	return id


## A task nobody asks for again.
static func let_run(work: Callable, name := "") -> void:
	for id in _loose.duplicate():
		if ended(id):
			take(id)
	_loose.append(add(work, name))


static func ended(id: int) -> bool:
	return not _held.has(id) or WorkerThreadPool.is_task_completed(id)


## Waits for the task and has the pool let it go; nothing for one taken before.
static func take(id: int) -> void:
	if not _held.has(id):
		return
	WorkerThreadPool.wait_for_task_completion(id)
	_held.erase(id)
	_loose.erase(id)


## The game ends: whatever is left is waited for. How many there were.
static func end() -> int:
	var n := _held.size()
	for id in _held.keys():
		take(id)
	return n
