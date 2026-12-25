// Local CASC storage: Data/data/*.idx index files and the data.NNN archives (docs/01, L1-L4).
//
// Maps the first 9 bytes of an encoding key to the bytes of its BLTE blob. Nothing here knows
// paths or file names; the encoding table and TVFS give those.
#pragma once

#include <cstdio>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <optional>
#include <vector>

#include "bytes.h"

namespace sw {

struct IndexEntry {
	uint32_t archive = 0;
	uint64_t offset = 0;  // of the 0x1E-byte archive header
	uint32_t size = 0;    // header + BLTE blob
};

struct IndexFile {
	int bucket = 0;
	uint8_t key_size = 9, offset_size = 5, size_size = 4, offset_bits = 30;
	std::vector<std::pair<Key9, IndexEntry>> entries;
	static IndexFile parse(const Bytes &data, const std::string &name = "idx");
};

class LocalStorage {
public:
	// `data_dir` is <game>/Data/data. Loads the newest index file of each of the 16 buckets.
	explicit LocalStorage(const std::string &data_dir);
	~LocalStorage();
	LocalStorage(const LocalStorage &) = delete;
	LocalStorage &operator=(const LocalStorage &) = delete;

	size_t entry_count() const { return index_.size(); }
	const std::vector<std::string> &index_files() const { return idx_names_; }
	bool contains(const Key9 &k) const { return find(k).has_value(); }
	std::optional<IndexEntry> find(const Key9 &k) const;

	// The BLTE blob of a key (archive header removed). Throws NotFoundError / FormatError.
	Bytes read_blob(const Key9 &k);
	Bytes read_blob(const uint8_t *ekey) { return read_blob(key9(ekey)); }

	// Raw bytes of an index entry as they lie in the archive, archive header included, no checks
	// (for the probe). At most `max` bytes.
	Bytes read_raw(const IndexEntry &e, size_t max);

	// Counts of how the 16-byte key in archive headers matched (L3: two readings disagree).
	size_t header_key_reversed_matches = 0, header_key_plain_matches = 0;
	// Entries whose archive header is all zero (L5); the blob behind it is read as usual.
	size_t header_zero = 0;

private:
	FILE *archive(uint32_t n);
	std::string dir_;
	std::vector<std::string> idx_names_;
	// The index, a million entries in the game: one row an entry, sorted by key and searched (as a hash
	// map each was a block of its own: over three times the memory for as long as the game ran).
	struct Row {
		Key9 key{};
		uint8_t offset_high = 0;
		uint16_t archive = 0;
		uint32_t offset_low = 0, size = 0;
	};
	std::vector<Row> index_;
	std::map<uint32_t, FILE *> files_;
	// One archive has one file handle, and a read is "seek, then read": two threads must not interleave them.
	std::mutex read_lock_;
};

// Bucket of a key: XOR of the first 9 bytes, then high nibble XOR low nibble.
int index_bucket(const Key9 &k);

}  // namespace sw
