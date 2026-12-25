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
};

// The record with the changes made, in order. A change that cannot be made is left out and
// described in `wrong`. Nothing moves: a longer text is put behind the record's end.
Bytes patch_record(const Bytes &record, uint32_t format_hash, const TypeDefs &defs, const std::vector<FieldPatch> &patches,
				   std::vector<std::string> &wrong);

using PatchMap = std::unordered_map<int32_t, std::vector<FieldPatch>>;

// A patch file's content into `out`, after what is there (the later change of a field wins):
//   {"records": [{"sno": 123, "set": {"<path>": <value>, ...}},
//                {"group": "Power", "name": "...", "set": {...}}]}
// The group is a number of CoreTOC or its record type's name without "Definition".
void read_patches(const json::Value &file, const std::string &from, const CoreToc &toc, const TypeDefs &defs, PatchMap &out,
				  std::vector<std::string> &wrong);

}  // namespace sw::game
