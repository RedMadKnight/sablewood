// Writers for a small synthetic game folder: every structure the readers parse, built from the
// layouts in docs/. No game data is involved.
#pragma once

#include <map>
#include <tuple>
#include <string>
#include <vector>

#include "bytes.h"

namespace fixture {

using sw::Bytes;

void put_u16be(Bytes &b, uint16_t v);
void put_u32be(Bytes &b, uint32_t v);
void put_u32le(Bytes &b, uint32_t v);
void put_be(Bytes &b, uint64_t v, int n);
Bytes str(const std::string &s);

Bytes blte_single_n(const Bytes &data);                     // no chunk table, mode N
Bytes blte_chunks(const std::vector<Bytes> &chunk_bodies);  // chunk table; each body starts with its mode byte
Bytes chunk_n(const Bytes &data);
Bytes chunk_z(const Bytes &data);  // zlib with stored deflate blocks
Bytes chunk_lz4(const Bytes &data);  // literals then one overlapping match when possible
Bytes chunk_e(const Bytes &key_name);

Bytes key16(int n);  // a deterministic 16-byte key

struct PathNode {
	std::string name;
	std::vector<PathNode> children;  // a folder when not empty
	int vfs_index = -1;              // a file: index into the VFS entries
};

struct Span {
	Bytes ekey;
	uint32_t offset = 0, size = 0;
};

Bytes tvfs(const std::vector<PathNode> &top, const std::vector<std::vector<Span>> &vfs_entries);

// A whole folder. Add blobs by encoding key, then write.
class GameFolder {
public:
	void add_blob(const Bytes &ekey, const Bytes &blte) { blobs_.push_back({ekey, blte}); }
	void set_config(const std::string &key, const std::string &value) { config_[key] = value; }
	void write(const std::string &dir) const;  // .build.info, Data/config, Data/data

	static Bytes encoding(const std::vector<std::tuple<Bytes, Bytes, uint64_t>> &ckey_ekey_size);

private:
	std::vector<std::pair<Bytes, Bytes>> blobs_;
	std::map<std::string, std::string> config_;
};

}  // namespace fixture
