#include "fixture.h"

#include <algorithm>
#include <cstdio>
#include <functional>
#include <stdexcept>
#include <filesystem>
#include <fstream>
#include <tuple>

#include "local_storage.h"

namespace fixture {

namespace fs = std::filesystem;

void put_u16be(Bytes &b, uint16_t v) { put_be(b, v, 2); }
void put_u32be(Bytes &b, uint32_t v) { put_be(b, v, 4); }
void put_u32le(Bytes &b, uint32_t v) {
	for (int i = 0; i < 4; ++i) b.push_back(uint8_t(v >> (8 * i)));
}
void put_be(Bytes &b, uint64_t v, int n) {
	for (int i = n - 1; i >= 0; --i) b.push_back(uint8_t(v >> (8 * i)));
}
Bytes str(const std::string &s) { return Bytes(s.begin(), s.end()); }

static void append(Bytes &a, const Bytes &b) { a.insert(a.end(), b.begin(), b.end()); }

Bytes blte_single_n(const Bytes &data) {
	Bytes b = str("BLTE");
	put_u32be(b, 0);
	b.push_back('N');
	append(b, data);
	return b;
}

Bytes chunk_n(const Bytes &data) {
	Bytes c{'N'};
	append(c, data);
	return c;
}

static uint32_t adler32(const Bytes &d) {
	uint32_t a = 1, b = 0;
	for (uint8_t x : d) a = (a + x) % 65521, b = (b + a) % 65521;
	return b << 16 | a;
}

Bytes chunk_z(const Bytes &data) {
	Bytes c{'Z', 0x78, 0x01};
	size_t at = 0;
	do {
		size_t n = std::min<size_t>(data.size() - at, 65535);
		bool last = at + n == data.size();
		c.push_back(last ? 1 : 0);  // stored block
		c.push_back(uint8_t(n)), c.push_back(uint8_t(n >> 8));
		c.push_back(uint8_t(~n)), c.push_back(uint8_t(~n >> 8));
		c.insert(c.end(), data.begin() + at, data.begin() + at + n);
		at += n;
	} while (at < data.size());
	put_u32be(c, adler32(data));
	return c;
}

Bytes chunk_lz4(const Bytes &data) {
	// One sequence: the first 4 bytes as literals, then a match of the rest copying from offset 4
	// when the data repeats with period 4; otherwise all literals.
	Bytes c{'4', 1};
	put_be(c, data.size(), 8);
	c.push_back(16);
	bool periodic = data.size() > 8;
	for (size_t i = 4; periodic && i < data.size(); ++i) periodic = data[i] == data[i - 4];
	auto put_len = [&](size_t extra) {
		while (extra >= 255) c.push_back(255), extra -= 255;
		c.push_back(uint8_t(extra));
	};
	if (periodic) {
		size_t match = data.size() - 4 - 5;  // keep 5 literals at the end
		size_t ml = match - 4;
		c.push_back(uint8_t(4 << 4 | (ml >= 15 ? 15 : ml)));
		c.insert(c.end(), data.begin(), data.begin() + 4);
		c.push_back(4), c.push_back(0);
		if (ml >= 15) put_len(ml - 15);
		size_t tail = 5;
		c.push_back(uint8_t(tail << 4));
		c.insert(c.end(), data.end() - tail, data.end());
	} else {
		size_t n = data.size();
		c.push_back(uint8_t((n >= 15 ? 15 : n) << 4));
		if (n >= 15) put_len(n - 15);
		append(c, data);
	}
	return c;
}

Bytes chunk_e(const Bytes &key_name) {
	Bytes c{'E', uint8_t(key_name.size())};
	append(c, key_name);
	c.push_back(4);
	put_u32be(c, 0x01020304);
	c.push_back('S');
	put_u32be(c, 0xCAFEBABE);  // "ciphertext"
	return c;
}

Bytes blte_chunks(const std::vector<Bytes> &chunks) {
	Bytes b = str("BLTE");
	put_u32be(b, uint32_t(12 + 24 * chunks.size()));
	b.push_back(0x0F);
	put_be(b, chunks.size(), 3);
	for (auto &c : chunks) {
		put_u32be(b, uint32_t(c.size()));
		// logical size: decode-independent here, so the tests pass it through the body length rules
		uint32_t logical = 0;
		if (c[0] == 'N') logical = uint32_t(c.size() - 1);
		else if (c[0] == 'Z') {
			size_t at = 3;
			while (true) {  // sum stored block lengths
				bool last = c[at] & 1;
				uint32_t n = c[at + 1] | c[at + 2] << 8;
				logical += n;
				at += 5 + n;
				if (last) break;
			}
		} else if (c[0] == '4') logical = uint32_t(sw::rd_be(c.data() + 2, 8));
		put_u32be(b, logical);
		b.insert(b.end(), 16, 0);  // MD5 not checked by the reader
	}
	for (auto &c : chunks) append(b, c);
	return b;
}

Bytes key16(int n) {
	Bytes k(16);
	for (int i = 0; i < 16; ++i) k[i] = uint8_t((n * 37 + i * 11 + 5) & 0xFF);
	k[0] = uint8_t(n);
	return k;
}

// --- TVFS ---

static void write_nodes(Bytes &out, const std::vector<PathNode> &nodes, bool first_level) {
	for (auto &n : nodes) {
		if (!first_level || &n != &nodes[0]) out.push_back(0);  // pre-separator between siblings and below a folder
		out.push_back(uint8_t(n.name.size()));
		append(out, str(n.name));
		out.push_back(0xFF);
		if (n.children.empty()) {
			put_u32be(out, uint32_t(n.vfs_index));  // patched to a byte offset by tvfs()
		} else {
			Bytes inner;
			write_nodes(inner, n.children, false);
			put_u32be(out, 0x80000000u | uint32_t(inner.size() + 4));
			append(out, inner);
		}
	}
}

Bytes tvfs(const std::vector<PathNode> &top, const std::vector<std::vector<Span>> &vfs_entries) {
	// container file table: one entry per span (EKey 9, encoded size, content size)
	Bytes cft, vfs;
	std::vector<uint32_t> vfs_offsets;
	for (auto &spans : vfs_entries) {
		vfs_offsets.push_back(uint32_t(vfs.size()));
		vfs.push_back(uint8_t(spans.size()));
		for (auto &s : spans) {
			put_u32be(vfs, s.offset);
			put_u32be(vfs, s.size);
			vfs.push_back(uint8_t(cft.size()));  // CFT smaller than 256 bytes: 1-byte offsets
			cft.insert(cft.end(), s.ekey.begin(), s.ekey.begin() + 9);
			put_u32be(cft, s.size + 30);
			put_u32be(cft, s.size);
		}
	}
	if (cft.size() > 255) throw std::runtime_error("fixture CFT too big for 1-byte offsets");
	// map vfs indexes to byte offsets in the node values
	std::vector<PathNode> patched = top;
	std::function<void(std::vector<PathNode> &)> patch = [&](std::vector<PathNode> &ns) {
		for (auto &n : ns) {
			if (n.children.empty()) n.vfs_index = int(vfs_offsets[n.vfs_index]);
			else patch(n.children);
		}
	};
	patch(patched);
	Bytes path;
	write_nodes(path, patched, true);

	const uint32_t header = 0x26;
	Bytes b = str("TVFS");
	b.push_back(1), b.push_back(uint8_t(header)), b.push_back(9), b.push_back(9);
	put_u32be(b, 0);
	uint32_t path_off = header, vfs_off = path_off + uint32_t(path.size()), cft_off = vfs_off + uint32_t(vfs.size());
	put_u32be(b, path_off), put_u32be(b, uint32_t(path.size()));
	put_u32be(b, vfs_off), put_u32be(b, uint32_t(vfs.size()));
	put_u32be(b, cft_off), put_u32be(b, uint32_t(cft.size()));
	put_u16be(b, 8);
	append(b, path), append(b, vfs), append(b, cft);
	return b;
}

// --- encoding ---

Bytes GameFolder::encoding(const std::vector<std::tuple<Bytes, Bytes, uint64_t>> &entries_in) {
	auto entries = entries_in;
	std::sort(entries.begin(), entries.end(), [](auto &a, auto &b) { return std::get<0>(a) < std::get<0>(b); });
	const size_t page = 4096;
	Bytes espec = str("z");
	espec.push_back(0);
	Bytes pages, index;
	Bytes cur;
	auto flush = [&](const Bytes &first) {
		index.insert(index.end(), first.begin(), first.end());
		index.insert(index.end(), 16, 0);
		cur.resize(page, 0);
		append(pages, cur);
		cur.clear();
	};
	Bytes first;
	for (auto &e : entries) {
		size_t esize = 6 + 16 + 16;
		if (cur.size() + esize > page) flush(first);
		if (cur.empty()) first = std::get<0>(e);
		cur.push_back(1);
		put_be(cur, std::get<2>(e), 5);
		append(cur, std::get<0>(e));
		append(cur, std::get<1>(e));
	}
	if (!cur.empty()) flush(first);
	Bytes b = str("EN");
	b.push_back(1), b.push_back(16), b.push_back(16);
	put_u16be(b, 4), put_u16be(b, 4);
	put_u32be(b, uint32_t(pages.size() / page));
	put_u32be(b, 0);
	b.push_back(0);
	put_u32be(b, uint32_t(espec.size()));
	append(b, espec), append(b, index), append(b, pages);
	return b;
}

// --- folder ---

static void write_file(const fs::path &p, const Bytes &b) {
	fs::create_directories(p.parent_path());
	std::ofstream f(p, std::ios::binary);
	f.write(reinterpret_cast<const char *>(b.data()), std::streamsize(b.size()));
}

void GameFolder::write(const std::string &dir) const {
	fs::path root(dir);
	std::string cfg;
	for (auto &kv : config_) cfg += kv.first + " = " + kv.second + "\n";
	Bytes cfg_bytes = str("# Build Configuration\n\n" + cfg);
	std::string build_key = "0a1b2c3d4e5f60718293a4b5c6d7e8f9";
	write_file(root / "Data" / "config" / build_key.substr(0, 2) / build_key.substr(2, 2) / build_key, cfg_bytes);
	write_file(root / ".build.info",
		str("Branch!STRING:0|Active!DEC:1|Build Key!HEX:16|CDN Key!HEX:16|Version!STRING:0|Product!STRING:0\n"
			"eu|0|ffffffffffffffffffffffffffffffff|00|0.0|test\n"
			"eu|1|" + build_key + "|00|1.2.3.45678|test\n"));

	// data.000 with 0x1E headers; index entries per bucket
	Bytes archive;
	std::map<int, std::vector<std::pair<Bytes, std::pair<uint64_t, uint32_t>>>> buckets;
	for (auto &bl : blobs_) {
		uint64_t off = archive.size();
		for (int i = 15; i >= 0; --i) archive.push_back(bl.first[i]);  // key stored reversed
		uint32_t size = uint32_t(0x1E + bl.second.size());
		put_u32le(archive, size);
		archive.insert(archive.end(), 10, 0);
		append(archive, bl.second);
		buckets[sw::index_bucket(sw::key9(bl.first.data()))].push_back({bl.first, {off, size}});
	}
	write_file(root / "Data" / "data" / "data.000", archive);
	for (int bucket = 0; bucket < 16; ++bucket) {
		Bytes idx;
		put_u32le(idx, 0x10);
		put_u32le(idx, 0);
		idx.push_back(7), idx.push_back(0);
		idx.push_back(uint8_t(bucket)), idx.push_back(0);
		idx.push_back(4), idx.push_back(5), idx.push_back(9), idx.push_back(30);
		for (int i = 0; i < 8; ++i) idx.push_back(uint8_t(i == 4 ? 0x40 : 0));  // max archive size
		idx.resize(0x20, 0);
		auto &es = buckets[bucket];
		put_u32le(idx, uint32_t(es.size() * 18));
		put_u32le(idx, 0);
		for (auto &e : es) {
			idx.insert(idx.end(), e.first.begin(), e.first.begin() + 9);
			put_be(idx, e.second.first, 5);  // archive 0
			put_u32le(idx, e.second.second);
		}
		char name[32];
		std::snprintf(name, sizeof name, "%02x%08x.idx", bucket, 1);
		write_file(root / "Data" / "data" / name, idx);
		// an older version that must be ignored
		std::snprintf(name, sizeof name, "%02x%08x.idx", bucket, 0);
		write_file(root / "Data" / "data" / name, Bytes{0, 1, 2});
	}
}

}  // namespace fixture
