extends RefCounted
# A record of the game's files as a Dictionary. The library makes it itself (SwStorage.record); as JSON text made there and
# parsed here, which an older library still needs, it took twice as long.


## {} when the record cannot be read. Reads: for the worker.
static func of(storage, id: int) -> Dictionary:
	if id <= 0:
		return {}
	if storage.has_method("record"):
		return storage.record(id)
	var rec = JSON.parse_string(storage.record_json(id))
	return rec if rec is Dictionary else {}
