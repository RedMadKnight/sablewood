#include "nav_store.h"

#include "condition.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <type_traits>

namespace sw::game {

namespace {

namespace fs = std::filesystem;
const char *const ENDING = ".navz";
const char *const WRITING = ".navz.tmp";
const uint32_t MARK = 0x564e5753;   // "SWNV"

uint64_t fnv(const void *p, size_t n, uint64_t h = 14695981039346656037ull) {
	auto b = static_cast<const uint8_t *>(p);
	for (size_t i = 0; i < n; ++i) h = (h ^ b[i]) * 1099511628211ull;
	return h;
}

fs::path path_of(const std::string &utf8) { return fs::u8path(utf8); }

bool ends(const std::string &s, const std::string &with) { return s.size() >= with.size() && s.compare(s.size() - with.size(), with.size(), with) == 0; }

struct Out {
	std::vector<uint8_t> b;
	void raw(const void *p, size_t n) {
		auto c = static_cast<const uint8_t *>(p);
		if (n) b.insert(b.end(), c, c + n);
	}
	template <class T> void one(const T &v) {
		static_assert(std::is_arithmetic_v<T>);
		raw(&v, sizeof v);
	}
	template <class T> void many(const std::vector<T> &v) {
		static_assert(std::is_arithmetic_v<T>);
		one(uint64_t(v.size())), raw(v.data(), v.size() * sizeof(T));
	}
};

struct In {
	const uint8_t *p, *end;
	bool good = true;
	bool raw(void *to, size_t n) {
		if (!good || n > size_t(end - p)) return good = false;
		if (n) std::memcpy(to, p, n);
		p += n;
		return true;
	}
	template <class T> void one(T &v) { raw(&v, sizeof v); }
	// how many of `each` bytes at the least follow
	size_t count(size_t each) {
		uint64_t n = 0;
		one(n);
		if (good && n > uint64_t(end - p) / each) good = false;
		return good ? size_t(n) : 0;
	}
	template <class T> void many(std::vector<T> &v) {
		v.resize(count(sizeof(T)));
		raw(v.data(), v.size() * sizeof(T));
	}
};

void put_chunk(Out &o, const NavChunk &c) {
	o.one(c.scene);
	for (float v : c.position) o.one(v);
	for (float v : c.rotation) o.one(v);
	o.one(int32_t(c.mask_w)), o.one(int32_t(c.mask_h)), o.one(c.mask_size), o.one(c.mask_size_y), o.one(c.mask_open), o.one(uint8_t(c.tile ? 1 : 0));
	o.many(c.mask);
}

bool alike(const NavChunk &a, const NavChunk &b) {
	Out x, y;
	put_chunk(x, a), put_chunk(y, b);
	return x.b == y.b;
}

}  // namespace

std::vector<uint8_t> nav_part_bytes(const NavPieces::Kept &k) {
	Out o;
	put_chunk(o, k.chunk);
	o.one(uint64_t(k.conditions.size()));
	for (auto &c : k.conditions) o.many(condition_told(c.first)), o.one(uint8_t(c.second));   // (an id of two conditions is this process' own)
	for (size_t n : {k.obstacles, k.blockers, k.passages, k.skipped, k.piece.floor_voxels}) o.one(uint64_t(n));
	const NavPiece &p = k.piece;
	o.many(p.keys), o.many(p.from);
	// a kind of value at a time: they pack to a sixth so
	o.one(uint64_t(p.levels.size()));
	for (auto &l : p.levels) o.one(int32_t(l.level));
	for (auto &l : p.levels) o.one(l.free);
	for (auto &l : p.levels) o.one(l.known);
	for (auto &l : p.levels) o.one(l.forced);
	for (auto &l : p.levels) o.one(l.guess);
	o.many(p.closed);
	o.one(uint64_t(p.obstacle_flags.size()));
	for (auto &f : p.obstacle_flags) o.one(f.first), o.one(uint64_t(f.second));
	o.one(uint64_t(p.links.size()));
	for (auto &l : p.links) {
		o.one(int32_t(l.kind)), o.one(l.actor), o.one(l.radius), o.one(uint64_t(l.way.size()));
		for (auto &w : l.way)
			for (float v : w) o.one(v);
	}
	o.one(uint64_t(p.doors.size()));
	for (auto &d : p.doors) {
		for (auto *a : {&d.center, &d.extent, &d.position, &d.scale, &d.chunk})
			for (float v : *a) o.one(v);
		for (auto *a : {&d.rotation, &d.chunk_rotation})
			for (float v : *a) o.one(v);
	}
	o.one(uint8_t(p.heights ? 1 : 0));
	if (p.heights) o.many(p.heights->places), o.many(p.heights->off);
	return std::move(o.b);
}

std::shared_ptr<const NavPieces::Kept> nav_part_of(const uint8_t *data, size_t size) {
	In i{data, data + size};
	auto k = std::make_shared<NavPieces::Kept>();
	NavChunk &c = k->chunk;
	int32_t w = 0, h = 0;
	i.one(c.scene);
	for (float &v : c.position) i.one(v);
	for (float &v : c.rotation) i.one(v);
	i.one(w), i.one(h), i.one(c.mask_size), i.one(c.mask_size_y), i.one(c.mask_open);
	uint8_t tile = 0;
	i.one(tile), c.tile = tile != 0;
	c.mask_w = w, c.mask_h = h;
	i.many(c.mask);
	for (size_t n = i.count(9); n-- > 0 && i.good;) {
		std::vector<int32_t> told;
		uint8_t holds = 0;
		i.many(told), i.one(holds);
		const int32_t id = i.good ? condition_from(told) : 0;
		if (id <= 0) i.good = false;
		else k->conditions[id] = holds != 0;
	}
	NavPiece &p = k->piece;
	for (size_t *to : {&k->obstacles, &k->blockers, &k->passages, &k->skipped, &p.floor_voxels}) {
		uint64_t n = 0;
		i.one(n);
		*to = size_t(n);
	}
	i.many(p.keys), i.many(p.from);
	p.levels.resize(i.count(36));
	for (auto &l : p.levels) {
		int32_t v = 0;
		i.one(v);
		l.level = v;
	}
	for (auto &l : p.levels) i.one(l.free);
	for (auto &l : p.levels) i.one(l.known);
	for (auto &l : p.levels) i.one(l.forced);
	for (auto &l : p.levels) i.one(l.guess);
	i.many(p.closed);
	for (size_t n = i.count(12); n-- > 0 && i.good;) {
		uint32_t f = 0;
		uint64_t of = 0;
		i.one(f), i.one(of);
		p.obstacle_flags[f] = size_t(of);
	}
	p.links.resize(i.count(20));
	for (auto &l : p.links) {
		int32_t kind = 0;
		i.one(kind), i.one(l.actor), i.one(l.radius);
		l.kind = kind;
		l.way.resize(i.count(12));
		for (auto &at : l.way)
			for (float &v : at) i.one(v);
	}
	p.doors.resize(i.count(92));
	for (auto &d : p.doors) {
		for (auto *a : {&d.center, &d.extent, &d.position, &d.scale, &d.chunk})
			for (float &v : *a) i.one(v);
		for (auto *a : {&d.rotation, &d.chunk_rotation})
			for (float &v : *a) i.one(v);
	}
	uint8_t has = 0;
	i.one(has);
	if (has) {
		auto hs = std::make_shared<NavHeights>();
		i.many(hs->places), i.many(hs->off);
		if (hs->places.size() != hs->off.size()) return nullptr;
		p.heights = std::move(hs);
	}
	if (!i.good || i.p != i.end) return nullptr;
	// what add_piece goes by
	if (p.from.size() != p.keys.size() + 1 || p.from.front() != 0 || p.from.back() != p.levels.size() || !std::is_sorted(p.from.begin(), p.from.end())) return nullptr;
	return k;
}

std::string NavStore::file(const NavChunk &c) const {
	Out o;
	put_chunk(o, c);
	o.one(scenes_as);
	char n[64];
	std::snprintf(n, sizeof n, "%d_%016llx", int(c.scene), static_cast<unsigned long long>(fnv(o.b.data(), o.b.size())));
	return n + std::string(ENDING);
}

bool NavStore::has(const NavChunk &c) const {
	std::error_code no;
	return !folder.empty() && fs::is_regular_file(path_of(folder) / file(c), no);
}

// A file: MARK, revision, scenes_as, the body's bytes unpacked, those packed, their sum; the body.
std::shared_ptr<const NavPieces::Kept> NavStore::read(const NavChunk &c, std::string *why) const {
	auto refuse = [&](const char *what) {
		if (why) *why = what;
		return std::shared_ptr<const NavPieces::Kept>();
	};
	if (folder.empty()) return nullptr;
	try {
		const fs::path at = path_of(folder) / file(c);
		std::ifstream f(at, std::ios::binary);
		if (!f) {
			// (the name goes by the place, mask and layers: another's of the same scene is told of)
			std::error_code no;
			const std::string scene = std::to_string(c.scene) + "_";
			if (why)
				for (fs::directory_iterator d(path_of(folder), no), end; !no && d != end; d.increment(no))
					if (d->path().filename().u8string().compare(0, scene.size(), scene) == 0) return refuse("another place, mask or layers");
			return nullptr;
		}
		std::error_code none;
		const uint64_t size = fs::file_size(at, none);
		if (none || size > (uint64_t(1) << 28)) return refuse("its size");   // ours: a part is some 4 MB, packed less than one
		std::vector<uint8_t> all(static_cast<size_t>(size));
		f.read(reinterpret_cast<char *>(all.data()), std::streamsize(size));
		if (uint64_t(f.gcount()) != size) return refuse("not read to its end");
		f.close();
		In i{all.data(), all.data() + all.size()};
		uint32_t mark = 0, revision = 0;
		uint64_t as = 0, whole = 0, packed = 0, sum = 0;
		i.one(mark), i.one(revision), i.one(as), i.one(whole), i.one(packed), i.one(sum);
		if (!i.good || mark != MARK) return refuse("not such a file");
		const bool former = NAV_STORE_BEFORE > 0 && revision >= NAV_STORE_BEFORE && revision < NAV_STORE_REVISION;
		if (revision != NAV_STORE_REVISION && !(former && stands_as_before)) return refuse("another revision");
		if (as != scenes_as) return refuse("other layers of the scenes");
		if (packed != uint64_t(i.end - i.p) || fnv(i.p, size_t(packed)) != sum) return refuse("cut or damaged");
		if (whole > (uint64_t(1) << 28)) return refuse("its size unpacked");   // ours: a part is some 4 MB
		std::shared_ptr<const NavPieces::Kept> k;
		if (unpack) {
			auto body = unpack(i.p, size_t(packed), size_t(whole));
			if (body.size() == whole) k = nav_part_of(body.data(), body.size());
		} else if (whole == packed) k = nav_part_of(i.p, size_t(packed));
		if (!k) return refuse("not unpacked or not whole");
		if (!alike(k->chunk, c)) return refuse("another place or mask");
		if (former) {
			if (!stands_as_before(c.scene)) return refuse("another revision");
			std::fstream mark_anew(at, std::ios::binary | std::ios::in | std::ios::out);   // (asked once; not written: asked again)
			mark_anew.seekp(sizeof mark);
			mark_anew.write(reinterpret_cast<const char *>(&NAV_STORE_REVISION), sizeof NAV_STORE_REVISION);
		}
		std::error_code no;   // used now (trim)
		fs::last_write_time(at, fs::file_time_type::clock::now(), no);
		return k;
	} catch (const std::exception &) {
		return refuse("not read");
	}
}

bool NavStore::write(const NavPieces::Kept &k) const {
	if (folder.empty() || k.layers) return false;
	try {
		auto body = nav_part_bytes(k);
		const uint64_t whole = body.size();
		if (pack) body = pack(body);
		if (body.empty()) return false;
		Out o;
		o.one(MARK), o.one(NAV_STORE_REVISION), o.one(scenes_as), o.one(whole), o.one(uint64_t(body.size())), o.one(fnv(body.data(), body.size()));
		const fs::path in = path_of(folder), to = in / file(k.chunk);
		fs::path tmp = to;
		tmp += ".tmp";
		std::error_code no;
		fs::create_directories(in, no);
		{
			std::ofstream f(tmp, std::ios::binary | std::ios::trunc);
			f.write(reinterpret_cast<const char *>(o.b.data()), std::streamsize(o.b.size()));
			f.write(reinterpret_cast<const char *>(body.data()), std::streamsize(body.size()));
			f.close();
			if (!f) {
				fs::remove(tmp, no);
				return false;
			}
		}
		fs::rename(tmp, to, no);
		if (!no) return true;
		fs::remove(tmp, no);
	} catch (const std::exception &) {
	}
	return false;
}

uint64_t NavStore::trim(uint64_t most) const {
	if (folder.empty()) return 0;
	struct File {
		fs::file_time_type used;
		uint64_t size;
		fs::path at;
	};
	std::vector<File> all;
	uint64_t sum = 0;
	try {
		std::error_code no;
		for (auto &d : fs::directory_iterator(path_of(folder).parent_path(), no)) {
			if (d.is_symlink(no) || !d.is_directory(no)) continue;
			for (auto &f : fs::directory_iterator(d.path(), no)) {
				if (f.is_symlink(no) || !f.is_regular_file(no)) continue;
				const std::string n = f.path().filename().string();
				if (ends(n, WRITING)) fs::remove(f.path(), no);   // (written and trimmed by one thread)
				else if (ends(n, ENDING)) all.push_back({f.last_write_time(no), uint64_t(f.file_size(no)), f.path()}), sum += all.back().size;
			}
		}
		std::sort(all.begin(), all.end(), [](const File &a, const File &b) { return a.used < b.used; });
		for (auto &f : all) {
			if (sum <= most) break;
			if (fs::remove(f.at, no)) sum -= f.size;
		}
	} catch (const std::exception &) {
	}
	return sum;
}

}  // namespace sw::game
