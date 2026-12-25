// Game file tables: the SNO header, CoreTOC.dat and the shared payload mapping
// (docs/03_game_layout.md, S1-S4).
#pragma once

#include <map>
#include <string>
#include <unordered_map>
#include <vector>

#include "../bytes.h"

namespace sw::game {

constexpr uint32_t SNO_SIGNATURE = 0xDEADBEEF;
constexpr uint32_t CORETOC_SIGNATURE = 0xBCDE6611;
constexpr uint32_t SHARED_PAYLOAD_SIGNATURE = 0xABBA0003;
constexpr uint32_t COMBINED_META_SIGNATURE = 0x44CF00F5;

// S1: 16 bytes at the start of a meta file.
struct SnoHeader {
	uint32_t signature = 0, format_hash = 0, unknown_08 = 0, xml_hash = 0;
	static SnoHeader parse(const Bytes &data);  // throws FormatError when the signature is wrong
};
constexpr size_t SNO_HEADER_SIZE = 16;

struct TocEntry {
	int32_t group = 0;
	int32_t id = 0;
	std::string name;
};

// S2 (checked on the game's files, build 74542): signature, group count, four arrays of
// per-group values (count, offset, second count, format hash of the group's record type),
// one more u32, then per-group blocks of 12-byte records followed by their names.
// Block offsets count from the end of that u32.
class CoreToc {
public:
	static CoreToc parse(const Bytes &data);

	uint32_t group_count() const { return group_count_; }
	uint32_t trailing_value() const { return trailing_; }
	// Format hash of each group's record type (empty for the unsigned form). A SNO header with
	// format hash 0 means: this value for the SNO's group.
	const std::vector<uint32_t> &format_hashes() const { return format_hashes_; }
	uint32_t format_hash(int32_t group) const {
		return group >= 0 && size_t(group) < format_hashes_.size() ? format_hashes_[group] : 0;
	}
	const std::vector<TocEntry> &entries() const { return entries_; }
	const TocEntry *by_id(int32_t id) const;
	const TocEntry *by_name(int32_t group, const std::string &name) const;
	std::map<int32_t, size_t> counts_per_group() const;

private:
	uint32_t group_count_ = 0, trailing_ = 0;
	std::vector<uint32_t> format_hashes_;
	std::vector<TocEntry> entries_;
	// Places in entries_, sorted by id and by (group, name): searched, not hashed (two maps of
	// every record of the game, one keyed by text, held some hundreds of MB).
	std::vector<uint32_t> by_id_, by_name_;
};

// S3: SNO id -> id of the SNO whose payload it shares.
struct SharedPayloads {
	std::unordered_map<int32_t, int32_t> map;
	static SharedPayloads parse(const Bytes &data);
};

// S6: a combined meta file (base/<group>-<category>-<locale>.dat) holds the records of many SNOs
// of one group, for groups that have no base/meta/<id> files.
struct CombinedMetaEntry {
	int32_t id = 0;
	uint32_t offset = 0;  // of the record (it starts with the SNO id), in the combined file
	uint32_t size = 0;
};
struct CombinedMeta {
	std::vector<CombinedMetaEntry> entries;
	size_t prefixed = 0;  // records found 8 bytes after their aligned start (S6)
	static CombinedMeta parse(const Bytes &data);  // throws FormatError
};

}  // namespace sw::game
