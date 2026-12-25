// Readers of the game's helper tables outside the SNO groups (docs/11_loadlists.md and
// docs/11_helper_tables.md). Header-only, used by swsurvey and game/dungeon.h. All little-endian.
#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include "../bytes.h"

namespace sw::tables {

inline uint32_t u32_at(const Bytes &b, size_t off) {
	if (off + 4 > b.size()) throw FormatError("table: read past the end at " + std::to_string(off));
	return uint32_t(b[off]) | uint32_t(b[off + 1]) << 8 | uint32_t(b[off + 2]) << 16 | uint32_t(b[off + 3]) << 24;
}
inline int32_t i32_at(const Bytes &b, size_t off) { return int32_t(u32_at(b, off)); }
inline uint64_t u64_at(const Bytes &b, size_t off) { return uint64_t(u32_at(b, off)) | uint64_t(u32_at(b, off + 4)) << 32; }

struct SnoRef {
	int32_t group = 0, id = 0;
};

// DT1-DT3: base/DependencyTable[_<locale>].dat. No signature.
//   u32 N; N x {i32 group, i32 sno, u32 count, u32 first}; u32 M; M x {i32 group, i32 sno}.
// Entry k depends on refs[first .. first+count). Ranges may be shared between entries.
struct DependencyTable {
	struct Entry {
		SnoRef sno;
		uint32_t count = 0, first = 0;
	};
	std::vector<Entry> entries;
	std::vector<SnoRef> refs;

	static DependencyTable parse(const Bytes &b) {
		DependencyTable t;
		uint32_t n = u32_at(b, 0);
		if (4 + uint64_t(n) * 16 + 4 > b.size()) throw FormatError("dependency table: entry count too large");
		t.entries.resize(n);
		for (uint32_t k = 0; k < n; ++k) {
			size_t o = 4 + size_t(k) * 16;
			t.entries[k] = {{i32_at(b, o), i32_at(b, o + 4)}, u32_at(b, o + 8), u32_at(b, o + 12)};
		}
		size_t p = 4 + size_t(n) * 16;
		uint32_t m = u32_at(b, p);
		if (p + 4 + uint64_t(m) * 8 != b.size()) throw FormatError("dependency table: size does not match the counts");
		t.refs.resize(m);
		for (uint32_t k = 0; k < m; ++k) t.refs[k] = {i32_at(b, p + 4 + size_t(k) * 8), i32_at(b, p + 8 + size_t(k) * 8)};
		for (auto &e : t.entries)
			if (uint64_t(e.first) + e.count > m) throw FormatError("dependency table: range past the end");
		return t;
	}
};

// F4: base/EncryptedSNOs.dat. u32 0x4CBF334D, u32 count, count x {i32 group, i32 sno, u64 key name}.
struct EncryptedSnos {
	struct Entry {
		SnoRef sno;
		uint64_t key = 0;
	};
	std::vector<Entry> entries;
	static constexpr uint32_t SIGNATURE = 0x4CBF334D;
	static EncryptedSnos parse(const Bytes &b) {
		if (u32_at(b, 0) != SIGNATURE) throw FormatError("EncryptedSNOs: bad signature");
		uint32_t n = u32_at(b, 4);
		if (8 + uint64_t(n) * 16 != b.size()) throw FormatError("EncryptedSNOs: size does not match the count");
		EncryptedSnos t;
		t.entries.resize(n);
		for (uint32_t k = 0; k < n; ++k) {
			size_t o = 8 + size_t(k) * 16;
			t.entries[k] = {{i32_at(b, o), i32_at(b, o + 4)}, u64_at(b, o + 8)};
		}
		return t;
	}
};

// F7: base/CoreTOCReplacedSnosMapping.dat. u32 0xABBA0003, u32 count,
// count x {i32 group, i32 sno, u64 value, i32 (-1), i32 (0)}.
struct ReplacedSnos {
	struct Entry {
		SnoRef sno;
		uint64_t value = 0;
		int32_t a = 0, b = 0;
	};
	std::vector<Entry> entries;
	static ReplacedSnos parse(const Bytes &b) {
		if (u32_at(b, 0) != 0xABBA0003) throw FormatError("ReplacedSnosMapping: bad signature");
		uint32_t n = u32_at(b, 4);
		if (8 + uint64_t(n) * 24 != b.size()) throw FormatError("ReplacedSnosMapping: size does not match the count");
		ReplacedSnos t;
		t.entries.resize(n);
		for (uint32_t k = 0; k < n; ++k) {
			size_t o = 8 + size_t(k) * 24;
			t.entries[k] = {{i32_at(b, o), i32_at(b, o + 4)}, u64_at(b, o + 8), i32_at(b, o + 16), i32_at(b, o + 20)};
		}
		return t;
	}
};

// F8: base/GlobalSNO.dat. u32 0xAAAC011B, then {i32 (-1 mostly), i32 group, i32 sno} to the end.
struct GlobalSnos {
	struct Entry {
		int32_t first = 0;
		SnoRef sno;
	};
	std::vector<Entry> entries;
	static GlobalSnos parse(const Bytes &b) {
		if (u32_at(b, 0) != 0xAAAC011B) throw FormatError("GlobalSNO: bad signature");
		if ((b.size() - 4) % 12) throw FormatError("GlobalSNO: size is not 4 + 12n");
		GlobalSnos t;
		for (size_t o = 4; o < b.size(); o += 12) t.entries.push_back({i32_at(b, o), {i32_at(b, o + 4), i32_at(b, o + 8)}});
		return t;
	}
};

// F3: package manifests `base`, `<locale>.base|speech|text`. u32 0xEAF1FE90;
// u32 n, n x u32 meta ids; u32 n, n x {u32 id, u32 child index}; u32 n, n x {u32 id, u32 flags};
// then (in `base` only) u32 n, n x u32 values.
struct PackageManifest {
	std::vector<int32_t> meta;
	std::vector<std::pair<int32_t, uint32_t>> children, payloads;
	std::vector<uint32_t> tail;
	static constexpr uint32_t SIGNATURE = 0xEAF1FE90;
	static PackageManifest parse(const Bytes &b) {
		if (u32_at(b, 0) != SIGNATURE) throw FormatError("package manifest: bad signature");
		PackageManifest t;
		size_t p = 4;
		uint32_t n = u32_at(b, p);
		p += 4;
		for (uint32_t k = 0; k < n; ++k, p += 4) t.meta.push_back(i32_at(b, p));
		for (auto *v : {&t.children, &t.payloads}) {
			n = u32_at(b, p);
			p += 4;
			for (uint32_t k = 0; k < n; ++k, p += 8) v->push_back({i32_at(b, p), u32_at(b, p + 4)});
		}
		if (p < b.size()) {
			n = u32_at(b, p);
			p += 4;
			for (uint32_t k = 0; k < n; ++k, p += 4) t.tail.push_back(u32_at(b, p));
		}
		if (p != b.size()) throw FormatError("package manifest: " + std::to_string(b.size() - p) + " bytes left over");
		return t;
	}
};

}  // namespace sw::tables
