// The generic record reader (docs/04_records.md, R2-R4): turns a meta file into a tree of named
// values, driven by the type definitions. No knowledge of any single type lives here.
#pragma once

#include <functional>
#include <map>
#include <string>

#include "../json.h"
#include "types.h"

namespace sw::game {

struct RecordStats {
	std::map<std::string, size_t> other_kinds;  // basic types read as raw bytes, by name
	size_t external_arrays = 0;                 // arrays whose data is not in the record (R3)
};

class RecordReader {
public:
	explicit RecordReader(const TypeDefs &defs) : defs_(defs) {}

	// Optional: names SNO references (id -> "group:name" or empty).
	std::function<std::string(int32_t)> sno_name;
	// Optional: told of every reference read (S3 link graph). `group` is the SNO group the field
	// names (-1 when it names none); `type` is the GameBalance type of a DT_GBID field.
	std::function<void(int32_t group, int32_t id)> on_sno;
	std::function<void(int32_t type, uint32_t gbid)> on_gbid;
	// Optional: told where each value of the record lies: "a.b[2].c", its offset, type and field
	// (patch.h). Not of what is read from the payload.
	std::function<void(const std::string &path, size_t offset, const TypeDef &type, const FieldDef *field)> on_place;
	// Optional: the SNO's payload. When set, external arrays of structs are read from it (R3a);
	// external arrays of basic values stay {external_offset, external_size}.
	const Bytes *external = nullptr;
	// Optional: which fields of a type are read; the others are left out of the tree.
	std::function<bool(const TypeDef &type, const FieldDef &field)> keep;
	// Optional: offered every array of structs before it is read: `data` its `size` bytes, elements
	// of `element` one after another. A value given back stands for the array in the tree (a large
	// array of plain numbers is read many times faster by its own reader); null: read as any other.
	std::function<json::Value(const FieldDef &field, const TypeDef &element, const uint8_t *data, size_t size)> bulk;

	// Reads a whole meta file: the 16-byte SNO header, then the record of the type named by the
	// format hash (or by `fallback_format_hash` when the header holds 0). Throws FormatError.
	json::Value read_meta(const Bytes &meta, uint32_t fallback_format_hash, RecordStats *stats = nullptr);

	// Reads a record without its SNO header (as SnoStore::record gives it).
	json::Value read_record(const Bytes &record, uint32_t format_hash, RecordStats *stats = nullptr);

	// Reads one value of `type` (outer type, then element types) at `offset` of `data`, where
	// data offsets inside the record count from the start of `data`.
	json::Value read(const uint8_t *data, size_t size, const std::vector<uint32_t> &type, size_t offset,
					 RecordStats *stats = nullptr);

private:
	struct Ctx;
	json::Value value(Ctx &c, const uint32_t *type, size_t ntype, size_t off, const FieldDef *field, size_t &len);
	json::Value complex(Ctx &c, const TypeDef &t, size_t off, size_t &len);
	size_t alignment(const uint32_t *type, size_t ntype, bool in_tagmap, int depth = 0) const;
	const TypeDef &type_of(uint32_t hash) const;

	const TypeDefs &defs_;
};

}  // namespace sw::game
