extends RefCounted
# An upgrade that makes a skill one of another element, and how it looks then.
#
#   PowerDefinition.arMods[]   {szName, arSkillTagsToAdd, arSkillTagsToRemove}: what an upgrade bought does to the skill's tags
#   SkillTags (1024995)        the rows Damage_Override_<element> have eDamageTypeOverride: a skill with such a tag does damage of
#                              that kind (Firebolt's sixth upgrade adds Damage_Override_Cold and Cold and takes Fire away)
#   PowerDefinition.arDamageRemapConditions[]  {eDamageType, arRequiredSkillTags, snoVisualRemap}: the look (VisualRemapDefinition,
#                              group 175, 88 records) of the skill when it does that damage and has those tags
#   PowerDefinition.arCastingEffectOverridesByVisualRemap[]  {snoVisualRemap, snoCastingEffectGroup, snoAutoCastingEffectGroup}
#   AnimationDefinition.ptPermutations[].arEffectGroupOverridesByVisualRemap[]  {snoVisualRemap, snoEffectGroup}
#                              the effects of the cast and of the clip that take the place of the plain ones
# HYPOTHESIS: an override that names no group leaves the plain one; the first condition that holds is the one.
# NOT DRAWN: the record's own recolouring of effects that have no other group (snoGradientTexture, rgbaGradientLightHue) and of the
# one hit (hitFlashParams). NOT READ: unk_a0d2a94 of a condition (0 in all but 5 of 217).

const GROUP_TABLES := 20

static var _types := {}              # tag -> eDamageType
static var _read := false
static var _lock := Mutex.new()


## Reads the tags that change the kind of damage; once. On the worker or wherever a power is read.
static func prepare(storage) -> void:
	_lock.lock()
	if not _read and storage != null and storage.has_method("toc_entries"):
		_read = true
		for e in storage.toc_entries(GROUP_TABLES):
			if String(e.name) != "SkillTags":
				continue
			var r = JSON.parse_string(storage.record_json(int(e.id)))
			for t in (r.get("ptData", []) if r is Dictionary else []):
				for row in t.get("tEntries", []):
					if int(row.get("eDamageTypeOverride", -1)) >= 0:
						_types[_hash(String(row.tHeader.szName))] = int(row.eDamageTypeOverride)
	_lock.unlock()


static func _hash(s: String) -> int:
	var h := 0
	for b in s.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h


static func _tag(v) -> int:
	return ((v as String).hex_to_int() if v is String else int(v)) & 0xFFFFFFFF if v != null else 0


## The tags after the upgrades `bought` ({hash of its name: true}, stats.gd mods).
static func tags(p: Dictionary, own: Array, bought: Dictionary) -> Array:
	if bought.is_empty():
		return own
	var out := own.duplicate()
	for m in p.get("arMods", []):
		if not (m is Dictionary) or not bought.has(int(m.get("szName", 0)) & 0xFFFFFFFF):
			continue
		for t in m.get("arSkillTagsToRemove", []):
			out.erase(_tag(t))
		for t in m.get("arSkillTagsToAdd", []):
			var h := _tag(t.get("gbidSkillTag")) if int(t.get("bSearchOnly", 0)) == 0 else 0
			if h != 0 and h != 0xFFFFFFFF and not out.has(h):
				out.append(h)
	return out


## eDamageType with those tags.
static func damage_type(p: Dictionary, with: Array) -> int:
	for t in with:
		if _types.has(t):
			return _types[t]
	return int(p.get("eDamageType", 0))


## The VisualRemap of the skill, -1 for its plain look.
static func remap(p: Dictionary, type: int, with: Array) -> int:
	for c in p.get("arDamageRemapConditions", []):
		if c is Dictionary and int(c.get("eDamageType", -1)) == type and (c.get("arRequiredSkillTags", []) as Array).all(func(t): return with.has(_tag(t))):
			return _sno(c.get("snoVisualRemap"))
	return -1


## The effect group of `list` (either kind of override) for the remap under `key`, else `plain`.
static func group(list, look: int, key: String, plain: int) -> int:
	for o in (list if look > 0 and list is Array else []):
		if o is Dictionary and _sno(o.get("snoVisualRemap")) == look and _sno(o.get(key)) > 0:
			return _sno(o.get(key))
	return plain


static func _sno(v) -> int:
	return int(v.get("sno", -1)) if v is Dictionary else -1
