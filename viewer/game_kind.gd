extends RefCounted
# Whether the game the hero is in is a private or a public one (PrivateGameSubcondition, PublicGameSubcondition), docs/11 conditions:
# by the subzone he stands in and the quest chains begun and done.
#
# QuestChainDefinition (group 96) names subzones (group 80) for it. What the fields do is a HYPOTHESIS, checked over the whole campaign:
#   snoSubzone    the chain's own subzone
#   unk_ae5705a   those that are private from when the chain can begin (its arRequiredCompletedQuestChains are done)
#   unk_38d32f4   1: so is its own
#   unk_87e63cb   those that are public from its end on
#   unk_2feafdd   1: so is its own (all strongholds chains but one have it, beside their vecFlipLocation)
# A subzone with bAlwaysPrivate is private whatever the chains say (Hell_CityoftheDamned, MERC_Hideout).
# Three acts may be under way at once, and each of them takes the later lands: one is public once no chain begun holds it that no
# chain done later let go. With that no land is left private at the campaign's end, and no quest of it names a layer of a private
# game in a land that is public by then.
# OURS: a land no chain lets go stays private (15 of those whose layers ask), and so does a chain's own while it is under way.

const Chains = preload("res://viewer/quest_chains.gd")
const Rules = preload("res://viewer/rules.gd")
const SUBZONES := 80
const STRONGHOLD := 2      # eQuestChainType

const ALWAYS := 0
# Read once: level area -> [the subzones that list it, those it makes a difference for: a chain names them, or a layer of theirs asks], -subzone -> its snoPrimaryWorld, ALWAYS -> [those with bAlwaysPrivate].
static var zones := {}
# Beside them, from the same reading: {"territories": level area -> its subzone's snoTerritory (111 subzones), "pictures": world -> the
# loading pictures of the subzone it is the snoPrimaryWorld of, where bOverrideZoneLoadingImages says they stand for the zone's (35)}.
static var places := {}


static func _sno(v) -> int:
	return int(v.sno) if v is Dictionary and v.has("sno") else -1


static func _pictures(z: Dictionary) -> Array:
	var out := []
	var im = z.get("tSubzoneStaticLoadingImages")
	if int(z.get("bOverrideZoneLoadingImages", 0)) != 0 and im is Dictionary:
		for k in ["arDungeonImages", "arExteriorImages"]:
			for x in (im.get(k) if im.get(k) is Array else []):
				if _sno(x) > 0 and not (_sno(x) in out):
					out.append(_sno(x))
	return out


## Worker: what `zones` holds, and into `beside` what `places` does.
static func read(st, beside := {}) -> Dictionary:
	beside.merge({"territories": {}, "pictures": {}})
	var out := {ALWAYS: []}
	var matter := {}
	for c in Chains.read(st).values():
		for z in c.shuts + c.frees + [c.zone]:
			matter[int(z)] = true
	var asks := {}      # condition -> whether it asks for either kind
	for e in st.toc_entries(SUBZONES):
		var z = JSON.parse_string(st.record_json(int(e.id)))
		if not (z is Dictionary):
			continue
		out[-int(e.id)] = _sno(z.get("snoPrimaryWorld"))
		if not _pictures(z).is_empty():
			beside.pictures[_sno(z.get("snoPrimaryWorld"))] = _pictures(z)
		if _sno(z.get("snoTerritory")) > 0:
			for a in (z.get("arLevelAreas") if z.get("arLevelAreas") is Array else []):
				beside.territories[_sno(a)] = _sno(z.snoTerritory)
		if int(z.get("bAlwaysPrivate") if z.get("bAlwaysPrivate") != null else 0) != 0:
			out[ALWAYS].append(int(e.id))
			matter[int(e.id)] = true
		if not matter.has(int(e.id)) and not _asks(st, z, asks):
			continue
		for a in (z.get("arLevelAreas") if z.get("arLevelAreas") is Array else []):
			if _sno(a) > 0:
				var of: Array = out.get_or_add(_sno(a), [])
				if not (int(e.id) in of):
					of.append(int(e.id))
	return out


# Whether a layer of subzone record `z` stands in one kind of game only.
static func _asks(st, z: Dictionary, known: Dictionary) -> bool:
	for w in (z.get("arWorldMarkerSets") if z.get("arWorldMarkerSets") is Array else []):
		var r = JSON.parse_string(st.record_json(_sno(w.get("snoMarkerSet")))) if _sno(w.get("snoMarkerSet")) > 0 else null
		var c := _sno(r.get("snoCampaignEnableCondition")) if r is Dictionary else -1
		if c > 0 and not known.has(c):
			var t: String = st.record_json(c)
			known[c] = t.contains("\"PrivateGameSubcondition\"") or t.contains("\"PublicGameSubcondition\"")
		if c > 0 and known[c]:
			return true
	return false


## Of these quests, those of the strongholds' chains.
static func strongholds_of(quests: Array) -> Array:
	var of := []
	for c in Chains._chains.values():
		if int(c.type) == STRONGHOLD:
			of.append_array(c.steps)
	return quests.map(func(q): return int(q)).filter(func(q): return q in of)


## Whether subzone `zone` is public with the quests `done`; `quest` is the one under way, not done yet.
static func public(zone: int, done: Array, quest := -1) -> bool:
	var all: Dictionary = Chains._chains
	if zone <= 0 or zone in zones.get(ALWAYS, []) or not Rules.flag("quests.public_game", true):
		return false
	var has := {}
	for q in done:
		has[int(q)] = true
	has.erase(quest)
	var over := func(c: int) -> bool: return not all.has(c) or (all[c].steps as Array).all(func(q): return has.has(q))
	var let_go := []
	var holds := []
	for c in all:
		var steps: Array = all[c].steps
		if steps.is_empty():
			continue
		var is_over: bool = over.call(c)
		# A stronghold not played yet shuts roads (Kichuk's the one from Nahantu to Hawezar). OURS: by the rule all count as won, but the one being played.
		if not is_over and int(all[c].type) == STRONGHOLD and not (quest in steps):
			is_over = Rules.flag("quests.strongholds_won", false)
		if is_over and zone in all[c].get("frees", []):
			let_go.append(c)
		if (is_over or int(all[c].type) == STRONGHOLD or (all[c].after as Array).all(over)):
			if not is_over and zone == int(all[c].get("zone", -1)):
				return false
			if zone in all[c].get("shuts", []):
				holds.append(c)
	return not let_go.is_empty() and holds.all(func(h): return let_go.any(func(g): return g == h or Chains.comes_after(g, h)))


## The subzone the hero is in, who stands in the level `areas` and was in `was` (-1: nowhere yet). A level area at a border is listed
## by both lands: he is in the one he came from until he stands in none of its areas, so that nothing comes and goes as he walks along
## a border; and so he is where no land is told for which it makes a difference (`zones`). Else `likely`, where it is one of them; else one that is not public (OURS: nothing is to be missing).
static func zone_of(areas: Array, was: int, likely := -1, is_public := Callable()) -> int:
	var here := []
	for a in areas:
		for z in zones.get(int(a), []):
			if not (z in here):
				here.append(z)
	if here.is_empty() or was in here:
		return was if was > 0 or not here.is_empty() else likely
	if likely in here:
		return likely
	for z in here:
		if is_public.is_valid() and not is_public.call(z):
			return z
	return int(here[0])
