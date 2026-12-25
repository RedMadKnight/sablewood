// Type definitions of the game's records (docs/04_records.md, R1-R3): types, fields, offsets and
// field kinds, loaded from a definitions table in JSON.
//
// Source of the table at this stage: the public `definitions.json` of the d4data project
// (MIT), kept outside the repository and passed by path. docs/04 says what it holds.
#pragma once

#include <string>
#include <unordered_map>
#include <vector>

#include "../bytes.h"

namespace sw::game {

// The field kinds the record reader knows (R2). Other basic types read as raw bytes.
enum class Dt {
	Other, Null, Byte, Word, Int, Uint, Enum, Float, Int64, LongEnum, Optional, Sno, SnoName, Gbid,
	StartLocName, AcdNetworkName, SharedServerDataId, Range, FixedArray, TagMap, VariableArray,
	PolymorphicVariableArray, StringFormula, CString, CharArray, RgbaColor, RgbaColorValue, BcVec2i,
	Vector2D, Vector3D, Vector4D, BindableProperty,
};
Dt dt_from_name(const std::string &name);

struct FieldDef {
	std::string name;
	uint32_t hash = 0;
	std::vector<uint32_t> type;  // the outer type, then its element types (e.g. DT_VARIABLEARRAY, X)
	uint32_t offset = 0;
	int32_t array_length = -1;
	uint32_t flags = 0;
	int32_t group = -1;           // SNO group of a DT_SNO, or GameBalance type of a DT_GBID
	uint32_t serialized_bits = 0;
};

struct TypeDef {
	uint32_t hash = 0;
	std::string name;
	bool basic = false;
	Dt dt = Dt::Other;  // for basic types
	uint32_t size = 0;
	uint32_t flags = 0;
	std::vector<FieldDef> fields;  // all fields, inherited ones included, by offset
	uint32_t format_hash = 0;      // for the root type of a SNO group
	int32_t sno_group = -1;
};

class TypeDefs {
public:
	static TypeDefs load(const Bytes &json_text);  // throws FormatError

	size_t size() const { return types_.size(); }
	const TypeDef *find(uint32_t hash) const;
	const TypeDef *by_name(const std::string &name) const;
	const TypeDef *by_format_hash(uint32_t format_hash) const;
	const std::string *field_name(uint32_t field_hash) const;  // any field of any type
	const std::unordered_map<uint32_t, TypeDef> &all() const { return types_; }

private:
	std::unordered_map<uint32_t, TypeDef> types_;
	std::unordered_map<std::string, uint32_t> by_name_;
	std::unordered_map<uint32_t, uint32_t> by_format_;
	std::unordered_map<uint32_t, std::string> field_names_;
};

}  // namespace sw::game
