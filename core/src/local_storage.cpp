#include "local_storage.h"

#include <algorithm>
#include <filesystem>

namespace sw {

namespace fs = std::filesystem;

int index_bucket(const Key9 &k) {
	uint8_t x = 0;
	for (uint8_t b : k) x ^= b;
	return (x & 15) ^ (x >> 4);
}

IndexFile IndexFile::parse(const Bytes &data, const std::string &name) {
	Reader r(data, name);
	IndexFile f;
	uint32_t header_hash_size = r.u32le();
	r.u32le();  // header hash (Jenkins lookup3), not checked
	uint16_t version = r.u16le();
	if (version != 7) r.fail("index version " + std::to_string(version) + ", expected 7", 8);
	f.bucket = r.u8();
	uint8_t extra = r.u8();
	f.size_size = r.u8();
	f.offset_size = r.u8();
	f.key_size = r.u8();
	f.offset_bits = r.u8();
	if (extra != 0 || f.key_size != 9 || f.offset_size < 4 || f.offset_size > 8 || f.size_size != 4 || f.offset_bits >= f.offset_size * 8)
		r.fail("unexpected index field sizes", 0x0B);
	(void)header_hash_size;
	// L1: the entries block starts at 0x20 after the header and its padding (16-byte aligned).
	size_t block = (8 + size_t(header_hash_size) + 15) & ~size_t(15);
	r.seek(block);
	uint32_t entries_size = r.u32le();
	r.u32le();  // entries hash
	size_t esize = size_t(f.key_size) + f.offset_size + f.size_size;
	if (entries_size % esize) r.fail("entries size is not a multiple of the entry size", block);
	size_t count = entries_size / esize;
	f.entries.reserve(count);
	for (size_t i = 0; i < count; ++i) {
		const uint8_t *e = r.take(esize);
		uint64_t loc = rd_be(e + f.key_size, f.offset_size);
		IndexEntry ie;
		ie.offset = loc & ((uint64_t(1) << f.offset_bits) - 1);
		ie.archive = uint32_t(loc >> f.offset_bits);
		ie.size = rd_u32le(e + f.key_size + f.offset_size);
		f.entries.emplace_back(key9(e), ie);
	}
	return f;
}

LocalStorage::LocalStorage(const std::string &data_dir) : dir_(data_dir) {
	// Newest file per bucket: names are 2 hex digits of bucket then 8 hex digits of version.
	std::map<int, std::pair<std::string, std::string>> newest;  // bucket -> (version, path)
	std::error_code ec;
	for (auto &de : fs::directory_iterator(data_dir, ec)) {
		std::string n = de.path().filename().string();
		if (n.size() != 14 || de.path().extension() != ".idx") continue;
		int bucket = std::stoi(n.substr(0, 2), nullptr, 16);
		std::string version = n.substr(2, 8);
		auto it = newest.find(bucket);
		if (it == newest.end() || version > it->second.first) newest[bucket] = {version, de.path().string()};
	}
	if (ec) throw NotFoundError("cannot list " + data_dir + ": " + ec.message());
	if (newest.empty()) throw NotFoundError("no .idx files in " + data_dir);
	for (auto &kv : newest) {
		idx_names_.push_back(kv.second.second);
		IndexFile f = IndexFile::parse(read_file(kv.second.second), kv.second.second);
		index_.reserve(index_.size() + f.entries.size());
		for (auto &e : f.entries) {
			if (e.second.offset >> 40 || e.second.archive >> 16) throw FormatError("an index entry past what a row holds in " + kv.second.second);
			Row r;
			r.key = e.first, r.archive = uint16_t(e.second.archive), r.size = e.second.size;
			r.offset_high = uint8_t(e.second.offset >> 32), r.offset_low = uint32_t(e.second.offset);
			index_.push_back(r);
		}
	}
	// the first entry of a key wins
	std::stable_sort(index_.begin(), index_.end(), [](const Row &a, const Row &b) { return a.key < b.key; });
	index_.erase(std::unique(index_.begin(), index_.end(), [](const Row &a, const Row &b) { return a.key == b.key; }), index_.end());
	index_.shrink_to_fit();
}

LocalStorage::~LocalStorage() {
	for (auto &kv : files_) std::fclose(kv.second);
}

std::optional<IndexEntry> LocalStorage::find(const Key9 &k) const {
	auto it = std::lower_bound(index_.begin(), index_.end(), k, [](const Row &r, const Key9 &key) { return r.key < key; });
	if (it == index_.end() || it->key != k) return std::nullopt;
	IndexEntry e;
	e.archive = it->archive, e.offset = uint64_t(it->offset_high) << 32 | it->offset_low, e.size = it->size;
	return e;
}

FILE *LocalStorage::archive(uint32_t n) {
	auto it = files_.find(n);
	if (it != files_.end()) return it->second;
	char name[16];
	std::snprintf(name, sizeof name, "data.%03u", n);
	std::string path = dir_ + "/" + name;
	FILE *f = std::fopen(path.c_str(), "rb");
	if (!f) throw NotFoundError("cannot open archive " + path);
	files_[n] = f;
	return f;
}

static bool seek64(FILE *f, uint64_t off) {
#ifdef _WIN32
	return _fseeki64(f, int64_t(off), SEEK_SET) == 0;
#else
	return fseeko(f, off_t(off), SEEK_SET) == 0;
#endif
}

Bytes LocalStorage::read_blob(const Key9 &k) {
	const std::optional<IndexEntry> e = find(k);
	if (!e) throw NotFoundError("key " + to_hex(k.data(), 9) + " is not in the local index");
	if (e->size < 0x1E) throw FormatError("index entry smaller than the archive header for " + to_hex(k.data(), 9));
	Bytes buf(e->size);
	std::unique_lock<std::mutex> lock(read_lock_);
	FILE *f = archive(e->archive);
	if (!seek64(f, e->offset) || std::fread(buf.data(), 1, buf.size(), f) != buf.size())
		throw FormatError("short read in data." + std::to_string(e->archive) + " at " + std::to_string(e->offset));
	lock.unlock();
	// L3: 16-byte key stored byte-reversed; sources differ on which 9 bytes carry our key.
	uint8_t rev[16];
	for (int i = 0; i < 16; ++i) rev[i] = buf[15 - i];
	bool rev_ok = std::equal(k.begin(), k.end(), rev), plain_ok = std::equal(k.begin(), k.end(), buf.data());
	if (rev_ok) header_key_reversed_matches++;
	if (plain_ok) header_key_plain_matches++;
	// L5: some entries carry an all-zero header with the BLTE blob right behind it.
	if (std::all_of(buf.begin(), buf.begin() + 0x1E, [](uint8_t b) { return b == 0; })) {
		header_zero++;
		return Bytes(buf.begin() + 0x1E, buf.end());
	}
	uint32_t stored_size = rd_u32le(buf.data() + 0x10);
	if (stored_size != e->size)
		throw FormatError("archive header size " + std::to_string(stored_size) + " differs from the index (" + std::to_string(e->size) + ") for " + to_hex(k.data(), 9));
	return Bytes(buf.begin() + 0x1E, buf.end());
}

Bytes LocalStorage::read_raw(const IndexEntry &e, size_t max) {
	std::lock_guard<std::mutex> lock(read_lock_);
	FILE *f = archive(e.archive);
	Bytes buf(std::min<size_t>(e.size, max));
	if (!seek64(f, e.offset) || std::fread(buf.data(), 1, buf.size(), f) != buf.size())
		throw FormatError("short read in data." + std::to_string(e.archive) + " at " + std::to_string(e.offset));
	return buf;
}

}  // namespace sw
