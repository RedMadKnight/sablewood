// Changes of single fields of a record (docs/13_mods.md): a mod names the field and the new
// value, and the record's own bytes are changed, so every reader of the record sees it.
#pragma once

#include <string>
#include <unordered_map>
#include <vector>

#include "../json.h"
#include "toc.h"
#include "types.h"

namespace sw::game {

struct FieldPatch {
	// Names joined by dots, an array's element by its place or by a field of it:
	//   "tSpeed.flWalk", "ptData[0].nCount", "arStrings[szLabel=Name].szText"
	std::string path;
	json::Value value;
	std::string from;  // who asks for it, for the messages
	// Set: `value` into the field at `path`. Add: a copy of the list's element at `path` goes to the
	// list's end, with its own lists copied too; `value` holds its fields that differ, {path within
	// the element: value}. Remove: the list's element at `path` is taken out.
	enum class What { Set, Add, Remove } what = What::Set;
};

// The record with the changes made, in order. A change that cannot be made is left out and
// described in `wrong`. Nothing moves: a longer text or list is put behind the record's end; only
// the elements after one taken out move up.
Bytes patch_record(const Bytes &record, uint32_t format_hash, const TypeDefs &defs, const std::vector<FieldPatch> &patches,
				   std::vector<std::string> &wrong);

using PatchMap = std::unordered_map<int32_t, std::vector<FieldPatch>>;

// A patch file's content into `out`, after what is there (the later change of a field wins):
//   {"records": [{"sno": 123, "set": {"<path>": <value>, ...}},
//                {"group": "Power", "name": "...", "add": [{"like": "<path of an element>",
//                 "set": {"<path within it>": <value>}}], "set": {...}, "remove": ["<path>", ...]}]}
// Of one record's changes the added elements come first, then "set", then "remove".
// The group is a number of CoreTOC or its record type's name without "Definition".
void read_patches(const json::Value &file, const std::string &from, const CoreToc &toc, const TypeDefs &defs, PatchMap &out,
				  std::vector<std::string> &wrong);

}  // namespace sw::game
