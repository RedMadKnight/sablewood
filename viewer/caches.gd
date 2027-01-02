# The caches: bags and chests of the bag that are opened for what is in them (the item types whose record's name ends with "Cache").
#   Caches.path(storage, language)                       the file of the English words, made once (power_lines.gd path)
#   Caches.parts_of(words, item SNO) -> Array            what a cache's own text says is in it, read into parts
#   Caches.fill(items, parts, level, class_sno, rng)     the things and the money of them (reads records: the worker's)
#   var n := Caches.new(); add_child(n); n.setup(play)   in a play: a click in the bag opens it, its tip says what may be in it
#
# From the records: which item is a cache (snoItemType), its text "Description" ("Contains Living Steel and Legendary Armor."), the things and materials by
#   their own names in the same language, a power's kind (AffixDefinition.eCategory: 0 offensive, 1 defensive, 2 utility, 3 resource, 4 mobility; the
#   numbers are told by arAllowedItemLabels: 3 only rings and amulets, 4 only boots and amulets, 1 helm, chest, legs, shield and amulet).
# The real contents are in the treasure classes an item names (snoTreasureClass, snoSalvageTreasureClass*, group 52): those records are not in the client, the
#   server has them. So what a cache holds is read from its text, and OURS is how much of it (rules caches.*), which of the materials of a kind, and that
#   a rare chance is one in ten. A cache whose text names nothing known is not opened, and its tip says nothing of it.
# Words of kinds -> the records' names: "Masterworking materials" the reagents CraftingMaterial_Masterworking_*, "Salvage materials" CraftingMaterial_Salvage_*,
#   "basic crafting materials" the *_Common of CraftingMaterial_*, "Gem Fragments" GemMaterial_*. HYPOTHESIS: summoning materials are the Lair Keys, as the
#   text of the boss summoning cache says now.
# NOT READ: "ancestral" (a higher power), the seasons' own things, trophies, experience, "powerful", "useful goods".
# Part of the save: "caches" (only those being opened when the game was saved: they come back to the bag).
extends Node

signal opened(cache: Dictionary, got: Array)

const Rules = preload("res://viewer/rules.gd")
const GameText = preload("res://viewer/game_text.gd")
const SaveGame = preload("res://viewer/save_game.gd")
const AttributeTable = preload("res://viewer/attribute_table.gd")
const Barter = preload("res://viewer/mercenary_barter.gd")
const Gems = preload("res://viewer/gems.gd")
const Runes = preload("res://viewer/runes.gd")
const REVISION := 1
const LANGUAGE := "enUS"
const GROUP_ITEMS := 73
const ENDING := "Cache"
const SAYS := "\\b(?:contains|containing|contain|grants)\\b"
const CATEGORIES := {"offensive": 0, "defensive": 1, "utility": 2, "resource": 3, "movement": 4, "mobility": 4}
const QUALITIES := [["mythic", 4], ["unique", 4], ["legendary", 3], ["rare", 2], ["magic", 1]]
# a word of the text -> [the kind in items.gd, the slots ([]: any)]
const WORN := {"weapon": ["weapon", []], "helm": ["armor", ["helm"]], "chest armor": ["armor", ["chest"]], "chest": ["armor", ["chest"]], "glove": ["armor", ["gloves"]], "pant": ["armor", ["legs"]],
	"boot": ["armor", ["boots"]], "ring": ["jewelry", ["ring1", "ring2"]], "amulet": ["jewelry", ["amulet"]], "jewelry": ["jewelry", []], "off-hand": ["offhand", []], "armor": ["armor", []],
	"item": ["", []], "gear": ["", []], "equipment": ["", []], "legendary": ["", []], "unique": ["", []], "rare": ["", []]}
# words of a kind of materials -> the records of items it means
const KINDS := [["masterworking material", "^CraftingMaterial_Masterworking_(Normal|Rare|Legendary)$"], ["salvage", "^CraftingMaterial_(Salvage_(?!Uber|Nightmare)|Ore_Common|Leather_Common)"],
	["basic crafting material", "^CraftingMaterial_(Herb|Ore|Leather)_Common$"], ["crafting material", "^CraftingMaterial_((Herb|Ore|Leather)_Common|Salvage_Rare)$"],
	["crafting mat", "^CraftingMaterial_((Herb|Ore|Leather)_Common|Salvage_Rare)$"], ["gem fragment", "^GemMaterial_"], ["herb", "^CraftingMaterial_Herb_"], ["leather", "^CraftingMaterial_Leather_"],
	["ore", "^CraftingMaterial_Ore_"], ["summoning material", "^CraftingMaterial_MonsterDrop_Wildlife_Bones$"], ["elixir", "^Elixir_(?!.*(Test|OLD|S\\d))"]]
const COUNTS := {"a": 1, "an": 1, "single": 1, "two": 2, "three": 3, "trio": 3, "four": 4, "five": 5}

static var _lock := Mutex.new()
static var _sets := {}


# ---- the words -----------------------------------------------------------------------------------------------------------

static func _file(storage) -> String:
	return "%s/caches_r%d.json" % [AttributeTable.folder(storage), REVISION]


## The file of the English words, made when it is not there yet: the names of the items that are no worn things' and the texts of the caches.
## On the thread that opens the game.
static func path(storage, language: String) -> String:
	_lock.lock()
	var file := _file(storage)
	if not FileAccess.file_exists(file):
		var t0 := Time.get_ticks_msec()
		storage.set_locale(LANGUAGE)
		var made := _texts(storage)
		storage.set_locale(language)
		if (made.said as Dictionary).is_empty() or not AttributeTable._write(file, JSON.stringify(made)):
			print("caches: what they hold is NOT read: no English texts, or no file can be made")
			file = ""
		else:
			print("caches: %d texts and %d names read in %d ms: %s" % [made.said.size(), made.names.size(), Time.get_ticks_msec() - t0, file])
	_lock.unlock()
	return file


static func _texts(storage) -> Dictionary:
	var said := {}
	var names := {}                               # the English name in small letters -> [rank, item]
	var sets := {}                                # a word of KINDS -> its items
	var own := RegEx.create_from_string("^(CraftingMaterial|GemMaterial|ThePitCurrency|GamblingCurrency|BossSummoning|Scroll|Helltide|Dungeon)")
	var not_it := RegEx.create_from_string("(?i)pile|do_not|test|zz|old_|deprecated|merc_bartering|contract|_count$|collection|^s\\d\\d_|^bsk|_reset$")
	var rooms := []
	for k in KINDS:
		rooms.append(RegEx.create_from_string(String(k[1])))
	var tells := RegEx.create_from_string("(?i)" + SAYS)
	var marks := RegEx.create_from_string("\\{[^}]*\\}")
	for e in storage.toc_entries(GROUP_ITEMS):
		var id := int(e.id)
		var n := String(e.name)
		var t: Dictionary = storage.texts(id)
		var shown := String(t.get("Name", "")).strip_edges().to_lower()
		if shown == "":
			continue
		for i in KINDS.size():
			if rooms[i].search(n) != null:
				(sets.get_or_add(String(KINDS[i][0]), []) as Array).append(id)
		var text := marks.sub(String(t.get("Description", "")), "", true)
		if tells.search(text) != null:
			said[str(id)] = text
		var rank := 2 if not_it.search(n) != null else 0 if own.search(n) != null else 1
		var key := _single(shown)
		if not names.has(key) or [rank, id] < names[key]:
			names[key] = [rank, id]
	return {"said": said, "names": names, "sets": sets}


## {"said": item -> text, "names": name -> [rank, item], "sets": word -> items}; {} while there is no file.
static func words(storage) -> Dictionary:
	var file := _file(storage)
	var got = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
	return got if got is Dictionary else {}


# The words of a phrase in their single forms ("scattered prisms" -> "scattered prism").
static func _single(text: String) -> String:
	var out := PackedStringArray()
	for w in text.split(" ", false):
		if w.ends_with("ies"):
			w = w.left(-3) + "y"
		elif w.length() > 3 and w.ends_with("s") and not w.ends_with("ss") and not w.ends_with("'s"):
			w = w.left(-1)
		out.append(w)
	return " ".join(out)


## The parts of a cache's contents by its text: [{what: "gear", kind, slots, quality, category, count, class, chance} | {what: "item", item, count (0: many), chance} |
## {what: "set", word, ...} | {what: "gold"} | {what: "rune", part: "" | "condition" | "effect"} | {what: "gem"}]; [] for a text that names nothing known.
static func parts_of(all: Dictionary, item: int) -> Array:
	var text := String((all.get("said", {}) as Dictionary).get(str(item), ""))
	return _parts(all, text) if text != "" else []


static func _parts(all: Dictionary, text: String) -> Array:
	var out := []
	var tells := RegEx.create_from_string("(?i)" + SAYS)
	var number := RegEx.create_from_string("^\\d+$")
	var of_class := text.to_lower().contains("your class")
	text = text.replace("\\'", "'").replace("’", "'").replace("\n", " ").replace("\r", " ")
	for sentence in text.to_lower().split(".", false):
		var m := tells.search(sentence)
		if m == null:
			continue
		sentence = sentence.substr(m.get_end())
		if sentence.contains("such as "):            # the kind is told by its examples
			sentence = sentence.get_slice("such as ", 1)
		for w in [" as well as ", " with a rare chance to contain ", ", with a chance at ", " including ", " plus ", " and grants "]:
			sentence = sentence.replace(w, ", ~" if w.contains("chance") else ", ")
		sentence = sentence.replace(" and ", ", ").replace(" or ", ", ")
		var heard := 0                                # the quality the words before told ("a legendary weapon, gloves, and ring")
		for piece in sentence.split(",", false):
			var rare := piece.contains("~")
			var said: String = _single(piece.replace("~", "").strip_edges())
			if said == "":
				continue
			var words := said.split(" ", false)
			var count := 0
			for w in words:
				if COUNTS.has(w):
					count = int(COUNTS[w])
				elif number.search(w) != null:
					count = int(w)
				if count > 0:
					break
			var quality := 0
			for q in QUALITIES:
				if said.contains(String(q[0])):
					quality = int(q[1])
					break
			var one := {"count": count, "chance": 0.1 if rare else 1.0}
			if said.contains("rune"):
				one.merge({"what": "rune", "part": "condition" if said.contains("condition") else "effect" if said.contains("effect") else ""})
			elif not said.contains(" aspect") and (_of_set(all, said, one) or _named(all, words, one)):
				pass
			elif words.has("gold"):
				one["what"] = "gold"
			elif words.has("gem"):
				one["what"] = "gem"
			else:
				var at := ""
				for w in WORN:
					if (words.has(w) or w.contains(" ") and said.contains(w)) and (at == "" or WORN[at][0] == ""):
						at = w
				if at == "":
					continue
				if quality == 0:
					quality = heard
				heard = quality
				var category := -1
				for c in CATEGORIES:
					if said.contains(c + " aspect"):
						category = int(CATEGORIES[c])
				one.merge({"what": "gear", "kind": WORN[at][0], "slots": WORN[at][1], "quality": quality, "category": category, "class": of_class})
				if count == 0 and not piece.strip_edges().ends_with("s") and WORN[at][0] in ["weapon", "jewelry"] or at in ["glove", "pant", "boot"]:
					one.count = maxi(1, count)
			out.append(one)
	return out


# The longest name of an item among the words.
static func _named(all: Dictionary, words: PackedStringArray, one: Dictionary) -> bool:
	var names: Dictionary = all.get("names", {})
	for size in range(mini(words.size(), 5), 0, -1):
		for from in words.size() - size + 1:
			var n := " ".join(words.slice(from, from + size))
			if WORN.has(n) or size == 1 and n.length() < 8:      # (a plain word is a name too: "Ring", "Focus")
				continue
			if names.has(n) and int(names[n][0]) < 2:
				one.merge({"what": "item", "item": int(names[n][1])})
				return true
	return false


static func _of_set(all: Dictionary, said: String, one: Dictionary) -> bool:
	for k in KINDS:
		if (" %s " % said).contains(" %s " % k[0]) and not ((all.get("sets", {}) as Dictionary).get(k[0], []) as Array).is_empty():
			one.merge({"what": "set", "word": String(k[0])})
			return true
	return false


# ---- what comes out ------------------------------------------------------------------------------------------------------

## {things: [instances, a counted one with "count"], money: {currency: amount}}. Reads records.
static func fill(items, all: Dictionary, parts: Array, level: int, class_sno: int, rng: RandomNumberGenerator) -> Dictionary:
	items.index_step(-1)
	var out := {"things": [], "money": {}}
	for p in parts:
		if float(p.chance) < 1.0 and rng.randf() >= Rules.num("caches.rare_chance", 0.1):
			continue
		var n := int(p.count)
		match String(p.what):
			"gold":
				out.money[0] = int(out.money.get(0, 0)) + Rules.whole("caches.gold_per_level", 100) * level
			"item":
				_counted(items, out, int(p.item), n if n > 0 else Rules.whole("caches.materials", 5), level, rng)
			"set":
				var of: Array = (all.sets[p.word] as Array).duplicate()
				for i in mini(of.size(), Rules.whole("caches.kinds", 3)):
					var at := rng.randi_range(0, of.size() - 1)
					_counted(items, out, int(of[at]), Rules.whole("caches.materials", 5) if String(p.word) != "elixir" else 1, level, rng)
					of.remove_at(at)
			"rune", "gem":
				for i in n if n > 0 else Rules.whole("caches.many", 3):
					var one: Dictionary = _rune(items, String(p.part), level, rng) if p.what == "rune" else _gem(items, level, rng)
					if not one.is_empty():
						out.things.append(one)
			"gear":
				for i in n if n > 0 else Rules.whole("caches.many", 3):
					var one := gear(items, p, level, class_sno, rng)
					if not one.is_empty():
						out.things.append(one)
	return out


static func _counted(items, out: Dictionary, item: int, n: int, level: int, rng: RandomNumberGenerator) -> void:
	var it: Dictionary = items.item(item)
	if it.is_empty():
		return
	var type := String(items.storage.sno_info(int(it.get("type", 0))).get("name", ""))
	var money := int((it.get("record", {}) as Dictionary).get("eCurrencyType", 0))
	if type == "Currency" and money > 0:          # a counter of its own number (obols 3, pale marks 60)
		out.money[money] = int(out.money.get(money, 0)) + n * Rules.whole("caches.money", 10)
		return
	var one: Dictionary = items.roll(item, level, int(rng.randi() & 0x7fffffff))
	one["count"] = n
	out.things.append(one)


static func _rune(items, part: String, level: int, rng: RandomNumberGenerator) -> Dictionary:
	var fit: Array = Runes.all(items).filter(func(s): return (part == "" or Runes.part(items, int(s)) == part) and not Runes.info(items, int(s)).get("season", false))
	return items.roll(int(fit[rng.randi_range(0, fit.size() - 1)]), level, 0) if not fit.is_empty() else {}


static func _gem(items, level: int, rng: RandomNumberGenerator) -> Dictionary:
	var of := Gems.kinds(items)
	if of.is_empty():
		return {}
	var steps: Dictionary = of[of.keys()[rng.randi_range(0, of.size() - 1)]]
	var fit := steps.keys().filter(func(s): return int(steps[s][1]) <= level)
	return items.roll(int(steps[fit.max()][0]), level, 0) if not fit.is_empty() else {}


## One worn thing of a part: of its kind and slots, for the class, of its quality (0: rare, OURS) and, when legendary, with a power of its category.
static func gear(items, p: Dictionary, level: int, class_sno: int, rng: RandomNumberGenerator) -> Dictionary:
	var quality := int(p.quality) if int(p.quality) > 0 else 2
	var ci: int = items.class_index(class_sno) if class_sno > 0 else -1
	var kinds: Array = [p.kind] if String(p.kind) != "" else ["weapon", "armor", "armor", "jewelry"]
	for tries in Rules.whole("items.drop_tries", 60):
		var kind: String = kinds[rng.randi_range(0, kinds.size() - 1)]
		var unique := quality == 4
		var found: Array = items._drop_candidates((items._unique_pool if unique else items._drop_pool).get(kind, {}), 0 if unique else {1: items.ITEM_FLAG_MAGIC, 2: items.ITEM_FLAG_RARE, 3: items.ITEM_FLAG_RARE}[quality], level, ci)
		var by_type: Dictionary = found[0]
		if by_type.is_empty():
			if unique:                                  # none for the level: a legendary one, as items.gd drop() does
				quality = 3
			continue
		var types := by_type.keys()
		types.sort()
		var of: Array = by_type[types[rng.randi_range(0, types.size() - 1)]]
		var it: Dictionary = items.item(int(of[rng.randi_range(0, of.size() - 1)][0]))
		if it.is_empty() or String(it.get("name", "")) == "" or (it.get("icon", {}) as Dictionary).is_empty() or ci >= 0 and not (it.get("classes", []) as Array).has(class_sno):
			continue
		if not (p.slots as Array).is_empty() and not (p.slots as Array).any(func(s): return (it.get("slots", []) as Array).has(s)):
			continue
		var one: Dictionary = items.roll(int(it.sno), level, int(rng.randi() & 0x7fffffff), mini(quality, 2) if not unique else -1)
		if one.is_empty() or quality == 3 and not Barter.empower(items, one, rng, int(p.category)):
			continue
		return one
	return {}


# ---- in a play -----------------------------------------------------------------------------------------------------------

var play = null
var all := {}
var _opening := []               # instances being filled on the worker
var _back := []                  # those a save had so


func setup(p_play) -> void:
	play = p_play
	SaveGame.attach("caches", self)
	Game.run_soon(self, func(): return words(Game.storage), func(w):
		if w is Dictionary:
			take(w))


func take(w: Dictionary) -> void:
	all = w
	if play != null and play.get("bag") != null and is_instance_valid(play.bag):
		play.bag.used.connect(use)
		play.bag.more_lines.append(lines_of)
	for c in _back:
		if play.inventory != null:
			play.inventory.add(c, 1)
	_back = []


func is_cache(instance: Dictionary) -> bool:
	return not parts(instance).is_empty()


var _parts_kept := {}
func parts(instance: Dictionary) -> Array:
	var sno := int(instance.get("sno", -1))
	if not _parts_kept.has(sno):
		if not (all.get("said", {}) as Dictionary).has(str(sno)):
			return []
		_parts_kept[sno] = parts_of(all, sno) if String(Game.storage.sno_info(int(instance.get("type", 0))).get("name", "")).ends_with(ENDING) else []
	return _parts_kept[sno]


## The line of its tip: how many free places it asks for. [[text, colour]], as ui_inventory.gd _gem_hints.
func lines_of(instance: Dictionary) -> Array:
	return [[Rules.text("caches.hint", "Kliknij, aby otworzyć"), Color(0.75, 0.75, 0.75)]] if is_cache(instance) else []


## Opens it: what is in it goes to the bag; with too little room there it stays closed.
func use(instance: Dictionary) -> void:
	if not is_cache(instance):
		return
	var its := parts(instance)
	_opening.append(instance)
	var items = play.inventory.items
	var level: int = maxi(1, int(play.inventory.level))
	var class_sno: int = int(play.inventory.class_sno)
	var words_ := all
	Game.run_soon(self, func():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([int(instance.get("sno", 0)), int(instance.get("seed", 0)), level, Time.get_ticks_usec()])
		return fill(items, words_, its, level, class_sno, rng), func(got):
			_opening.erase(instance)
			hand(instance, got if got is Dictionary else {"things": [], "money": {}}))


## Puts what was in the cache into the bag, all or nothing. Whether there was room.
func hand(cache: Dictionary, got: Dictionary) -> bool:
	var inv = play.inventory
	var wants := {}
	for t in got.things:
		var tab: int = inv.tab_of(t)
		if tab >= 0:
			wants[tab] = int(wants.get(tab, 0)) + 1
	for tab in wants:
		if inv.free_cells(tab) < int(wants[tab]):
			inv.add(cache, 1)
			print("caches: no room for the %d things of %s" % [int(wants[tab]), String(cache.get("name", "?"))])
			if play.get("progress") != null and play.progress.notice != null:
				play.progress.notice.say(String(cache.get("name", "")), Rules.text("caches.no_room", "Za mało miejsca w ekwipunku"))
			return false
	for t in got.things:
		inv.add(t, maxi(1, int(t.get("count", 1))))
	for m in got.money:
		inv.add_currency(int(m), int(got.money[m]))
	print("caches: %s opened: %s, money %s" % [String(cache.get("name", "?")), ", ".join((got.things as Array).map(func(t): return "%s x%d" % [String(t.get("name", "?")), maxi(1, int(t.get("count", 1)))])), str(got.money)])
	SaveGame.save("", "a cache opened")
	opened.emit(cache, got.things)
	return true


func to_save() -> Dictionary:
	return {"opening": (_opening + _back).map(func(c): return play.inventory.items.to_save(c))} if play != null and play.inventory != null and not (_opening + _back).is_empty() else {}


func from_save(d: Dictionary) -> void:
	_back = []
	for c in d.get("opening", []) if d.get("opening") is Array else []:
		var one: Dictionary = play.inventory.items.from_save(c) if c is Dictionary and play != null and play.inventory != null else {}
		if not one.is_empty():
			_back.append(one)
