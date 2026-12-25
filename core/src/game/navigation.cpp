#include "navigation.h"

#include <algorithm>
#include <string>

#include "../bytes.h"
#include "record.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

using json::Value;

namespace {

struct Blob {
	const std::vector<uint8_t> &b;
	uint64_t u64(size_t at) const {
		uint64_t v = 0;
		for (int k = 7; k >= 0; --k) v = (v << 8) | b[at + size_t(k)];
		return v;
	}
	uint32_t u32(size_t at) const { return uint32_t(b[at]) | uint32_t(b[at + 1]) << 8 | uint32_t(b[at + 2]) << 16 | uint32_t(b[at + 3]) << 24; }
	uint16_t u16(size_t at) const { return uint16_t(b[at] | b[at + 1] << 8); }
};

}  // namespace

const int NAV_DIRECTIONS[26][3] = {{1, 0, 0},   {1, 1, 0},   {0, 1, 0},  {-1, 1, 0},  {0, 0, 1},  {1, 0, 1},   {1, 1, 1},
								   {0, 1, 1},   {-1, 1, 1},  {1, 0, -1}, {1, 1, -1},  {0, 1, -1}, {-1, 1, -1}, {1, -1, 0},
								   {0, -1, 0},  {-1, -1, 0}, {-1, 0, 0}, {1, -1, 1},  {0, -1, 1}, {-1, -1, 1}, {-1, 0, 1},
								   {0, 0, -1},  {1, -1, -1}, {0, -1, -1}, {-1, -1, -1}, {-1, 0, -1}};

bool decode_nav_cell(const std::vector<uint8_t> &blob, uint32_t id, NavCell &out) {
	out = NavCell{};
	out.id = id;
	out.x = int((id >> 12) & 0xf), out.y = int(id & 0xff), out.level = int(id >> 24);
	out.origin[0] = out.x * 32.0f, out.origin[1] = out.y * 32.0f, out.origin[2] = (out.level - 0x80) * 32.0f;
	const int N = NavCell::SIZE;
	out.free.assign(size_t(N * N), 0);
	out.known.assign(size_t(N * N), 0);
	if (blob.size() < 17 * 8) return false;
	Blob B{blob};
	uint64_t off[18];
	for (size_t k = 0; k < 17; ++k) off[k] = B.u64(k * 8);
	off[17] = blob.size();
	if (off[0] != 168) return false;
	for (size_t k = 0; k < 17; ++k)
		if (off[k] > off[k + 1] || off[k + 1] > blob.size()) return false;
	// Section 10: u64 per 8 m block; bits 36-44 point at a section 11 group (in u16).
	size_t n10 = size_t(off[11] - off[10]) / 8, n11 = size_t(off[12] - off[11]) / 2, n12 = size_t(off[13] - off[12]) / 4,
		   n13 = size_t(off[14] - off[13]) / 4, n15 = size_t(off[16] - off[15]) / 8;
	auto s11 = [&](size_t i) { return B.u16(size_t(off[11]) + i * 2); };
	size_t n14 = size_t(off[15] - off[14]) / 4;
	// W6m: section 14 is a run of records. A header (>= 0x800) holds three list lengths: bits
	// 22-31, 11-21 and 0-10 (links n, exits l1, exits2 l2) and the lists follow (links first). A
	// smaller word is a count c, followed by c link words. Section 10 record r points (bits 20-27)
	// at a record; records 0-63 are the blocks' first regions. A later record is a further region
	// of the block whose record comes last before it in the run (HYPOTHESIS, W6m).
	{
		auto w14 = [&](size_t i) { return B.u32(size_t(off[14]) + i * 4); };
		std::vector<size_t> starts;
		size_t i = 0;
		bool ok = true;
		while (i < n14) {
			starts.push_back(i);
			uint32_t w = w14(i);
			size_t len = w >= 0x800 ? size_t(w & 0x7ff) + size_t(w >> 22) + size_t((w >> 11) & 0x7ff) : size_t(w);
			i += 1 + len;
		}
		ok = i == n14;
		out.links_parsed = ok;
		if (ok) {
			std::vector<int> owner(starts.size(), -1);
			std::vector<size_t> rec_of;
			for (size_t r = 0; r < n10; ++r) {
				size_t p = size_t((B.u64(size_t(off[10]) + r * 8) >> 20) & 0xff);
				auto it = std::lower_bound(starts.begin(), starts.end(), p);
				rec_of.push_back(it != starts.end() && *it == p ? size_t(it - starts.begin()) : size_t(-1));
			}
			for (size_t r = 0; r < 64 && r < n10; ++r)
				if (rec_of[r] != size_t(-1)) owner[rec_of[r]] = int(r);
			std::vector<int> count(64, 0);
			for (size_t r = 0; r < n10; ++r) {
				size_t k = rec_of[r];
				if (k == size_t(-1)) continue;
				int blk = -1;
				if (r < 64) blk = int(r);
				else
					for (size_t q = k; q-- > 0;)
						if (owner[q] >= 0) {
							blk = owner[q];
							break;
						}
				if (blk < 0) continue;
				NavRegion g;
				g.block = blk, g.index = r < 64 ? 0 : ++count[size_t(blk)];
				size_t at = starts[k];
				uint32_t w = w14(at);
				auto take = [&](std::vector<uint32_t> &v, size_t from, size_t n) {
					for (size_t j = 0; j < n; ++j) v.push_back(w14(from + j));
				};
				if (w >= 0x800) {
					size_t n = w & 0x7ff, l1 = w >> 22, l2 = (w >> 11) & 0x7ff;
					g.header = true;
					take(g.links, at + 1, n), take(g.exits, at + 1 + n, l1), take(g.exits2, at + 1 + n + l1, l2);
				} else
					take(g.links, at + 1, w);
				out.regions.push_back(std::move(g));
			}
		}
	}
	for (size_t b = 0; b < 64 && b < n10; ++b) out.block_records.push_back(B.u64(size_t(off[10]) + b * 8));
	for (size_t k = 0; k < n14; ++k) out.section14.push_back(B.u32(size_t(off[14]) + k * 4));
	for (size_t b = 0; b < 64 && b < n10; ++b) {
		// W6h: block index bits 0-1 are the layer (8 m each), 2-3 x, 4-5 y.
		int bx = int(b >> 2) & 3, by = int(b >> 4) & 3, bz = int(b & 3);
		uint64_t rec = B.u64(size_t(off[10]) + b * 8);
		// W6q: a record with nothing above bit 35 (0000000N 000000YY) has no voxel tree; its group
		// field reads 0, which is another block's group. Such blocks stay unknown.
		if ((rec >> 36) == 0) {
			++out.blocks_plain;
			continue;
		}
		size_t g = size_t((rec >> 36) & 0x1ff);
		// W6i: a section 11 group is a child mask followed by one node per set bit.
		size_t gmask = g < n11 ? s11(g) : 0;
		if (g >= n11 || gmask == 0 || gmask > 0xff) {
			++out.blocks_skipped;
			continue;
		}
		++out.blocks;
		size_t slot = 0;
		for (int c = 0; c < 8; ++c) {
			if (!((gmask >> c) & 1)) continue;
			size_t gi = g + 1 + slot++;
			if (gi >= n11) break;
			// Children and entries alike: bit 1 is x, bit 0 is y, bit 2 is the layer.
			int cx = (c >> 1) & 1, cy = c & 1, cz = c >> 2;
			size_t node = s11(gi);
			if (node >= n12) continue;
			size_t at = size_t(off[12]) + node * 4;
			size_t first = B.u16(at), mask = B.u16(at + 2), j = 0;
			for (int e = 0; e < 8; ++e) {
				if (!((mask >> e) & 1)) continue;
				size_t k13 = first + j++;
				if (k13 >= n13) continue;
				size_t pat = B.u32(size_t(off[13]) + k13 * 4) & 0x3fff;
				if (pat >= n15) continue;
				uint64_t t = B.u64(size_t(off[15]) + pat * 8);
				int ex = (e >> 1) & 1, ey = e & 1, ez = e >> 2;
				// W6j: a 2 m cube; its 16 nibbles are 4 x 4 columns (x fastest), each nibble 4
				// voxels of 0.5 m upwards (bit 0 lowest).
				int z = (bz * 4 + cz * 2 + ez) * 4;
				for (int k = 0; k < 16; ++k) {
					int X = bx * 16 + cx * 8 + ex * 4 + (k & 3), Y = by * 16 + cy * 8 + ey * 4 + (k >> 2);
					size_t i = size_t(Y * N + X);
					out.free[i] |= ((t >> (4 * k)) & 15) << z;
					out.known[i] |= uint64_t(15) << z;
				}
			}
		}
	}
	return true;
}

std::vector<float> NavCell::surfaces(size_t column) const {
	std::vector<float> out;
	uint64_t f = free[column], k = known[column];
	for (int v = 1; v < 64; ++v)
		if ((k >> (v - 1) & 1) && (k >> v & 1) && !(f >> (v - 1) & 1) && (f >> v & 1)) out.push_back(origin[2] + float(v) * STEP);
	return out;
}

std::vector<NavCell> navigation_from_record(const Value &scene) {
	std::vector<NavCell> out;
	auto ap = scene.find("ptAIPathData");
	if (!ap || !ap->is_array()) return out;
	for (auto &a : ap->items) {
		auto cd = a.find("m_cellData"), cb = a.find("m_cellBytes");
		if (!cd || !cb || !cd->is_array() || !cb->is_array()) continue;
		for (size_t i = 0; i < cd->items.size() && i < cb->items.size(); ++i) {
			auto idv = cd->items[i].find("m_cellId");
			auto data = cb->items[i].find("m_data");
			if (!idv || !data || !data->is_array()) continue;
			std::vector<uint8_t> b;
			b.reserve(data->items.size());
			for (auto &x : data->items) b.push_back(uint8_t(x.num));
			NavCell c;
			if (decode_nav_cell(b, uint32_t(idv->num), c)) out.push_back(std::move(c));
		}
	}
	return out;
}

std::vector<NavCell> load_navigation(SnoStore &store, const TypeDefs &defs, int32_t scene) {
	auto rec = store.record(scene);
	if (!rec) throw FormatError("SNO " + std::to_string(scene) + " is not in the storage");
	RecordReader rr(defs);
	auto payload = store.try_read(Part::Payload, scene);
	rr.external = payload ? &*payload : nullptr;
	Value s = rr.read_record(*rec, store.record_format_hash(scene));
	rr.external = nullptr;
	return navigation_from_record(s);
}

}  // namespace sw::game
