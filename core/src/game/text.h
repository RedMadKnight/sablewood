// Texts (docs/06_texts_balance_links.md, T1-T3): string lists (group 42, StringListDefinition) in
// the chosen locale, and the naming rule that ties a SNO to its string list. By analogy with
// arpg-engine's d3/text (a list of label hash -> text).
#pragma once

#include <map>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

#include "record.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

const int32_t STRING_LIST_GROUP = 42;

// T1: a label's hash is the GBID hash of the label (DJB2 of the lower-cased text).
uint32_t label_hash(const std::string &label);

struct StringEntry {
	std::string label, text;  // text in UTF-8; it may hold {tags} and [ms]-style markers
	uint32_t hash = 0;        // hLabel as stored
};

struct StringTable {
	int32_t id = 0;
	std::string name;
	std::vector<StringEntry> entries;
	std::unordered_map<uint32_t, size_t> by_hash;  // first entry of each label hash

	const std::string *find(const std::string &label) const;
	const std::string *find(uint32_t hash) const;
};

// Builds a table from a record as RecordReader gives it. Throws FormatError on another type.
StringTable string_table_from_record(int32_t id, const std::string &name, const json::Value &record);

class Texts {
public:
	// The store's locale decides which texts are read (SnoStore::set_locale).
	Texts(SnoStore &store, const TypeDefs &defs) : store_(store), defs_(defs) {}

	// A string list by id (cached); nullptr when it has no record here.
	const StringTable *list(int32_t id);

	// T2: the string list of a SNO is named "<prefix>_<SNO name>", where the prefix is the name
	// of the SNO group's root type without "Definition" (ActorDefinition -> "Actor"); for
	// conversations "Conv".
	std::string group_prefix(int32_t group) const;
	const StringTable *list_for(int32_t sno_id);
	// The text of `label` in the SNO's string list, e.g. text_for(item, "Name").
	std::optional<std::string> text_for(int32_t sno_id, const std::string &label);

private:
	SnoStore &store_;
	const TypeDefs &defs_;
	std::map<int32_t, std::unique_ptr<StringTable>> cache_;
};

}  // namespace sw::game
