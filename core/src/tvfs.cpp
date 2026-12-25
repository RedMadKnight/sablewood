#include "tvfs.h"

namespace sw {

namespace {

// T2: bytes needed to store an offset into a table of the given size.
size_t offset_width(uint32_t table_size) {
	if (table_size > 0xFFFFFF) return 4;
	if (table_size > 0xFFFF) return 3;
	if (table_size > 0xFF) return 2;
	return 1;
}

struct Walker {
	const Bytes &d;
	TvfsHeader h;
	size_t cft_width;
	const std::function<void(TvfsFile &&)> &sink;

	[[noreturn]] void fail(const std::string &msg, size_t at) const {
		throw FormatError("TVFS: " + msg + " at offset " + std::to_string(at));
	}

	void file(const std::string &path, uint32_t vfs_rel) {
		size_t at = size_t(h.vfs_offset) + vfs_rel;
		size_t vfs_end = size_t(h.vfs_offset) + h.vfs_size;
		if (at >= vfs_end) fail("VFS entry outside its table", at);
		Reader r(d.data(), vfs_end, "TVFS VFS table");
		r.seek(at);
		uint8_t spans = r.u8();
		if (spans == 0 || spans > 224) return;  // T4: other markers (deleted, inline, link) carry no storage file
		TvfsFile f;
		f.path = path;
		for (uint8_t i = 0; i < spans; ++i) {
			TvfsSpan s;
			s.content_offset = r.u32be();
			s.content_size = r.u32be();
			size_t cft_rel = size_t(r.be(cft_width));
			size_t cft_at = size_t(h.cft_offset) + cft_rel;
			if (cft_rel + h.ekey_size > h.cft_size) fail("container entry outside its table", cft_at);
			s.ekey = key9(d.data() + cft_at);
			f.spans.push_back(s);
		}
		sink(std::move(f));
	}

	// T3: one level of the path table, from `p` to `end`, under `prefix`.
	void level(size_t p, size_t end, const std::string &prefix, int depth) {
		if (depth > 64) fail("path table nested too deep", p);
		std::string path = prefix;
		while (p < end) {
			bool pre = false, post = false;
			std::string name;
			if (d[p] == 0) pre = true, ++p;
			if (p < end && d[p] != 0xFF) {
				size_t len = d[p];
				if (p + 1 + len > end) fail("name runs past its folder", p);
				name.assign(reinterpret_cast<const char *>(d.data() + p + 1), len);
				p += 1 + len;
			}
			if (p < end && d[p] == 0) post = true, ++p;
			bool has_value = false;
			uint32_t value = 0;
			if (p < end) {
				if (d[p] == 0xFF) {
					if (p + 5 > end) fail("node value runs past its folder", p);
					value = rd_u32be(d.data() + p + 1);
					has_value = true;
					p += 5;
				} else {
					post = true;  // a name follows directly: implied separator
				}
			}
			if (pre && !path.empty() && path.back() != '/') path += '/';
			path += name;
			if (post && !path.empty() && path.back() != '/') path += '/';
			if (has_value) {
				if (value & 0x80000000u) {
					size_t len = value & 0x7FFFFFFF;  // includes the 4 value bytes
					if (len < 4 || p + len - 4 > end) fail("folder size out of range", p);
					level(p, p + len - 4, path, depth + 1);
					p += len - 4;
				} else {
					file(path, value);
				}
				path = prefix;  // the next sibling starts again from the folder's path
			}
		}
	}
};

}  // namespace

TvfsHeader tvfs_parse(const Bytes &data, const std::function<void(TvfsFile &&)> &sink) {
	Reader r(data, "TVFS");
	if (data.size() < 0x26 || std::memcmp(data.data(), "TVFS", 4) != 0) r.fail("missing TVFS signature", 0);
	r.skip(4);
	TvfsHeader h;
	h.version = r.u8();
	h.header_size = r.u8();
	h.ekey_size = r.u8();
	h.pkey_size = r.u8();
	h.flags = r.u32be();
	h.path_offset = r.u32be();
	h.path_size = r.u32be();
	h.vfs_offset = r.u32be();
	h.vfs_size = r.u32be();
	h.cft_offset = r.u32be();
	h.cft_size = r.u32be();
	h.max_depth = r.u16be();
	if (h.flags & 2) {
		h.espec_offset = r.u32be();
		h.espec_size = r.u32be();
	}
	if (h.version != 1) r.fail("version " + std::to_string(h.version), 4);
	if (h.ekey_size != 9) r.fail("EKey size " + std::to_string(h.ekey_size) + ", expected 9", 6);
	auto in = [&](uint32_t off, uint32_t size) { return uint64_t(off) + size <= data.size(); };
	if (!in(h.path_offset, h.path_size) || !in(h.vfs_offset, h.vfs_size) || !in(h.cft_offset, h.cft_size))
		r.fail("a table lies outside the file", 0x0C);
	Walker w{data, h, offset_width(h.cft_size), sink};
	w.level(h.path_offset, size_t(h.path_offset) + h.path_size, "", 0);
	return h;
}

}  // namespace sw
