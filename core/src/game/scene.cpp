#include "scene.h"
#include "pathfind.h"
#include "condition.h"

#include <algorithm>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <cmath>
#include <unordered_map>
#include <unordered_set>

#include "../bcn.h"
#include "../bytes.h"
#include "appearance.h"
#include "record.h"
#include "sno_store.h"
#include "texture.h"
#include "types.h"

namespace sw::game {

using json::Value;

namespace {

int32_t sno_of(const Value *v) {
	if (!v || v->is_null()) return -1;
	if (v->is_object()) {
		auto s = v->find("sno");
		return s ? int32_t(s->as_int(-1)) : -1;
	}
	return int32_t(v->as_int(-1));
}

std::array<float, 3> vec3(const Value *v, std::array<float, 3> def) {
	if (!v || !v->is_array() || v->items.size() < 3) return def;
	return {float(v->items[0].num), float(v->items[1].num), float(v->items[2].num)};
}

// PRTransform {q {x,y,z,w}, wp [3]}
void transform_of(const Value *t, std::array<float, 3> &p, std::array<float, 4> &q) {
	if (!t) return;
	p = vec3(t->find("wp"), p);
	if (auto r = t->find("q"); r && r->is_object()) {
		const char *k[] = {"x", "y", "z", "w"};
		for (int i = 0; i < 4; ++i)
			if (auto c = r->find(k[i])) q[size_t(i)] = float(c->num);
	}
}

}  // namespace

SceneTerrain terrain_of(const Value &hf, const Value &marker, const Bytes &payload) {
	SceneTerrain t;
	transform_of(marker.find("transform"), t.position, t.rotation);
	auto sc = vec3(marker.find("vecScale"), {0, 0, 0});
	t.size_x = sc[0], t.size_y = sc[1];
	if (auto d = hf.find("nHeightSampleDensity")) t.density = int(d->as_int());
	if (auto ty = marker.find("eType")) t.water = ty->as_int() == 9;
	// W4c: a water surface's height texels do not read as terrain heights (values up to 1.6e7);
	// it is drawn flat at the marker's height, so only its grid size is taken.
	t.material = sno_of(hf.find("snoBaseMaterial"));
	auto tex = hf.find("arAtlasTextures");
	auto lines = hf.find("arLines");
	if (!tex || !tex->is_array() || !lines || !lines->is_array() || lines->items.empty()) return t;
	// Section sizes: each line is one row of sections, the same heights across a line.
	std::vector<int> row_h, col_w;
	for (auto &l : lines->items) {
		auto secs = l.find("arSections");
		if (!secs || !secs->is_array() || secs->items.empty()) return t;
		row_h.push_back(int(secs->items[0].find("nHeight") ? secs->items[0].find("nHeight")->as_int() : 0));
		if (col_w.empty())
			for (auto &sct : secs->items) col_w.push_back(int(sct.find("nWidth") ? sct.find("nWidth")->as_int() : 0));
	}
	int cells_x = 0, cells_y = 0;
	for (int w : col_w) cells_x += w;
	for (int h : row_h) cells_y += h;
	t.samples_x = cells_x + 1, t.samples_y = cells_y + 1;
	t.raw.assign(size_t(t.samples_x) * size_t(t.samples_y), 0);
	// W4b: each section has its own baked layers; the field's list holds each material once.
	auto palette_of = [&](const Value &sec) {
		std::vector<int> ids;
		if (auto bl = sec.find("arBakedLayers"); bl && bl->is_array())
			for (auto &x : bl->items) {
				int32_t m = sno_of(&x);
				auto it = std::find(t.layers.begin(), t.layers.end(), m);
				if (it == t.layers.end()) t.layers.push_back(m), it = t.layers.end() - 1;
				ids.push_back(int(it - t.layers.begin()));
			}
		return ids;
	};
	for (auto &l : lines->items)
		if (auto secs = l.find("arSections"); secs && secs->is_array())
			for (auto &sct : secs->items) palette_of(sct);
	int y0 = 0;
	for (size_t li = 0; li < lines->items.size(); ++li) {
		auto &secs = lines->items[li].find("arSections")->items;
		// A section's place is the sum of the widths before it, whether those have heights or not:
		// one without a height texture (nTextureIndex -1, flat: W4f) kept its place empty, and the
		// sections after it in the line must not move into it (they were drawn one section to the
		// left: a 5 m pit under the prologue's fleeing horse).
		int next_x = 0;
		for (size_t si = 0; si < secs.size() && si < col_w.size(); ++si) {
			const int x0 = next_x;
			next_x += col_w[si];
			auto info = secs[si].find("tBakedHeightTextureInfo");
			if (!info) continue;
			int ti = int(info->find("nTextureIndex") ? info->find("nTextureIndex")->as_int(-1) : -1);
			int xo = int(info->find("nXOffset") ? info->find("nXOffset")->as_int() : 0);
			// The last section of a row and column also gives the closing sample.
			const int nx = col_w[si] + (si + 1 == col_w.size() ? 1 : 0), ny = row_h[li] + (li + 1 == row_h.size() ? 1 : 0);
			// W4f: a section without a height texture is flat, at its nMinHeight (= nMaxHeight), 16 bits with a sign.
			// (Left at 0 it stood as a block 17 m high in the middle of a canyon's floor.)
			if (auto low = secs[si].find("nMinHeight"); ti < 0 && low && !t.water) {
				const float flat = float(int16_t(uint16_t(low->as_int())));
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x) t.raw[size_t(y0 + y) * size_t(t.samples_x) + size_t(x0 + x)] = flat;
			}
			if (ti < 0 || size_t(ti) >= tex->items.size() || t.water) continue;
			auto &tx = tex->items[size_t(ti)];
			// W4c: heights are format 0 (4 bytes a texel); other formats (e.g. 42 on water) are not read.
			if (auto f = tx.find("eFormat"); f && f->as_int() != 0) continue;
			int aw = int(tx.find("nWidth")->as_int()), ah = int(tx.find("nHeight")->as_int());
			auto texels = tx.find("arTexels");
			int64_t off = texels && texels->find("external_offset") ? texels->find("external_offset")->as_int() : -1;
			if (off < 0 || size_t(off) + size_t(aw) * size_t(ah) * 4 > payload.size()) continue;
			for (int y = 0; y < ny; ++y)
				for (int x = 0; x < nx; ++x) {
					int ax = xo + terrain_border + x, ay = terrain_border + y;
					if (ax >= aw || ay >= ah) continue;
					uint32_t v = rd_u32le(payload.data() + off + (size_t(ay) * size_t(aw) + size_t(ax)) * 4);
					// W4a: 24 bits are the height; the top byte is 0 but for a few samples (0xF0), which read whole stood 157 km high
					t.raw[size_t(y0 + y) * size_t(t.samples_x) + size_t(x0 + x)] = float(int64_t(v & 0xFFFFFF) - 0x800000) / 256.0f;
				}
		}
		y0 += row_h[li];
	}
	// W4e: the triangles the game draws (tIndicesInfo into arIndices, 16-bit). A section's vertices
	// are its samples in rows of 33 (a section is at most 32 cells wide; a narrower one keeps the
	// row length: measured on sections 10, 18 and 32 wide); a field leaves out the cells outside its
	// outline (a building's floor: 321 of the inn's 768 cells). Kept only when every section's list
	// reads as triangles inside one cell each; otherwise the whole grid is drawn, as before.
	// A water surface the same: its sections over dry ground have no triangles at all (the snakes' den, 402938: a
	// 32 m sheet 3.5 m over the arena has water in part of its sections only, and hid the whole fight).
	if (auto ia = hf.find("arIndices"); ia) {
		int64_t ioff = ia->find("external_offset") ? ia->find("external_offset")->as_int(-1) : -1;
		int64_t isize = ia->find("external_size") ? ia->find("external_size")->as_int(0) : 0;
		bool ok = ioff >= 0 && isize > 0 && size_t(ioff + isize) <= payload.size();
		std::vector<uint32_t> tris;
		const int ROW = 33;
		int sy0 = 0;
		for (size_t li = 0; ok && li < lines->items.size(); ++li) {
			auto &secs = lines->items[li].find("arSections")->items;
			int sx0 = 0;
			for (size_t si = 0; ok && si < secs.size() && si < col_w.size(); ++si) {
				const int w = col_w[si], h = row_h[li];
				auto info = secs[si].find("tIndicesInfo");
				int64_t first = info && info->find("nIndexOffset") ? info->find("nIndexOffset")->as_int(-1) : -1;
				int64_t count = info && info->find("nIndexCount") ? info->find("nIndexCount")->as_int(0) : 0;
				// no list of its own (-1) and two triangles for every cell: drawn whole, by a list all such sections share.
				// (Read as an error, one such section filled every hole of the field: a false floor beside the ways.)
				if (first == -1 && count == int64_t(w) * h * 6) {
					for (int y = 0; y < h; ++y)
						for (int x = 0; x < w; ++x) {
							const uint32_t v = uint32_t((sy0 + y) * t.samples_x + sx0 + x), up = uint32_t(t.samples_x);
							for (uint32_t c : {v, v + 1, v + up, v + 1, v + up + 1, v + up}) tris.push_back(c);
						}
					sx0 += w;
					continue;
				}
				if (first < 0 || count % 3 != 0 || (first + count) * 2 > isize) {
					ok = false;
					break;
				}
				for (int64_t k = 0; ok && k < count; k += 3) {
					int vx[3], vy[3];
					for (int c = 0; c < 3; ++c) {
						const uint8_t *q = payload.data() + ioff + (first + k + c) * 2;
						int v = int(q[0]) | (int(q[1]) << 8);
						vx[c] = v % ROW, vy[c] = v / ROW;
						if (vx[c] > w || vy[c] > h) ok = false;
					}
					int dx = std::max({vx[0], vx[1], vx[2]}) - std::min({vx[0], vx[1], vx[2]});
					int dy = std::max({vy[0], vy[1], vy[2]}) - std::min({vy[0], vy[1], vy[2]});
					if (dx != 1 || dy != 1) ok = false;
					for (int c = 0; ok && c < 3; ++c) tris.push_back(uint32_t((sy0 + vy[c]) * t.samples_x + sx0 + vx[c]));
				}
				sx0 += w;
			}
			sy0 += row_h[li];
		}
		if (ok) t.triangles = std::move(tris), t.has_triangles = true;
	}
	// W4c2: where a water's two foams lie (tBakedFoamMaskTextureInfo): one picture of blocks for all the sections, laid as the
	// ground's masks are (border 4 texels, 4 texels a cell). A section without one stays 0: no foam.
	if (t.water) {
		std::map<int, std::vector<uint8_t>> pictures;   // texture index -> its RGBA, empty when it cannot be read
		std::map<int, std::pair<int, int>> sizes;
		auto picture = [&](int ti) -> const std::vector<uint8_t> & {
			auto [it, fresh] = pictures.try_emplace(ti);
			if (!fresh || ti < 0 || size_t(ti) >= tex->items.size()) return it->second;
			auto &tx = tex->items[size_t(ti)];
			auto f = tx.find("eFormat");
			const int64_t w = tx.find("nWidth") ? tx.find("nWidth")->as_int() : 0, h = tx.find("nHeight") ? tx.find("nHeight")->as_int() : 0;
			auto texels = tx.find("arTexels");
			const int64_t off = texels && texels->find("external_offset") ? texels->find("external_offset")->as_int() : -1;
			auto fmt = f ? tex_format(uint32_t(f->as_int())) : std::nullopt;
			if (!fmt || fmt->kind != TexFormat::Kind::BC1 || w <= 0 || h <= 0 || w > 16384 || h > 16384 || off < 0) return it->second;
			const size_t pitch = size_t((w + 3) / 4) * 8, size = pitch * size_t((h + 3) / 4);
			if (size_t(off) > payload.size() || size > payload.size() - size_t(off)) return it->second;
			it->second.assign(size_t(w) * size_t(h) * 4, 0);
			bcn::decode_image(bcn::Kind::BC1, payload.data() + off, pitch, uint32_t(w), uint32_t(h), it->second.data());
			sizes[ti] = {int(w), int(h)};
			return it->second;
		};
		const int k_cell = TERRAIN_MASK_TEXELS;
		int cy = 0;
		for (size_t li = 0; li < lines->items.size(); ++li) {
			auto &secs = lines->items[li].find("arSections")->items;
			int cx = 0;
			for (size_t si = 0; si < secs.size() && si < col_w.size(); ++si) {
				const int x0 = cx * k_cell, y0m = cy * k_cell, sw = col_w[si] * k_cell, sh = row_h[li] * k_cell;
				cx += col_w[si];
				auto info = secs[si].find("tBakedFoamMaskTextureInfo");
				const int ti = info && info->find("nTextureIndex") ? int(info->find("nTextureIndex")->as_int(-1)) : -1;
				if (ti < 0) continue;
				auto &px = picture(ti);
				if (px.empty()) continue;
				if (t.mask.empty()) t.mask_w = cells_x * k_cell, t.mask_h = cells_y * k_cell, t.mask.assign(size_t(t.mask_w) * size_t(t.mask_h) * 4, 0);
				const int xo = info->find("nXOffset") ? int(info->find("nXOffset")->as_int()) : 0;
				const auto [aw, ah] = sizes[ti];
				for (int y = 0; y < sh; ++y)
					for (int x = 0; x < sw; ++x) {
						const int ax = xo + terrain_border + x, ay = terrain_border + y;
						if (ax < 0 || ax >= aw || ay >= ah) continue;
						for (int c = 0; c < 4; ++c)
							t.mask[(size_t(y0m + y) * size_t(t.mask_w) + size_t(x0 + x)) * 4 + size_t(c)] = px[(size_t(ay) * size_t(aw) + size_t(ax)) * 4 + size_t(c)];
					}
			}
			cy += row_h[li];
		}
	}
	// W4g: the strewn plants and pebbles. A section gives (nWidth + 1) x (nHeight + 1) points of 14 bytes, row by
	// row: four of {its own layer << 2 | biome}, their weights, a height (2), flags (1), the heaviest layer (1), 2 more.
	// Neighbours repeat their shared edge.
	if (!t.water) {
		const size_t point = 14;
		int cy = 0;
		for (size_t li = 0; li < lines->items.size(); ++li) {
			auto &secs = lines->items[li].find("arSections")->items;
			int cx = 0;
			for (size_t si = 0; si < secs.size() && si < col_w.size(); ++si) {
				const int x0 = cx, nx = col_w[si] + 1, ny = row_h[li] + 1;
				cx += col_w[si];
				auto c = secs[si].find("arClutter");
				if (!c || !c->is_object()) continue;
				const int64_t off = c->find("external_offset") ? c->find("external_offset")->as_int(-1) : -1;
				const int64_t size = c->find("external_size") ? c->find("external_size")->as_int(0) : 0;
				if (off < 0 || size_t(size) != size_t(nx) * size_t(ny) * point || size_t(off) + size_t(size) > payload.size()) continue;
				const std::vector<int> ids = palette_of(secs[si]);
				if (t.clutter.empty()) t.clutter.assign(size_t(t.samples_x) * size_t(t.samples_y) * 8, 0);
				for (int y = 0; y < ny; ++y)
					for (int x = 0; x < nx; ++x) {
						const uint8_t *from = payload.data() + off + (size_t(y) * size_t(nx) + size_t(x)) * point;
						uint8_t *to = &t.clutter[(size_t(cy + y) * size_t(t.samples_x) + size_t(x0 + x)) * 8];
						for (int k = 0; k < 4; ++k) {
							const size_t layer = from[k] >> 2;
							const bool known = layer < ids.size() && ids[layer] < 64;   // (a byte holds 64 layers of a field)
							to[k] = known ? uint8_t(ids[layer] << 2 | (from[k] & 3)) : 0;
							to[4 + k] = known ? from[4 + k] : 0;
						}
					}
			}
			cy += row_h[li];
		}
	}
	// W4b: the mask atlas, by the same layout (border 4 texels), 4 texels a cell. A section
	// with n layers has ceil((n - 1) / 4) masks: mask k holds layers 4k+1..4k+4 in R, G, B, A, the
	// texel's bytes stored B, G, R, A; the FIRST layer takes what the others leave of 255. Measured:
	// neighbouring sections overlap by their borders, and read so their weights agree there to 0.005
	// (of 2), against 1.0 with the last layer as the rest. Each texel keeps its four heaviest layers,
	// rescaled to sum 255.
	// W4b2: a section takes as much of the field's mask as it has cells (the last of a row or a column is
	// narrower; its picture is made up to 16 texels by repeating the edge), and each mask names its own
	// texture. With every section laid as wide as the first, the picture did not lie on its ground, and
	// two floors that meet did not match. A section with one layer has no mask: its layer covers it.
	if (!t.water && !t.layers.empty()) {
		bool any = false;
		for (auto &l : lines->items)
			for (auto &sct : l.find("arSections")->items)
				if (auto m = sct.find("arBakedMaskTexturesInfo"); m && m->is_array() && !m->items.empty()) any = true;
		const int k_cell = any ? TERRAIN_MASK_TEXELS : 1;
		struct Atlas {
			int w = 0, h = 0;
			size_t off = 0;
		};
		// a mask's picture: format 0 and whole within the payload, else w stays 0 (its layers weigh nothing)
		auto atlas_of = [&](const Value &e) {
			Atlas a;
			const int ti = int(e.find("nTextureIndex") ? e.find("nTextureIndex")->as_int(-1) : -1);
			if (ti < 0 || size_t(ti) >= tex->items.size()) return a;
			auto &tx = tex->items[size_t(ti)];
			if (auto f = tx.find("eFormat"); f && f->as_int() != 0) return a;
			const int64_t w = tx.find("nWidth") ? tx.find("nWidth")->as_int() : 0, h = tx.find("nHeight") ? tx.find("nHeight")->as_int() : 0;
			auto texels = tx.find("arTexels");
			const int64_t off = texels && texels->find("external_offset") ? texels->find("external_offset")->as_int() : -1;
			if (w <= 0 || h <= 0 || off < 0 || size_t(off) + size_t(w) * size_t(h) * 4 > payload.size()) return a;
			a.w = int(w), a.h = int(h), a.off = size_t(off);
			return a;
		};
		t.mask_w = cells_x * k_cell, t.mask_h = cells_y * k_cell;
		t.mask.assign(size_t(t.mask_w) * size_t(t.mask_h) * 4, 0);
		t.mask_ids.assign(t.mask.size(), 0);
		int cy = 0;
		for (size_t li = 0; li < lines->items.size(); ++li) {
			auto &secs = lines->items[li].find("arSections")->items;
			int cx = 0;
			for (size_t si = 0; si < secs.size() && si < col_w.size(); ++si) {
				const int x0 = cx * k_cell, y0m = cy * k_cell, sw = col_w[si] * k_cell, sh = row_h[li] * k_cell;
				cx += col_w[si];
				std::vector<int> ids = palette_of(secs[si]);
				if (ids.empty()) continue;
				std::vector<std::pair<Atlas, int>> masks;
				if (auto m = secs[si].find("arBakedMaskTexturesInfo"); m && m->is_array())
					for (auto &e : m->items) masks.push_back({atlas_of(e), int(e.find("nXOffset") ? e.find("nXOffset")->as_int() : 0)});
				std::vector<std::pair<int, int>> w(ids.size());
				for (int y = 0; y < sh; ++y)
					for (int x = 0; x < sw; ++x) {
						const size_t dst = (size_t(y0m + y) * size_t(t.mask_w) + size_t(x0 + x)) * 4;
						if (masks.empty()) {  // one layer, no mask
							t.mask[dst] = 255, t.mask_ids[dst] = uint8_t(std::min(ids[0], 255));
							continue;
						}
						static const int byte_of[4] = {2, 1, 0, 3};
						int taken = 0;
						for (size_t i = 1; i < ids.size(); ++i) {
							const size_t c = i - 1;
							int v = 0;
							if (c / 4 < masks.size()) {
								const Atlas &a = masks[c / 4].first;
								const int ax = masks[c / 4].second + terrain_border + x, ay = terrain_border + y;
								if (ax >= 0 && ax < a.w && ay < a.h) v = payload[a.off + (size_t(ay) * size_t(a.w) + size_t(ax)) * 4 + size_t(byte_of[c % 4])];
							}
							taken += v;
							w[i] = {v, ids[i]};
						}
						w[0] = {std::max(0, 255 - taken), ids[0]};
						std::partial_sort(w.begin(), w.begin() + std::min<size_t>(4, w.size()), w.end(),
										  [](auto &a, auto &b) { return a.first > b.first; });
						int sum = 0;
						for (size_t k = 0; k < 4 && k < w.size(); ++k) sum += w[k].first;
						for (size_t k = 0; k < 4 && k < w.size(); ++k) {
							t.mask[dst + k] = uint8_t(sum > 0 ? (w[k].first * 255 + sum / 2) / sum : (k == 0 ? 255 : 0));
							t.mask_ids[dst + k] = uint8_t(std::min(w[k].second, 255));
						}
					}
			}
			cy += row_h[li];
		}
	}
	return t;
}

namespace {

using V3 = std::array<float, 3>;
using Q4 = std::array<float, 4>;  // x, y, z, w

Q4 qmul(const Q4 &a, const Q4 &b) {
	return {a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1], a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
			a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3], a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]};
}

V3 qrot(const Q4 &q, const V3 &v) {
	Q4 p{v[0], v[1], v[2], 0}, c{-q[0], -q[1], -q[2], q[3]};
	auto r = qmul(qmul(q, p), c);
	return {r[0], r[1], r[2]};
}

// W3b: a nested marker set's content, placed by its marker: p' = P + R (S p), r' = R r, s' = S s.
struct Frame {
	V3 p{0, 0, 0};
	Q4 q{0, 0, 0, 1};
	V3 s{1, 1, 1};
	void apply(V3 &pos, Q4 &rot, V3 &scale) const {
		V3 sp{pos[0] * s[0], pos[1] * s[1], pos[2] * s[2]};
		auto r = qrot(q, sp);
		pos = {p[0] + r[0], p[1] + r[1], p[2] + r[2]};
		rot = qmul(q, rot);
		scale = {scale[0] * s[0], scale[1] * s[1], scale[2] * s[2]};
	}
};

struct EffectPart {
	V3 position{0, 0, 0};
	Q4 rotation{0, 0, 0, 1};
	float scale = 1;
	int32_t particle = -1;  // else a crowd, a fog, or a light
	int32_t crowd = -1;
	std::optional<SceneFogVolume> fog;
	SceneLight light;
};

}  // namespace

int terrain_border = 4;
float terrain_unit = 0.01f;  // W4a: centimetres

bool SceneBlocker::box_holds(const std::array<float, 3> &p) const {
	if (shape != 2) return false;
	const V3 at = qrot({-rotation[0], -rotation[1], -rotation[2], rotation[3]}, {p[0] - position[0], p[1] - position[1], p[2] - position[2]});
	for (size_t i = 0; i < 3; ++i)
		if (scale[i] == 0 || std::abs(at[i] / scale[i] - center[i]) > extent[i]) return false;
	return true;
}

float SceneTerrain::raw_at(float x, float y) const {
	if (raw.empty() || density <= 0) return 0;
	float fx = (x - position[0]) * float(density), fy = (y - position[1]) * float(density);
	fx = std::clamp(fx, 0.0f, float(samples_x - 1)), fy = std::clamp(fy, 0.0f, float(samples_y - 1));
	int ix = std::min(int(fx), samples_x - 2), iy = std::min(int(fy), samples_y - 2);
	float tx = fx - float(ix), ty = fy - float(iy);
	auto at = [&](int a, int b) { return raw[size_t(b) * size_t(samples_x) + size_t(a)]; };
	return (at(ix, iy) * (1 - tx) + at(ix + 1, iy) * tx) * (1 - ty) + (at(ix, iy + 1) * (1 - tx) + at(ix + 1, iy + 1) * tx) * ty;
}

namespace {

// The first key's value of an InterpolationPath (ptArrayNodes[0].tValueMin), or null.
const Value *first_key(const Value *path) {
	if (!path) return nullptr;
	auto n = path->find("ptArrayNodes");
	if (!n || !n->is_array() || n->items.empty()) return nullptr;
	return n->items[0].find("tValueMin");
}

float first_float(const Value *path, float def) {
	auto v = first_key(path);
	return v && v->kind == Value::Kind::Number ? float(v->num) : def;
}

bool light_from_instance(const Value *t, SceneLight &l);

// W7b: LightInstanceData.dwFlags: the light's curves run over the day. By reading: 92 % of the lights placed from definitions
// named "..._TimeOfDay" have it, and their keys stand at 0.25 and 0.75; those without it come back to where they began.
const int64_t LIGHT_BY_DAY = 0x1000;

bool light_of(const Value &base, const Value &marker, SceneLight &l) {
	transform_of(marker.find("transform"), l.position, l.rotation);
	l.sno = sno_of(marker.find("snoname"));
	if (auto u = base.find("fUseLightSNOData")) l.by_definition = l.sno > 0 && u->as_int(0) != 0;
	return light_from_instance(base.find("tInstanceData"), l);
}

// W7: LightInstanceData (in a light marker, a LightDefinition, or an effect's AddObject event).
bool light_from_instance(const Value *t, SceneLight &l) {
	if (!t) return false;
	if (auto e = t->find("eType")) l.type = int(e->as_int());
	auto st = t->find("tStateA");
	if (!st) return false;
	l.radius = first_float(st->find("pathRadius"), 0);
	l.intensity = first_float(st->find("pathIntensity"), 0);
	l.falloff = first_float(st->find("pathFalloff"), 0);
	l.hotspot = first_float(st->find("pathHotspot"), 0);
	l.exponent = first_float(st->find("pathLightFalloffExponent"), 0);
	l.bias = first_float(st->find("pathFalloffBias"), 0);
	if (auto v = st->find("flIntensityForFog"); v && v->kind == Value::Kind::Number) l.fog = float(v->num);
	if (auto e = t->find("eAffectsGeometry")) l.affects = int32_t(e->as_int());
	if (auto f = t->find("dwFlags")) l.by_day = (f->as_int() & LIGHT_BY_DAY) != 0;
	auto number = [](const Value *v, float def) { return v && v->kind == Value::Kind::Number ? float(v->num) : def; };
	l.period = number(t->find("nSystemDuration"), 0);
	auto pair = [&](const char *name, std::array<float, 2> &to) {   // W7f
		if (auto v = t->find(name); v && v->is_array() && v->items.size() >= 2) to = {number(&v->items[0], 0), number(&v->items[1], 0)};
	};
	pair("tFlickerAmount", l.flicker), pair("tFlickerDelay", l.flicker_delay), pair("tDanceDelay", l.dance_delay);
	l.dance = number(t->find("flDanceRadius"), 0);
	l.width = l.type == 3 ? first_float(st->find("pathWidth"), 0) : 0;
	if (auto h = t->find("unk_56127ed")) l.hours = int(h->as_int(0));
	if (auto g = t->find("eLightGroup")) l.group = int(g->as_int(0));
	l.intensities.clear(), l.colors.clear(), l.radii.clear();
	if (auto p = st->find("pathRadius"))
		if (auto n = p->find("ptArrayNodes"); n && n->is_array()) {
			for (auto &k : n->items) l.radii.push_back({number(k.find("tTime"), 0), number(k.find("tValueMin"), 0)});
			if (std::all_of(l.radii.begin(), l.radii.end(), [&](auto &k) { return k[1] == l.radii[0][1]; })) l.radii.clear();
		}
	if (auto p = st->find("pathIntensity")) {
		if (auto h = p->find("tHeader")) l.loop = {number(h->find("tLoopPointStart"), 0), number(h->find("tLoopPointEnd"), 1)};
		if (auto n = p->find("ptArrayNodes"); n && n->is_array())
			for (auto &k : n->items) l.intensities.push_back({number(k.find("tTime"), 0), number(k.find("tValueMin"), 0)});
		if (std::all_of(l.intensities.begin(), l.intensities.end(), [&](auto &k) { return k[1] == l.intensities[0][1]; })) l.intensities.clear();
	}
	if (auto p = st->find("pathColor"))
		if (auto n = p->find("ptArrayNodes"); n && n->is_array()) {
			for (auto &k : n->items)
				if (auto c = k.find("tValueMin"); c && c->is_array() && c->items.size() >= 3)
					l.colors.push_back({number(k.find("tTime"), 0), float(c->items[0].num) / 255.0f, float(c->items[1].num) / 255.0f, float(c->items[2].num) / 255.0f});
			if (std::all_of(l.colors.begin(), l.colors.end(), [&](auto &k) { return std::equal(k.begin() + 1, k.end(), l.colors[0].begin() + 1); })) l.colors.clear();
		}
	if (auto c = first_key(st->find("pathColor")); c && c->is_array() && c->items.size() >= 3)
		for (int k = 0; k < 3; ++k) l.color[size_t(k)] = float(c->items[size_t(k)].num) / 255.0f;
	return true;
}

// W12: FogVolumeInstanceData
bool fog_from_instance(const Value *t, SceneFogVolume &f) {
	if (!t) return false;
	auto number = [&](const char *name, float def) {
		auto v = t->find(name);
		return v && v->kind == Value::Kind::Number ? float(v->num) : def;
	};
	f.shape = int(number("eShape", 0)), f.hours = int(number("unk_56127ed", 0)), f.mask = number("bUseMask", 0) != 0;
	if (auto v = t->find("dwFogFlags")) f.flags = v->as_int(0);
	f.density = number("flDensity", f.density), f.height = number("flHeightScale", f.height), f.emissive = number("flEmissive", f.emissive);
	f.noise = number("flNoiseScale", f.noise), f.noise_uv = number("flNoiseUVScale", f.noise_uv), f.noise_offset = number("flNoiseOffset", f.noise_offset);
	f.scattering = number("flScatteringCoeff", f.scattering), f.absorption = number("flAbsorptionCoeff", f.absorption);
	f.flow_speed = number("flFlowSpeed", f.flow_speed), f.flow_power = number("flFlowPower", f.flow_power);
	f.inner = number("flInnerScale", f.inner), f.direct = number("flLightDirectIntensityScale", f.direct), f.wind = number("flWindSpeedFactor", f.wind);
	f.unk_4d7c109 = number("unk_4d7c109", 1), f.unk_29ac45 = number("unk_29ac45", 1);
	f.colors.clear();
	if (auto p = t->find("pathHeightColor"))
		if (auto n = p->find("ptArrayNodes"); n && n->is_array())
			for (auto &k : n->items)
				if (auto c = k.find("tValueMin"); c && c->is_array() && c->items.size() >= 3) {
					auto at = k.find("tTime");
					f.colors.push_back({at && at->kind == Value::Kind::Number ? float(at->num) : 0.0f, float(c->items[0].num) / 255.0f,
										float(c->items[1].num) / 255.0f, float(c->items[2].num) / 255.0f});
				}
	return true;
}

}  // namespace

namespace {
const int32_t FOG_VOLUME_GROUP = 76;
const int64_t MSG_MADE = 1000;   // dwMsgKey: as the thing is made
const int32_t QUEST_GROUP = 31;
const int START_GIZMO = 20, SPAWNER_GIZMO = 28, BREAKS_GIZMO = 48, CONTAINER_GIZMO = 23;   // eGizmoType
const int64_t TRAVERSAL_GIZMO = 30;   // W6v: eGizmoType of a marker whose actor carries TraversalGizmoData
const Value *first_of(const Value *list) { return list && list->is_array() && !list->items.empty() ? &list->items[0] : nullptr; }
}  // namespace

// W3l: a portal's marker that names its world (snoSpecifiedWorld), or a level area's volume.
bool is_way_or_area(const Value &marker) {
	auto base = marker.find("ptBase");
	if (!base || !base->is_array()) return false;
	for (auto &b : base->items) {
		auto ty = b.find("__type");
		if (!ty) continue;
		if (ty->as_string() == "MarkerLevelAreaVolumeData") return true;
		if (ty->as_string() != "MarkerActorData") continue;
		auto giz = first_of(b.find("ptActorGizmoData"));
		auto portal = giz ? first_of(giz->find("ptPortalGizmoData")) : nullptr;
		if (!portal) continue;
		auto common = portal->find("tCommonPortalData");
		if (sno_of(portal->find("snoSpecifiedWorld")) > 0 || (common && sno_of(common->find("snoSpecifiedWorld")) > 0)) return true;
	}
	return false;
}

std::shared_ptr<const PrefabChanges> join_changes(const PrefabChanges &own, const PrefabChanges &outer) {
	auto out = std::make_shared<PrefabChanges>(own);
	for (auto &p : outer)
		for (auto &m : p.second) (*out)[p.first][m.first] = m.second;
	return out;
}

std::shared_ptr<const PrefabChanges> prefab_changes(const Value &marker) {
	std::shared_ptr<PrefabChanges> out;
	if (auto base = marker.find("ptBase"); base && base->is_array())
		for (auto &b : base->items)
			if (auto cs = b.find("arPrefabCustomizations"); cs && cs->is_array())
				for (auto &c : cs->items) {
					const int32_t prefab = sno_of(c.find("snoPrefab"));
					auto list = c.find("arCustomizedMarkers");
					if (prefab <= 0 || !list || !list->is_array()) continue;
					for (auto &cm : list->items)
						if (auto t = cm.find("tMarker"); t && t->is_object() && t->find("nID")) {
							if (!out) out = std::make_shared<PrefabChanges>();
							(*out)[prefab][int32_t(t->find("nID")->as_int(-1))] = *t;
						}
				}
	return out;
}

// W3x. The values of a list ptRunTimeMaterialValues, added to `out`; one of a name that is there already stays.
static void laid_values(const Value *list, std::shared_ptr<LaidValues> &out) {
	if (!list || !list->is_array()) return;
	for (auto &rt : list->items)
		for (bool vector : {false, true}) {
			auto vs = rt.find(vector ? "arMaterialVectorValues" : "arMaterialScalarValues");
			auto gs = rt.find(vector ? "arMaterialVectorGraphs" : "arMaterialScalarGraphs");
			if (!vs || !vs->is_array()) continue;
			for (auto &e : vs->items) {
				auto tv = e.find("tValue");
				const int32_t id = tv ? sno_of(tv->find("snoMaterialValue")) : -1;
				if (id <= 0) continue;
				LaidValue x;
				x.vector = vector;
				auto take = [&](const Value *v, std::array<float, 4> &to) {
					if (v && vector && v->is_array())
						for (size_t k = 0; k < 4 && k < v->items.size(); ++k) to[k] = float(v->items[k].num);
					else if (v && !vector && v->kind == Value::Kind::Number) to[0] = float(v->num);
				};
				take(tv->find("value"), x.value);
				if (auto g = tv->find("eLightGroup")) x.group = int(g->as_int(0));
				const int64_t n = tv->find("nPathValGraphIndex") ? tv->find("nPathValGraphIndex")->as_int(-1) : -1;
				if (n >= 0 && gs && gs->is_array() && size_t(n) < gs->items.size())
					if (auto path = gs->items[size_t(n)].find("pathValGraph")) {
						if (auto h = path->find("tHeader"))
							if (auto f = first_of(h->find("arInterpScalar")))
								if (auto k = f->find("nScalarFunction")) x.by_day = k->as_int(0) == 8;
						if (auto ns = path->find("ptArrayNodes"); ns && ns->is_array())
							for (auto &k : ns->items) {
								std::array<float, 4> c{0, 0, 0, 0};
								take(k.find("tValueMin"), c);
								x.keys.push_back({k.find("tTime") ? float(k.find("tTime")->num) : 0.0f, c});
							}
					}
				if (!out) out = std::make_shared<LaidValues>();
				out->emplace(id, std::move(x));
			}
		}
}

// What is laid on a thing of a prefab by its own marker and by the prefab's. HYPOTHESIS: of one name its own stays, as with the
// looks (W2b).
static std::shared_ptr<const LaidValues> join_laid(const std::shared_ptr<const LaidValues> &own, const std::shared_ptr<const LaidValues> &outer) {
	if (!own || !outer) return own ? own : outer;
	auto out = std::make_shared<LaidValues>(*own);
	out->insert(outer->begin(), outer->end());
	return out;
}

static uint32_t named_look(uint32_t hash) { return hash == 0xffffffffu ? 0 : hash; }

void add_marker_set(SceneLayout &s, int32_t marker_set, const Value &ms, const Bytes *payload, LayoutReads *so_far, const PrefabChanges *changes) {
	const std::map<int32_t, Value> *changed = nullptr;   // W3n
	if (changes)
		if (auto it = changes->find(marker_set); it != changes->end()) changed = &it->second;
	SceneLayer layer;
	layer.marker_set = marker_set;
	// G8a: the whole set is there only while this holds (the blockers of one part of the story, the
	// town before and after it)
	const int32_t enable = sno_of(ms.find("snoCampaignEnableCondition"));
	if (auto ch = ms.find("ptChunks"); ch && ch->is_array())
		for (auto &c : ch->items) {
			auto groups = c.find("ptInstanceGroups");
			if (!groups || !groups->is_array()) continue;
			for (auto &g : groups->items) {
				int32_t app = sno_of(g.find("snoAppearance"));
				if (app <= 0) continue;
				uint32_t look = 0;
				if (auto l = g.find("szLookName")) look = uint32_t(l->as_int());
				uint32_t flags = 0;
				if (auto f = g.find("dwFlags")) flags = uint32_t(f->as_int(0));
				auto ins = g.find("ptInstances");
				if (!ins || !ins->is_array()) continue;
				for (auto &i : ins->items) {
					SceneInstance x;
					x.appearance = app, x.look = look, x.layer = marker_set, x.condition = enable, x.group_flags = flags;
					auto t = i.find("transform");
					transform_of(t, x.position, x.rotation);
					if (t) x.scale = vec3(t->find("vScale"), x.scale);
					x.source_set = sno_of(i.find("snoDebugMarkerSet"));
					if (auto n = i.find("nDebugMarkerIndex")) x.source_index = int32_t(n->as_int(-1));
					// W10a: a baked instance's fade settings, packed in unk_334eb2d: the fade group in
					// the high 16 bits (0x7fff: none), eFadeMethod in the low ones. Measured on
					// Sanctuary_Eastern_Continent_N11_E02 (Merged): 28 pieces of the shed's roof carry
					// group 12, the group its MarkerFadeVolumeData names, with method 4 (one with 3);
					// the inn's 803 carry 10; 53519 of the set's others have 0x7fff0000.
					if (auto pv = i.find("unk_334eb2d")) {
						const uint32_t v = uint32_t(pv->as_int(0));
						// The method stands without a group too (three cedars of N12_E03: 0x7fff0001), and
						// "none" is an answer: the marker is not asked then (four hay bales of N13_E02).
						x.fade_baked = true;
						x.fade_method = int(v & 0xffff);
						if ((v >> 16) != 0x7fff && x.fade_method != 0) x.fade_group = int(v >> 16);
					}
					if (auto nb = i.find("eNavBehavior")) x.nav = int(nb->as_int(0));   // W6z
					if (auto h = i.find("tIGCHideSettings"))
						if (auto g2 = h->find("nHideGroup")) x.hide_group = int(g2->as_int(0));
					s.instances.push_back(x);
					++layer.instances;
				}
			}
		}
	size_t nth_field = 0;   // height fields met in the set, for so_far->terrains
	if (auto mk = ms.find("tMarkerSet"); mk && mk->is_array())
		for (auto &own : mk->items) {
			const Value *stands = &own;
			if (changed)
				if (auto n = own.find("nID"))
					if (auto it = changed->find(int32_t(n->as_int(-1))); it != changed->end()) {
						stands = &it->second, ++s.customized;
						for (auto *x : {&own, stands})
							if (auto sn = x->find("snoname"); sn && sn->is_object() && sn->find("group"))
								if (int64_t g = sn->find("group")->as_int(-1); g == 1 || g == MARKER_SET_GROUP) {
									++s.customized_things;
									break;
								}
					}
			const Value &m = *stands;
			layer.ways += is_way_or_area(m);
			if (auto base = m.find("ptBase"); base && base->is_array())
				for (auto &b : base->items)
					if (auto ty = b.find("__type"); ty && ty->as_string() == "MarkerLightData") {
						SceneLight l;
						l.condition = enable;
						if (light_of(b, m, l)) s.lights.push_back(l);
					} else if (ty && ty->as_string() == "MarkerFogVolumeData") {
						SceneFogVolume fg;   // W12
						fg.condition = enable, fg.sno = sno_of(m.find("snoname"));
						transform_of(m.find("transform"), fg.position, fg.rotation);
						fg.scale = vec3(m.find("vecScale"), fg.scale);
						if (fog_from_instance(b.find("tInstanceData"), fg)) s.fogs.push_back(std::move(fg));
					} else if (ty && ty->as_string() == "MarkerFadeVolumeData") {
						SceneFadeVolume fv;   // W10
						transform_of(m.find("transform"), fv.position, fv.rotation);
						fv.scale = vec3(m.find("vecScale"), fv.scale);
						if (auto v = b.find("eFadeVolumeShape")) fv.shape = int(v->as_int(0));
						if (auto v = b.find("eBehavior")) fv.behavior = int(v->as_int(0));
						if (auto v = b.find("nFadeGroup")) fv.group = int32_t(v->as_int(0));
						if (auto v = m.find("nID")) fv.id = int32_t(v->as_int(-1));
						fv.layer = marker_set;
						s.fade_volumes.push_back(fv);
					} else if (ty && ty->as_string() == "MarkerSpawnLocData") {
						SceneSpawnPlace p;
						if (auto k = b.find("gbidSpawnLocType")) p.kind = k->kind == Value::Kind::String ? uint32_t(std::stoul(k->as_string(), nullptr, 0)) : uint32_t(k->as_int(0));
						transform_of(m.find("transform"), p.position, p.rotation);
						if (auto v = m.find("nID")) p.id = int32_t(v->as_int(-1));
						p.layer = marker_set, p.condition = enable;
						if (auto ls = m.find("ptMarkerLinks"); p.kind == SPAWN_BOSS_DOOR && ls && ls->is_array())
							for (auto &l : ls->items)
								if (auto n = l.find("nMarkerID")) p.links.push_back(int32_t(n->as_int(-1)));
						s.spawn_places.push_back(p);
					}
			if (payload && stands == &own)   // (a changed one's heights would lie in another record's payload; there is none)
				if (auto base = m.find("ptBase"); base && base->is_array())
					for (auto &b : base->items)
						if (auto ty = b.find("__type"); ty && ty->as_string() == "MarkerHeightFieldData") {
							if (!so_far) {
								auto t = terrain_of(b, m, *payload);
								if (!t.raw.empty()) s.terrains.push_back(std::move(t));
								continue;
							}
							const std::pair<int32_t, size_t> at{marker_set, nth_field++};
							auto it = so_far->terrains.find(at);
							if (it == so_far->terrains.end()) {
								so_far->next();
								it = so_far->terrains.emplace(at, terrain_of(b, m, *payload)).first;
							}
							if (!it->second.raw.empty()) s.terrains.push_back(it->second);
						}
			if (auto ty = m.find("eType"); ty && (ty->as_int(-1) == 10 || ty->as_int(-1) == 2 || ty->as_int(-1) == 13))
				if (auto hh = m.find("dwHash"); hh && hh->as_int(0) != 0) {
					SceneLocator lc;
					lc.hash = uint32_t(hh->as_int(0));
					transform_of(m.find("transform"), lc.position, lc.rotation);
					lc.layer = marker_set;
					lc.kind = int32_t(ty->as_int(10));
					if (auto base = m.find("ptBase"); base && base->is_array())
						for (auto &b : base->items) {
							if (auto v = b.find("aFOV"); v && lc.kind == 2) lc.fov = float(v->num);
							if (auto ns = b.find("arBakedSplineNodes"); ns && ns->is_array() && lc.kind == 13)
								for (auto &nd : ns->items) {
									SceneLocator::Node k;
									transform_of(nd.find("transform"), k.position, k.rotation);
									lc.nodes.push_back(k);
								}
						}
					s.locators.push_back(lc);
				}
			auto sn = m.find("snoname");
			if (!sn || !sn->is_object()) continue;
			SceneMarker x;
			if (auto g = sn->find("group")) x.group = int32_t(g->as_int(-1));
			x.sno = sno_of(sn);
			if (x.sno <= 0) continue;
			if (auto t = m.find("eType")) x.type = int(t->as_int(-1));
			if (auto n = m.find("nID")) x.id = int32_t(n->as_int(-1));
			// W3c: a terrain stamp is in the scene's own field already
			if (auto f = m.find("dwMarkerFlags"); f && x.group == MARKER_SET_GROUP && (f->as_int(0) & MARKER_STAMP)) continue;
			if (auto f = m.find("dwMarkerFlags")) x.unseen = (f->as_int(0) & MARKER_UNSEEN) != 0;
			transform_of(m.find("transform"), x.position, x.rotation);
			x.scale = vec3(m.find("vecScale"), x.scale);
			x.layer = marker_set, x.set_condition = enable;
			if (x.group == MARKER_SET_GROUP) x.changes = prefab_changes(m);
			x.changed = stands != &own;
			if (auto base = m.find("ptBase"); base && base->is_array())
				for (auto &b : base->items)
					if (auto sd = b.find("ptServerData"); sd && sd->is_array())
						for (auto &d : sd->items)
							if (int32_t c = sno_of(d.find("snoPhasingVisibilityCondition")); c > 0) x.condition = c;
			if (auto base = m.find("ptBase"); base && base->is_array() && !base->items.empty())   // W6v
				if (auto gt = base->items[0].find("eGizmoType"); gt && gt->as_int(-1) == TRAVERSAL_GIZMO) {
					x.traversal = 0;
					if (auto gd = first_of(base->items[0].find("ptActorGizmoData")))
						if (auto ti = first_of(gd->find("ptTraversalInstanceData")))
							if (auto k = ti->find("eTraversalType")) x.traversal = int(k->as_int(0));
					if (auto ls = m.find("ptMarkerLinks"); ls && ls->is_array())
						for (auto &l : ls->items)
							if (auto n = l.find("nMarkerID")) x.links.push_back(int32_t(n->as_int(-1)));
				}
			if (auto base = m.find("ptBase"); base && base->is_array() && !base->items.empty())   // W3g
				if (auto md = base->items[0].find("ptMonsterActorData"); md && md->is_array() && !md->items.empty()) {
					x.monster = true;
					if (auto t = md->items[0].find("eTeamIndex")) x.team = int(t->as_int(-1));
					if (auto ls = m.find("ptMarkerLinks"); ls && ls->is_array())
						for (auto &l : ls->items)
							if (auto n = l.find("nMarkerID")) x.links.push_back(int32_t(n->as_int(-1)));
				}
			if (auto base = m.find("ptBase"); x.group == ACTOR_MARKER_GROUP && base && base->is_array() && !base->items.empty())
				if (auto l = base->items[0].find("szLookName")) x.look = uint32_t(l->as_int());
			if (auto base = m.find("ptBase"); x.group == ACTOR_MARKER_GROUP && base && base->is_array() && !base->items.empty())   // W3w
				if (auto pn = first_of(base->items[0].find("ptNPCActorData"))) {
					auto p = std::make_shared<ScenePerson>();
					if (auto v = pn->find("fRandom")) p->random = v->as_int(0) != 0;
					if (auto v = pn->find("sLookName")) p->name = named_look(uint32_t(v->as_int(0)));
					bool any = false;
					if (auto cs = pn->find("ptComponents"); cs && cs->is_array())
						for (auto &c : cs->items) {
							auto t = c.find("tComponent");
							p->components.push_back(t ? uint32_t(t->as_int(0)) : 0);
							any = any || p->components.back() != 0;
						}
					if (!any) p->components.clear();
					if (auto cs = pn->find("tColorSet")) {
						if (auto ds = cs->find("arEquipmentDyes"); ds && ds->is_array())
							for (auto &y : ds->items) p->dyes.push_back(sno_of(&y));
						if (auto v = cs->find("nHairColor")) p->hair = int(v->as_int(-1));
						if (auto v = cs->find("nSkinColor")) p->skin = int(v->as_int(-1));
					}
					x.person = p;
				}
			if (auto pd = m.find("tPrefabData"))   // W2b
				if (auto l = pd->find("szLookOverride")) x.look_over = named_look(uint32_t(l->as_int()));
			{   // W3x
				std::shared_ptr<LaidValues> laid;
				if (auto base = m.find("ptBase"); base && base->is_array())
					for (auto &b : base->items) laid_values(b.find("ptRunTimeMaterialValues"), laid);
				if (auto pd = m.find("tPrefabData")) laid_values(pd->find("ptRunTimeMaterialValues"), laid);
				x.laid = laid;
			}
			if (auto base = m.find("ptBase"); base && base->is_array() && !base->items.empty())
				if (auto gt = base->items[0].find("eGizmoType")) x.gizmo = int(gt->as_int(-1));
			if (auto base = m.find("ptBase"); base && base->is_array() && !base->items.empty())
				if (auto gd = first_of(base->items[0].find("ptActorGizmoData")))
					if (auto td = first_of(gd->find("ptTriggerProximityGizmoData")))
						if (auto pd = first_of(td->find("ptProxData"))) {
							if (auto o = pd->find("wvOBB"); o && o->is_array()) x.trigger = 2, x.reach = vec3(o, x.reach);
							else if (auto r = pd->find("flRadius")) x.trigger = 1, x.reach[0] = float(r->num);
						}
			if (auto base = m.find("ptBase"); x.gizmo == 0 && base)   // W6t
				if (auto gd = first_of(base->items[0].find("ptActorGizmoData")))
					if (auto dd = first_of(gd->find("ptDoorGizmoData")))
						if (auto o = dd->find("fDoorOpen")) x.open = o->as_int(0) != 0;
			if (auto base = m.find("ptBase"); base && base->is_array())   // W11
				for (auto &b : base->items)
					if (auto ty = b.find("__type"); ty && ty->as_string() == "MarkerDecalData") {
						x.decal = true;
						if (auto v = b.find("nSortPriOffset")) x.sort = int32_t(v->as_int(0));
						if (auto v = b.find("flAngleThreshold")) x.angle = float(v->num);
					}
			if (auto g = m.find("unk_c339f69")) x.bundle = int32_t(g->as_int(-1));
			if (x.gizmo == 0)   // W3p
				if (auto ls = m.find("ptMarkerLinks"); ls && ls->is_array())
					for (auto &l : ls->items)
						if (auto n = l.find("nMarkerID")) x.links.push_back(int32_t(n->as_int(-1)));
			if (auto base = m.find("ptBase"); x.gizmo == 0 && base)   // W3p
				if (auto gd = first_of(base->items[0].find("ptActorGizmoData"))) {
					if (auto bd = first_of(gd->find("ptMarkerBaseGizmoData")))
						if (auto o = bd->find("fGizmoStartsDisabled")) x.disabled = o->as_int(0) != 0;
					if (auto cd = first_of(gd->find("ptGizmoConditionData"))) x.asks = sno_of(cd->find("snoGizmoCondition")) > 0;
				}
			if (auto base = m.find("ptBase"); x.group == ACTOR_MARKER_GROUP && base && base->is_array() && !base->items.empty())
				if (auto sd = base->items[0].find("ptServerData"); sd && sd->is_array() && !sd->items.empty())
					if (auto gr = sd->items[0].find("arActorGroups")) x.grouped = gr->is_array() && !gr->items.empty();
			if (x.group == QUEST_GROUP)
				if (auto ls = m.find("ptMarkerLinks"); ls && ls->is_array())
					for (auto &l : ls->items)
						if (auto n = l.find("nMarkerID")) x.links.push_back(int32_t(n->as_int(-1)));
			s.markers.push_back(x);
			++layer.markers;
		}
	// The set's merged props keep their effects here: ptMergedMsgTriggeredEvents[]
	// .ptMsgTriggeredEvents[].ptTriggerEvent[] of type TriggerEventAddEffectGroup, each with the
	// effect group, its transform and vecScale (the 68 candle flames of the sorcerer's character
	// select scene, frontEnd_characterSelection_candle). Placed as effect group markers are.
	if (auto mm = ms.find("ptMergedMsgTriggeredEvents"); mm && mm->is_array())
		for (auto &grp : mm->items)
			if (auto me = grp.find("ptMsgTriggeredEvents"); me && me->is_array())
				for (auto &k : me->items)
					if (auto evs = k.find("ptTriggerEvent"); evs && evs->is_array())
						for (auto &ev : evs->items) {
							auto ty = ev.find("__type");
							if (!ty || ty->as_string() != "TriggerEventAddEffectGroup") continue;
							SceneMarker x;
							x.group = EFFECT_GROUP_GROUP;
							x.sno = sno_of(ev.find("snoEffectGroup"));
							if (x.sno <= 0) continue;
							transform_of(ev.find("transform"), x.position, x.rotation);
							x.scale = vec3(ev.find("vecScale"), x.scale);
							x.layer = marker_set, x.set_condition = enable;
							s.markers.push_back(x);
							++layer.markers;
						}
	s.layers.push_back(layer);
}

SceneLayout scene_from_records(int32_t id, const std::string &name, const Value &r,
							   const std::vector<std::pair<int32_t, Value>> &marker_sets) {
	SceneLayout s;
	s.id = id, s.name = name;
	s.appearance = sno_of(r.find("snoAppearance"));
	if (auto v = r.find("flTileX")) s.tile_x = float(v->num);
	if (auto v = r.find("flTileY")) s.tile_y = float(v->num);
	if (auto v = r.find("flGridSize")) s.grid = float(v->num);
	if (auto b = r.find("aabbBounds")) {
		s.bounds_center = vec3(b->find("wp"), {});
		s.bounds_extent = vec3(b->find("wvExt"), {});
	}
	for (auto &kv : marker_sets) add_marker_set(s, kv.first, kv.second);
	return s;
}

WorldLayout world_from_record(int32_t id, const std::string &name, const Value &w) {
	WorldLayout out;
	out.id = id, out.name = name;
	if (auto sd = w.find("ptServerData"); sd && sd->is_array())
		for (auto &d : sd->items)
			if (auto ch = d.find("ptSceneChunks"); ch && ch->is_array())
				for (auto &c : ch->items) {
					WorldChunk x;
					x.scene = sno_of(c.find("snoname"));
					transform_of(c.find("transform"), x.position, x.rotation);
					if (auto spec = c.find("tSceneSpec")) x.level_area = sno_of(spec->find("snoLevelArea"));
					if (x.scene > 0) out.chunks.push_back(x);
				}
	return out;
}

WorldLayout load_world(SnoStore &st, const TypeDefs &defs, int32_t id) {
	RecordReader rr(defs);
	auto rec = st.record(id);
	if (!rec) throw FormatError("SNO " + std::to_string(id) + " is not in the storage");
	auto payload = st.try_read(Part::Payload, id);
	rr.external = payload ? &*payload : nullptr;
	auto w = rr.read_record(*rec, st.record_format_hash(id));
	auto e = st.toc().by_id(id);
	return world_from_record(id, e ? e->name : std::string(), w);
}

// W2d: the look that stands for `look` in a tile of look variant `variant`: the appearance's arLookVariantMap {dwLookVariant,
// arLookVariantOverrides {tBaseLook, tOverrideLook}}; `look` itself where it names none. A marker that names no look wears the first.
static uint32_t variant_look(const Value &app, int64_t variant, uint32_t look) {
	auto m = app.find("arLookVariantMap");
	if (!m || !m->is_array() || m->items.empty()) return look;
	auto hash = [](const Value *l) {
		auto h = l ? l->find("dwLookHash") : nullptr;
		return h ? uint32_t(h->as_int(0)) : 0u;
	};
	uint32_t first = look;
	if (look == 0)
		if (auto ls = app.find("ptAppearanceLooks"); ls && ls->is_array() && !ls->items.empty())
			if (auto n = ls->items[0].find("szLookName")) first = uint32_t(n->as_int(0));
	for (auto &e : m->items) {
		auto v = e.find("dwLookVariant");
		auto os = e.find("arLookVariantOverrides");
		if (!v || v->as_int(-1) != variant || !os || !os->is_array()) continue;
		for (auto &o : os->items)
			if (const uint32_t from = hash(o.find("tBaseLook")); from == look || from == first) return hash(o.find("tOverrideLook"));
	}
	return look;
}

int look_index_of(const Value &app, uint32_t hash) {
	auto ls = app.find("ptAppearanceLooks");
	if (!ls || !ls->is_array()) return -1;
	for (size_t i = 0; i < ls->items.size(); ++i)
		if (auto n = ls->items[i].find("szLookName"); n && uint32_t(n->as_int()) == hash) return int(i);
	return -1;
}

namespace {

void effect_events(const Value &evs, std::vector<EffectPart> &out, const std::function<Value(int32_t)> &read);

// W8: what an effect group's items add: particles (group 27) and lights (group 23, or
// inline ptLightInstanceData), each at the event's transform and flScale.
void effect_parts(const Value &eg, std::vector<EffectPart> &out, const std::function<Value(int32_t)> &read) {
	auto items = eg.find("ptEffects");
	if (!items || !items->is_array() || items->items.empty()) return;
	// W8: items with weight 0 all play; when some carry a weight they are alternatives, and the
	// first is taken (HYPOTHESIS: the game draws one by weight).
	bool weighted = false;
	for (auto &it : items->items)
		if (auto w = it.find("dwWeight"); w && w->as_int() > 0) weighted = true;
	for (size_t i = 0; i < items->items.size(); ++i) {
		if (weighted && i > 0) break;
		auto mt = items->items[i].find("tMsgTriggeredEvents");
		auto evs = mt ? mt->find("ptTriggerEvent") : nullptr;
		if (!evs || !evs->is_array()) continue;
		effect_events(*evs, out, read);
	}
}

void effect_events(const Value &evs, std::vector<EffectPart> &out, const std::function<Value(int32_t)> &read) {
	for (auto &ev : evs.items) {
		auto ty = ev.find("__type");
		if (!ty || ty->as_string() != "TriggerEventAddObject") continue;
		EffectPart base;
		transform_of(ev.find("transform"), base.position, base.rotation);
		if (auto f = ev.find("flScale"); f && f->kind == Value::Kind::Number && f->num > 0) base.scale = float(f->num);
		if (auto li = ev.find("ptLightInstanceData"); li && li->is_array())
			for (auto &x : li->items) {
				EffectPart p = base;
				if (light_from_instance(&x, p.light)) out.push_back(p);
			}
		auto sn = ev.find("snoname");
		if (!sn || !sn->is_object()) continue;
		int32_t grp = sn->find("group") ? int32_t(sn->find("group")->as_int(-1)) : -1, id = sno_of(sn);
		if (id <= 0) continue;
		if (grp == PARTICLE_GROUP) {
			EffectPart p = base;
			p.particle = id;
			out.push_back(p);
		} else if (grp == CROWD_GROUP) {
			EffectPart p = base;
			p.crowd = id;
			out.push_back(p);
		} else if (grp == FOG_VOLUME_GROUP) {   // W12
			try {
				auto fd = read(id);
				EffectPart p = base;
				SceneFogVolume f;
				f.sno = id, f.scale = vec3(fd.find("vecScale"), f.scale);
				if (fog_from_instance(fd.find("tInstanceData"), f)) p.fog = std::move(f), out.push_back(p);
			} catch (const std::exception &) {
			}
		} else if (grp == LIGHT_GROUP) {
			try {
				auto ld = read(id);
				EffectPart p = base;
				p.light.sno = id;
				if (light_from_instance(ld.find("tInstanceData"), p.light)) out.push_back(p);
			} catch (const std::exception &) {
			}
		}
	}
}

// Every field a layout is made of (each name this file asks a tree for, above the particles'). The
// other fields of the records are not read: a tile's marker sets hold some ten thousand instances
// with a hundred values each, and as whole trees they took half of the second a tile's layout took.
const std::unordered_set<std::string> LAYOUT_FIELDS = {
	"aFOV", "eVariantType", "aabbBounds", "aabbCollision", "arActorGroups", "arAnimSets", "arAtlasTextures", "arBakedLayers", "arBakedMaskTexturesInfo", "arClutter",
	"arBakedSplineNodes", "arCustomizedMarkers", "arIndices", "arLayers", "arLines", "arPrefabCustomizations", "arSections", "arTexels", "dwFlags", "dwHash", "dwMarkerFlags", "dwMsgKey", "dwWeight",
	"eAffectsGeometry", "eBehavior", "eCollisionShape", "eDRLGTileType", "eFadeMethod", "eFadeVolumeShape", "eFormat", "eGizmoType", "eNavBehavior",
	"bUseMask", "dwFogFlags", "eShape", "flAbsorptionCoeff", "flDensity", "flEmissive", "flFlowPower", "flFlowSpeed", "flHeightScale", "flInnerScale", "flIntensityForFog",
	"flLightDirectIntensityScale", "flNoiseOffset", "flNoiseScale", "flNoiseUVScale", "flScatteringCoeff", "flWindSpeedFactor", "pathHeightColor",
	"unk_29ac45", "unk_4d7c109", "unk_56127ed",
	"ptTriggerProximityGizmoData", "ptProxData", "flRadius", "wvOBB",
	"flAngleThreshold", "nSortPriOffset",
	"eTeamIndex", "eTraversalType", "eType", "fDoorOpen", "fGizmoStartsDisabled", "ptMarkerBaseGizmoData", "ptGizmoConditionData", "fIsTraversalExit", "flOperationRadius", "nMarkerID", "ptActorGizmoData", "ptMarkerLinks", "ptPropData",
	"ptTraversalInstanceData", "ptDoorGizmoData", "ptPortalGizmoData", "snoSpecifiedWorld", "tCommonPortalData", "snoGizmoCondition", "tConditionData", "flGridSize", "flScale", "gbidSpawnLocType", "flTileX", "flTileY", "nDebugMarkerIndex", "nFadeGroup", "nHeight",
	"nHeightSampleDensity", "nMinHeight", "nHideGroup", "nID", "nIndexCount", "nIndexOffset", "nLabel", "nTextureIndex", "nWidth",
	"nXOffset", "pathColor", "pathFalloff", "pathFalloffBias", "pathHotspot", "pathIntensity",
	"flDanceRadius", "pathWidth", "szLookOverride", "tDanceDelay", "tScaleRange", "tFlickerAmount", "tFlickerDelay",
	"pathLightFalloffExponent", "pathRadius", "nSystemDuration", "tHeader", "tLoopPointStart", "tLoopPointEnd", "tTime", "ptAppearanceLooks", "arLookVariantMap", "dwLookVariant", "arLookVariantOverrides", "tBaseLook", "tOverrideLook", "dwLookHash",
	"arDecalLookVariantMap", "snoMaterialOverride", "ptRunTimeMaterialValues", "arMaterialScalarValues", "arMaterialVectorValues", "arMaterialScalarGraphs", "arMaterialVectorGraphs",
	"tValue", "tCollisionSettings", "snoCollision", "snoMaterialValue", "value", "nPathValGraphIndex", "eLightGroup", "pathValGraph", "arInterpScalar", "nScalarFunction", "ptArrayNodes", "ptBase", "ptChunks", "ptCollData",
	"ptEffects", "ptGizmoData", "ptInstanceGroups", "ptInstances", "ptLightInstanceData", "ptMergedMsgTriggeredEvents", "ptMonsterActorData",
	"ptMonsterData", "ptNPCData", "tGeneratedLooks", "ptMsgTriggeredEvents", "ptSceneChunks", "ptServerData", "ptTriggerEvent", "q", "snoAppearance",
	"snoBaseMaterial", "snoCampaignEnableCondition", "snoDebugMarkerSet", "snoEffectGroup", "snoLayerMarkerset",
	"snoLevelArea", "snoPhasingVisibilityCondition", "snoPrefab", "snoPrefabAttachment", "snoname", "szLookName",
	"tBakedFoamMaskTextureInfo", "tBakedHeightTextureInfo", "tIGCHideSettings", "tIndicesInfo", "tInstanceData", "tMarker", "tMarkerSet", "tMsgTriggeredEvents",
	"tPrefabData", "tSceneSpec", "tStateA", "tValueMin", "transform", "unk_334eb2d", "unk_c339f69", "vScale", "vecScale", "w",
	"wcylCollision", "wdHeight", "wdRadius", "wp", "wpBase", "wvExt", "x", "y", "z"};

}  // namespace

LayerLabels layer_labels;
LookVariants look_variants;
std::map<int32_t, std::vector<SceneMarker>> server_lays;

int32_t prefab_core(const Value &actor, const std::function<const Value *(int32_t)> &read, SceneMarker *mark) {
	auto own = actor.find("arAnimSets"), type = actor.find("eType");
	const int32_t prefab = sno_of(actor.find("snoPrefabAttachment"));
	if (prefab <= 0 || !type || type->as_int(0) != 1 || (own && own->is_array() && !own->items.empty())) return -1;
	const Value *set = read(prefab);
	auto marks = set ? set->find("tMarkerSet") : nullptr;
	if (!marks || !marks->is_array()) return -1;
	int32_t best = -1;
	float best_d = 0;
	for (auto &m : marks->items) {
		auto name = m.find("snoname"), at = m.find("transform");
		auto group = name ? name->find("group") : nullptr;
		if (!group || group->as_int(0) != ACTOR_MARKER_GROUP || !at) continue;
		auto p = vec3(at->find("wp"), {});
		const float d = std::abs(p[0]) + std::abs(p[1]) + std::abs(p[2]);
		if (best > 0 && d >= best_d) continue;
		const int32_t core = sno_of(name);
		const Value *a = core > 0 ? read(core) : nullptr;
		auto clips = a ? a->find("arAnimSets") : nullptr;
		if (clips && clips->is_array() && !clips->items.empty() && sno_of(a->find("snoAppearance")) > 0) {
			best = core, best_d = d;
			if (mark) {
				mark->id = m.find("nID") ? int32_t(m.find("nID")->as_int(-1)) : -1;
				transform_of(at, mark->position, mark->rotation);
				mark->scale = vec3(m.find("vecScale"), {1, 1, 1});
			}
			if (d <= 0.1f) break;
		}
	}
	return best;
}

SceneLayout load_scene(SnoStore &st, const TypeDefs &defs, int32_t id) { return load_layout(st, defs, id, {}); }

SceneLayout load_marker_sets(SnoStore &st, const TypeDefs &defs, const std::vector<int32_t> &marker_sets) {
	return load_layout(st, defs, -1, marker_sets);
}

SceneLayout load_layout(SnoStore &st, const TypeDefs &defs, int32_t id, const std::vector<int32_t> &extra_sets, LayoutReads *so_far) {
	const int variant = variant_of(id);
	id = scene_sno(id);
	LayoutReads own;
	LayoutReads &done = so_far ? *so_far : own;
	RecordReader rr(defs);
	std::unordered_map<const FieldDef *, bool> kept;
	rr.keep = [&](const TypeDef &, const FieldDef &f) {
		auto it = kept.find(&f);
		if (it == kept.end()) it = kept.emplace(&f, LAYOUT_FIELDS.count(f.name) != 0).first;
		return it->second;
	};
	// W4g: thousands of points of the strewn plants stay where they lie, as the texels do: terrain_of reads them
	rr.bulk = [&](const FieldDef &f, const TypeDef &, const uint8_t *data, size_t size) -> Value {
		if (!rr.external || f.name != "arClutter") return Value();
		Value o = json::make_object();
		o.fields.emplace_back("external_offset", json::make_int(int64_t(data - rr.external->data())));
		o.fields.emplace_back("external_size", json::make_int(int64_t(size)));
		return o;
	};
	// A record, read once. Marker sets keep their instance chunks in external arrays, read from the
	// payload (04 R3a); actors, appearances and an instance's source set are read without theirs.
	enum Way { WITH_PAYLOAD, ALONE };
	auto get = [&](Way way, int32_t sno) -> const LayoutReads::Read & {
		auto it = done.reads.find({way, sno});
		if (it == done.reads.end()) {
			done.next();
			LayoutReads::Read x;
			try {
				auto rec = st.record(sno);
				if (rec) {
					if (way == WITH_PAYLOAD)
						if (auto p = st.try_read(Part::Payload, sno)) x.payload = std::make_shared<const Bytes>(std::move(*p));
					rr.external = x.payload.get();
					x.value = std::make_shared<const Value>(rr.read_record(*rec, st.record_format_hash(sno)));
				} else if (way == WITH_PAYLOAD) x.error = "SNO " + std::to_string(sno) + " is not in the storage";
			} catch (const std::exception &e) {
				x.value = nullptr;
				x.error = e.what();
				if (x.error.empty()) x.error = "unreadable";
			}
			rr.external = nullptr;
			it = done.reads.emplace(std::make_pair(int(way), sno), std::move(x)).first;
		}
		if (!it->second.error.empty()) throw FormatError(it->second.error);
		return it->second;
	};
	auto read = [&](int32_t sno) -> Value { return *get(WITH_PAYLOAD, sno).value; };   // (small ones: effect groups, lights)
	std::shared_ptr<const Value> scene;
	if (id > 0) {
		scene = get(WITH_PAYLOAD, id).value;
		auto t = scene->find("__type");
		if (!t || t->as_string() != "SceneDefinition") throw FormatError("SNO " + std::to_string(id) + " is not a scene");
	}
	const Value none = json::make_object();
	const Value &r = scene ? *scene : none;
	std::vector<std::pair<int32_t, const LayoutReads::Read *>> sets;
	std::vector<std::string> names;
	bool by_label = false;
	std::vector<int32_t> left_out;   // W3i2
	auto add_set = [&](int32_t ms) {
		if (ms <= 0) return;
		if (by_label && layer_labels.on && layer_labels.out.count(ms)) {
			left_out.push_back(ms);
			return;
		}
		try {
			sets.emplace_back(ms, &get(WITH_PAYLOAD, ms));
		} catch (const std::exception &) {
			return;  // a layer that is not stored (e.g. an unreleased theme) is skipped
		}
		if (by_label && layer_labels.on) {
			// a labelled layer whose label is not turned on is left out (LayerLabels, scene.h)
			if (auto lb = sets.back().second->value->find("nLabel"); lb && !lb->is_null()) {
				uint32_t label = 0;
				if (lb->kind == Value::Kind::Number) label = uint32_t(lb->integer);
				else {
					try {
						label = uint32_t(std::stoul(lb->as_string(), nullptr, 16));
					} catch (const std::exception &) {
					}
				}
				auto more = layer_labels.variants.find(variant);
				if (label != 0 && !layer_labels.labels.count(label) &&
					!(variant && more != layer_labels.variants.end() && more->second.count(label))) {
					sets.pop_back();
					return;
				}
			}
		}
		auto e = st.toc().by_id(ms);
		names.push_back(e ? e->name : std::string());
	};
	if (auto ls = r.find("arLayers"); ls && ls->is_array())
	{
		by_label = true;
		for (auto &l : ls->items) add_set(sno_of(l.find("snoLayerMarkerset")));
		// (W3i2: of those listed, the ones world_gates.gd _not_here names are left out in this world)
		// W3i: the scene's own "(Game)" layer that its list leaves out. HYPOTHESIS: the game's server alone puts it down (its
		// dwMarkerSetFlags lack the bit 0x10000 of the listed ones; it holds portals, starts, "_SP" and "ServerProp" things):
		// the way out of Guulrahn's jail. We are the server here.
		if (auto me = st.toc().by_id(id))
			if (auto own = st.toc().by_name(MARKER_SET_GROUP, me->name + " (Game)"))
				if (std::none_of(sets.begin(), sets.end(), [&](auto &x) { return x.first == own->id; })) add_set(own->id);
		by_label = false;
		// (by the variant, or by the scene's own number for a tile that is no quest's room)
		if (auto more = layer_labels.extra.find(variant ? variant : id); layer_labels.on && more != layer_labels.extra.end())
			for (int32_t ms : more->second)
				if (std::none_of(sets.begin(), sets.end(), [&](auto &x) { return x.first == ms; })) add_set(ms);
	}
	for (int32_t ms : extra_sets) add_set(ms);
	SceneLayout s;
	if (id > 0) {
		auto e = st.toc().by_id(id);
		s = scene_from_records(id, e ? e->name : std::string(), r, {});
	}
	for (auto &x : sets) add_marker_set(s, x.first, *x.second->value, x.second->payload.get(), &done);
	// W3i2: a layer left out still tells what the map, drawn with all the listed ones, leaves out: the passage behind the wall
	// of a hall's dead end lies under two hidden places of that same layer (2365257).
	for (int32_t ms : left_out) {
		try {
			auto l = get(WITH_PAYLOAD, ms).value->find("tMarkerSet");
			for (size_t k = 0; l && l->is_array() && k < l->items.size(); ++k) {
				const Value &m = l->items[k];
				auto e = st.toc().by_id(sno_of(m.find("snoname")));
				if (!e || e->name != "MapSecret_Volume") continue;
				SceneSecret x;
				transform_of(m.find("transform"), x.position, x.rotation);
				x.scale = vec3(m.find("vecScale"), x.scale);
				s.secrets.push_back(x);
			}
		} catch (const std::exception &) {
		}
	}
	// W3v: what the game's server puts in the way (eType 4, eNavBehavior 1) in a small quest's own set, one that holds that
	// quest's marker and is no layer: HYPOTHESIS: it stands while that small quest goes (Kichuk's caves, 1515641, are
	// shut by three rock falls and six cubes, and the stronghold's quest sends the hero in before the small quest begins).
	// Each stands under the condition of the quest's marker, and one without a picture (W3q) under its own too. Whether
	// those markers stand is told by viewer/prologue.gd. Such a set is a prefab of a layer: asked as it is expanded.
	auto by_small_quest = [&](std::vector<SceneMarker> &list) {
		const SceneMarker *q = nullptr;
		for (auto &m : list)
			if (m.group == QUEST_GROUP && m.id >= 0) {
				if (q) return;
				q = &m;
			}
		auto set = q ? st.toc().by_id(q->layer) : nullptr;
		if (!set || set->name.find('(') != std::string::npos) return;
		const int32_t goes = condition_stands(q->layer, q->id), layer = q->layer;
		for (auto &m : list) {
			if (m.layer != layer || m.group != ACTOR_MARKER_GROUP || m.grouped || m.monster || m.id < 0) continue;
			auto e = st.toc().by_id(m.sno);
			const Value *o = nullptr;
			try {
				o = get(ALONE, m.sno).value.get();
			} catch (const std::exception &) {
			}
			auto type = o ? o->find("eType") : nullptr;
			auto body = type && type->as_int(-1) == 4 ? first_of(o->find("ptCollData")) : nullptr;
			if (!e || !body || !body->find("eNavBehavior") || body->find("eNavBehavior")->as_int(0) != 1) continue;
			m.set_condition = condition_and(m.set_condition, goes);
			for (const char *bare : {"Collision", "Collider", "Blocker"})
				if (e->name.find(bare) != std::string::npos) {
					m.set_condition = condition_and(m.set_condition, condition_stands(layer, m.id));
					break;
				}
		}
	};
	// W3g: a foe that shuts a way (the growths of the Necropolis' middle hall): its marker is linked to an invisible wall or
	// to a climb's controller, and to the slime over the place. HYPOTHESIS: those stand while it does.
	{
		auto called = [&](const SceneMarker &m) {
			auto e = m.group == ACTOR_MARKER_GROUP ? st.toc().by_id(m.sno) : nullptr;
			return e ? e->name : std::string();
		};
		for (size_t f = 0; f < s.markers.size(); ++f) {
			if (!s.markers[f].monster || s.markers[f].links.empty() || s.markers[f].id < 0) continue;
			const int32_t layer = s.markers[f].layer, id = s.markers[f].id;
			const std::set<int32_t> to(s.markers[f].links.begin(), s.markers[f].links.end());
			std::vector<size_t> held;
			bool shuts = false;
			for (size_t k = 0; k < s.markers.size(); ++k) {
				auto &m = s.markers[k];
				if (m.layer != layer || m.monster || !to.count(m.id)) continue;
				const std::string n = called(m);
				const bool climb = n == "Traversal_Controller";
				shuts = shuts || climb || n.rfind("InvisibleCollider", 0) == 0;
				if (!climb) held.push_back(k);
			}
			if (shuts)
				for (size_t k : held) s.markers[k].set_condition = condition_and(s.markers[k].set_condition, condition_stands(layer, id));
		}
		// The last growth is put out by a spawner; that and the wall before the way on are linked to the marker of a small
		// quest (the hall's CSD_VGN_..._CentralChamberLogic). HYPOTHESIS: so the wall stands until the spawner's foe has fallen.
		for (size_t q = 0; q < s.markers.size(); ++q) {
			if (s.markers[q].group != QUEST_GROUP || s.markers[q].links.empty()) continue;
			const int32_t layer = s.markers[q].layer;
			const std::set<int32_t> to(s.markers[q].links.begin(), s.markers[q].links.end());
			std::vector<size_t> held;
			std::set<int32_t> spawners;
			bool shuts = false;
			for (size_t k = 0; k < s.markers.size(); ++k) {
				auto &m = s.markers[k];
				if (m.layer != layer || m.group != ACTOR_MARKER_GROUP || !to.count(m.id)) continue;
				if (m.gizmo == SPAWNER_GIZMO) spawners.insert(m.id);
				if (m.monster || (m.gizmo != -1 && m.gizmo != BREAKS_GIZMO)) continue;   // (not a trigger, a climb, the spawner)
				held.push_back(k);
				shuts = shuts || called(m).rfind("InvisibleCollider", 0) == 0;
			}
			if (shuts && spawners.size() == 1)
				for (size_t k : held) s.markers[k].set_condition = condition_and(s.markers[k].set_condition, condition_stands(layer, *spawners.begin()));
		}
	}
	// W3p: a barrier: a door that starts disabled, asks for nothing, is in no actor group and wears a prefab (the vines at the
	// entrances of Clocheen, QST_Scos_Hills_VineBarrier_Fog, 789772: 43 markers of all, `swsurvey barriers`). It stands under a
	// condition of its own, "this marker stands", and its body is a wall of the walk grid (its prefab's things are actors, which
	// the grid leaves out). With it go the things its
	// marker is linked to (ptMarkerLinks), those of its marker's group (unk_c339f69) and the server's props whose body holds
	// its place: the fog and its body, 753235. When it goes: viewer/quest_barriers.gd.
	// A breakable that wears a prefab (its twin at the place, the roots 789774) is not among them: it stays for a blow, and its
	// prefab goes with it.
	{
		auto record = [&](const SceneMarker &m) -> const Value * {
			if (m.group != ACTOR_MARKER_GROUP) return nullptr;
			try {
				return get(ALONE, m.sno).value.get();
			} catch (const std::exception &) {
				return nullptr;
			}
		};
		auto is = [&](const Value *a, const char *what) {
			auto g = a ? first_of(a->find("ptGizmoData")) : nullptr;
			return g && g->find("__type") && g->find("__type")->as_string() == what;
		};
		auto type_of = [](const Value *a) { return a && a->find("eType") ? int(a->find("eType")->as_int(-1)) : -1; };
		for (auto &m : s.markers)
			if (m.gizmo == CONTAINER_GIZMO && m.id >= 0)
				if (auto a = record(m); is(a, "BreakableContainerGizmoData") && sno_of(a->find("snoPrefabAttachment")) > 0)
					m.set_condition = condition_and(m.set_condition, condition_stands(m.layer, m.id));
		for (size_t f = 0; f < s.markers.size(); ++f) {
			const SceneMarker d = s.markers[f];
			if (d.gizmo != 0 || d.open || d.asks || d.grouped || d.condition > 0 || d.id < 0) continue;
			const Value *a = record(d);
			if (!is(a, "DoorGizmoData") || sno_of(a->find("snoPrefabAttachment")) <= 0) continue;
			auto off = first_of(a->find("ptGizmoData"))->find("fGizmoStartsDisabled");
			if (!d.disabled && !(off && off->as_int(0) != 0)) continue;
			const int32_t stands = condition_stands(d.layer, d.id);
			for (size_t k = 0; k < s.markers.size(); ++k) {
				auto &m = s.markers[k];
				if (m.layer != d.layer || m.group != ACTOR_MARKER_GROUP || m.grouped || m.monster) continue;
				bool goes = k == f;
				const bool linked = std::find(d.links.begin(), d.links.end(), m.id) != d.links.end() || (d.bundle >= 0 && m.bundle == d.bundle);
				const V3 to{d.position[0] - m.position[0], d.position[1] - m.position[1], d.position[2] - m.position[2]};
				const float flat = std::hypot(to[0], to[1]);
				if (!goes && (linked || flat < 20.0f)) {
					const Value *o = record(m);
					if (type_of(o) != 4) continue;   // (another door of the same bundle has a condition of its own)
					goes = linked;
					auto body = first_of(o->find("ptCollData"));
					if (!goes && body && body->find("eNavBehavior") && body->find("eNavBehavior")->as_int(0) == 1) {
						const int shape = body->find("eCollisionShape") ? int(body->find("eCollisionShape")->as_int(0)) : 0;
						if (auto cy = body->find("wcylCollision"); shape == 1 && cy) {
							const float r = cy->find("wdRadius") ? float(cy->find("wdRadius")->num) : 0, h = cy->find("wdHeight") ? float(cy->find("wdHeight")->num) : 0;
							goes = flat < r * m.scale[0] && std::abs(to[2]) < h * m.scale[2];
						} else if (auto bx = body->find("aabbCollision"); shape == 2 && bx) {
							SceneBlocker b;
							b.shape = 2, b.center = vec3(bx->find("wp"), {}), b.extent = vec3(bx->find("wvExt"), {});
							b.position = m.position, b.rotation = m.rotation, b.scale = m.scale;
							goes = b.box_holds({d.position[0], d.position[1], d.position[2] + 0.5f});
						}
					}
				}
				if (goes) m.set_condition = condition_and(m.set_condition, stands);
			}
			s.markers[f].barrier = true;
			s.barriers.push_back({d.layer, d.id});
		}
		// W3q: a body without a picture that the game's server puts there and takes away by a script no file holds (the 6 m cube in
		// Lorath's hut and the fire's blocker in its doorway, 2102962:11 and :10): each stands under a condition of its own too.
		for (auto &m : s.markers) {
			if (m.group != ACTOR_MARKER_GROUP || m.grouped || m.id < 0) continue;
			auto e = st.toc().by_id(m.sno);
			if (!e) continue;
			const Value *o = record(m);
			auto body = type_of(o) == 4 ? first_of(o->find("ptCollData")) : nullptr;
			if (!body || !body->find("eNavBehavior") || body->find("eNavBehavior")->as_int(0) != 1) continue;
			// Its collision's record says it too (snoCollision: DRLG_ProminentBlocker_ServerProp, Interactives_FullBlocker ...), also of
			// one with a picture: the walls of light in doorways (W6y), the dark before a memory (2410386).
			auto settings = body->find("tCollisionSettings");
			auto kind = st.toc().by_id(settings ? sno_of(settings->find("snoCollision")) : -1);
			if (!(kind && kind->name.find("Blocker") != std::string::npos) && e->name.find("Collision") == std::string::npos && e->name.find("Collider") == std::string::npos &&
				e->name.find("Blocker") == std::string::npos && e->name.find("harmless_barrierWall") == std::string::npos)
				continue;   // (those no group raises stand till they are in the way)
			m.set_condition = condition_and(m.set_condition, condition_stands(m.layer, m.id));
		}
	}
	// Ours: a dungeon's own (labelled) layer may put a prefab on the ground of the tile beside its own, as that dungeon was
	// laid out for the game: the avalanche across the neighbour's way out in Neyrelle's (1252639, on Frac_Pine_NE_01).
	// Laid out here from the pools another tile stands there, so such a prefab is left out.
	if (auto kind = r.find("eDRLGTileType"); kind && kind->as_int(0) > 0 && s.tile_x > 0 && s.tile_y > 0 && layer_labels.on) {
		std::set<int32_t> own;
		for (auto &x : sets)
			if (auto lb = x.second->value->find("nLabel"); lb && !lb->is_null()) own.insert(x.first);
		auto beside = [&](const SceneMarker &m) {
			if (!own.count(m.layer) || !prefab_beside_tile(m.position, s.tile_x, s.tile_y)) return false;
			if (m.group == MARKER_SET_GROUP) return true;
			if (m.group != 1) return false;
			try {   // an actor that wears one (snoPrefabAttachment)
				auto got = get(ALONE, m.sno).value;
				return got && sno_of(got->find("snoPrefabAttachment")) > 0;
			} catch (const std::exception &) {
				return false;
			}
		};
		s.markers.erase(std::remove_if(s.markers.begin(), s.markers.end(), beside), s.markers.end());
	}
	for (size_t i = 0; i < s.layers.size() && i < names.size(); ++i) s.layers[i].name = names[i];
	// W3b: markers naming a marker set (group 24) place its instances (and its own nested sets)
	// by the marker's transform; W3a: markers naming an actor (group 1) place the actor's
	// appearance. Depth up to 4; records read once.
	std::map<int32_t, int32_t> actor_app;
	std::set<int32_t> lies_dressed;         // W3v: things on an invisible base that have a person's parts
	std::set<int32_t> scenery;               // W3u: the actors of eType 3 and 5, which no script shows or hides
	std::map<int32_t, int> actor_variant;   // A7c: actor -> its eVariantType, when it has one
	std::map<int32_t, uint32_t> actor_look; // actor -> its tDefaultLook.dwLookHash, for markers that name no look
	std::map<int32_t, std::array<float, 2>> actor_size;  // W2c: actor -> its tScaleRange, when it is not [1, 0]
	std::map<int32_t, int32_t> actor_cond;  // G8: actor -> its ptServerData visibility condition
	std::map<int32_t, SceneBlocker> actor_body;  // W6r: actor -> its body, when it blocks the way
	std::map<int32_t, SceneBlocker> actor_door;  // W6t: actor -> its box, when it is a door
	struct Traverse {
		float radius = 0;
		int32_t condition = -1;
	};
	std::map<int32_t, Traverse> actor_traverse;  // W6v: actor -> its TraversalGizmoData
	auto is_exit = [&](int32_t actor) {          // W6v: ptPropData[0].fIsTraversalExit
		try {
			if (auto got = get(ALONE, actor).value)
				if (auto pd = first_of(got->find("ptPropData")))
					if (auto e = pd->find("fIsTraversalExit")) return e->as_int(0) != 0;
		} catch (const std::exception &) {
		}
		return false;
	};
	std::map<int32_t, SceneMarker> actor_core;   // W3f: actor -> the marker of its prefab that stands for it
	std::map<int32_t, int32_t> actor_prefab;     // actor -> snoPrefabAttachment, the marker set it wears
	std::map<int32_t, std::vector<EffectPart>> effects;
	std::map<int32_t, std::vector<EffectPart>> actor_fogs;   // W12: the fogs an actor is made with, and W7h its lights
	auto baked_there = [&](const SceneInstance &x) {   // W3n
		return std::any_of(s.instances.begin(), s.instances.end(), [&](const SceneInstance &o) {
			return o.actor <= 0 && o.appearance == x.appearance && std::abs(o.position[0] - x.position[0]) < BAKED_NEAR &&
				   std::abs(o.position[1] - x.position[1]) < BAKED_NEAR && std::abs(o.position[2] - x.position[2]) < BAKED_NEAR;
		});
	};
	std::function<void(const std::vector<SceneMarker> &, const Frame &, int)> expand = [&](const std::vector<SceneMarker> &marks, const Frame &f,
																						   int depth) {
		for (auto &m : marks) {
			const int32_t mcond = condition_and(m.condition, m.set_condition);
			Frame mf;
			mf.p = m.position, mf.q = m.rotation, mf.s = m.scale;
			Frame g = f;
			{
				V3 p = mf.p;
				Q4 q = mf.q;
				V3 sc = mf.s;
				f.apply(p, q, sc);
				g.p = p, g.q = q, g.s = sc;
			}
			if (m.group == EFFECT_GROUP_GROUP || m.group == PARTICLE_GROUP) {
				if (m.group == PARTICLE_GROUP) {
					SceneParticle p;
					p.particle = m.sno, p.position = g.p, p.rotation = g.q, p.scale = g.s[0], p.condition = mcond, p.laid = m.laid;
					s.particles.push_back(p);
					continue;
				}
				auto it = effects.find(m.sno);
				if (it == effects.end()) {
					std::vector<EffectPart> parts;
					try {
						auto eg = read(m.sno);
						effect_parts(eg, parts, read);
					} catch (const std::exception &) {
					}
					it = effects.emplace(m.sno, std::move(parts)).first;
				}
				++s.effect_groups;
				for (auto &part : it->second) {
					V3 p = part.position;
					Q4 q = part.rotation;
					V3 sc{part.scale, part.scale, part.scale};
					g.apply(p, q, sc);
					if (part.particle > 0) {
						SceneParticle x;
						x.particle = part.particle, x.effect_group = m.sno, x.position = p, x.rotation = q, x.scale = sc[0];
						x.condition = mcond, x.laid = m.laid;
						s.particles.push_back(x);
					} else if (part.crowd > 0) {
						SceneCrowd x;
						x.crowd = part.crowd, x.effect_group = m.sno, x.position = p, x.rotation = q, x.scale = sc[0];
						x.condition = mcond;
						s.crowds.push_back(x);
					} else if (part.fog) {
						SceneFogVolume x = *part.fog;
						for (size_t i = 0; i < 3; ++i) x.scale[i] *= sc[i];
						x.position = p, x.rotation = q, x.condition = mcond;
						s.fogs.push_back(std::move(x));
					} else {
						SceneLight l = part.light;
						l.position = p, l.rotation = q, l.condition = mcond;
						s.lights.push_back(l);
					}
				}
			} else if (m.group == ACTOR_MARKER_GROUP) {
				auto it = actor_app.find(m.sno);
				if (it == actor_app.end()) {
					int32_t app = -1;
					try {
						if (auto got = get(ALONE, m.sno).value) {
							const Value &ar = *got;
							app = sno_of(ar.find("snoAppearance"));
							// W12: a fire's or a flower's fog, by the actor's own events of the message 1000 (it is made)
							// W7h: and its light (a brazier's, a crystal's); not of a living being, which walks about
							auto lives = ar.find("ptMonsterData");
							const bool thing = !lives || !lives->is_array() || lives->items.empty();
							if (auto ms = ar.find("ptMsgTriggeredEvents"); ms && ms->is_array())
								for (auto &one : ms->items) {
									auto key = one.find("dwMsgKey");
									auto evs = one.find("ptTriggerEvent");
									if (!key || key->as_int(-1) != MSG_MADE || !evs || !evs->is_array()) continue;
									const bool any = std::any_of(evs->items.begin(), evs->items.end(), [&](const Value &ev) {
										if (auto li = ev.find("ptLightInstanceData"); thing && li && li->is_array() && !li->items.empty()) return true;
										auto sn = ev.find("snoname");
										const int64_t of = sn && sn->is_object() && sn->find("group") ? sn->find("group")->as_int(-1) : -1;
										return of == FOG_VOLUME_GROUP || (thing && of == LIGHT_GROUP);
									});
									if (!any) continue;
									std::vector<EffectPart> parts;
									effect_events(*evs, parts, read);
									for (auto &p : parts)
										if (p.fog || (thing && p.particle <= 0 && p.crowd <= 0 && p.light.radius > 0)) actor_fogs[m.sno].push_back(std::move(p));
								}
							// W3c: dwFlags 0x01000000 marks an actor not drawn in play: trigger spheres,
							// start locations, spawners, location gizmos, invisible collision (all 24
							// such actors of the prologue's layers; measured, docs/10 M17)
							if (auto f = ar.find("dwFlags"); f && (uint32_t(f->as_int(0)) & 0x01000000u)) app = -1;
							// W3d: an "*_invisible" appearance is a bare skeleton. A living being on it
							// (ptMonsterData: the village's people, NPC_Frac_Prologue_Vani) is a
							// generated NPC, its body made of its NPC parts (docs/07 A14), and is placed.
							// A gizmo on it (QST_Frac_Prologue_VaniCorpse, a chest gizmo that quest
							// 449860 shows later) is not: ours, what shows it is not found in the data.
							// Dropping every such actor (the rule before) left the village empty.
							// W3v: one that has the parts of a person (ptNPCData.tGeneratedLooks: 47 of the 206 corpses, the one with
							// the key of 2401326) is that person lying there, and is placed where a condition says when it is seen.
							// HYPOTHESIS: without one it waits for a script, as Vani's does.
							if (app > 0)
								if (auto e = st.toc().by_id(app); e && e->name.find("_invisible") != std::string::npos) {
									auto md = ar.find("ptMonsterData");
									if (!md || !md->is_array() || md->items.empty()) {
										auto nd = first_of(ar.find("ptNPCData"));
										auto looks = nd ? nd->find("tGeneratedLooks") : nullptr;
										if (looks && looks->is_array() && !looks->items.empty()) lies_dressed.insert(m.sno);
										else app = -1;
									}
								}
							// W3e: the editor's own signs (Symbol_AIProp of an NPC_Prop_* without the flag above: a
							// green disc) are no picture of the game
							if (app > 0)
								if (auto e = st.toc().by_id(app); e && e->name.rfind("Symbol_", 0) == 0) app = -1;
							if (int32_t pre = sno_of(ar.find("snoPrefabAttachment")); pre > 0) actor_prefab[m.sno] = pre;
							SceneMarker core_mark;
							if (int32_t core = prefab_core(ar, [&](int32_t x) { return get(ALONE, x).value.get(); }, &core_mark); core > 0)
								if (auto &cr = get(ALONE, core).value) {
									app = sno_of(cr->find("snoAppearance"));
									if (core_mark.id >= 0) actor_core[m.sno] = core_mark;
								}
							// W6t: a door (DoorGizmoData) with a box body: a way through the wall it stands in
							if (auto gd = ar.find("ptGizmoData"); gd && gd->is_array() && !gd->items.empty())
								if (auto ty = gd->items[0].find("__type"); ty && ty->as_string() == "DoorGizmoData")
									if (auto cd = ar.find("ptCollData"); cd && cd->is_array() && !cd->items.empty())
										if (auto bx = cd->items[0].find("aabbCollision")) {
											SceneBlocker b;
											b.shape = 2;
											b.center = vec3(bx->find("wp"), {});
											b.extent = vec3(bx->find("wvExt"), {});
											if (b.extent[1] > 0 && b.extent[2] > 0) actor_door[m.sno] = b;
										}
							// W6v: a traversal's reach and what lets one use it
							if (auto gd = first_of(ar.find("ptGizmoData")))
								if (auto ty = gd->find("__type"); ty && ty->as_string() == "TraversalGizmoData") {
									Traverse t;
									if (auto r = gd->find("flOperationRadius")) t.radius = float(r->num);
									if (auto c = gd->find("tConditionData")) t.condition = sno_of(c->find("snoGizmoCondition"));
									actor_traverse[m.sno] = t;
								}
							int etype = ar.find("eType") ? int(ar.find("eType")->as_int(-1)) : -1;
							if (etype == 3 || etype == 5) scenery.insert(m.sno);
							if (auto cd = ar.find("ptCollData"); (etype == 4 || etype == 5) && cd && cd->is_array() && !cd->items.empty()) {
								auto &c = cd->items[0];
								auto in = [&](const char *k) { return c.find(k) ? int(c.find(k)->as_int(0)) : 0; };
								SceneBlocker b;
								b.shape = in("eCollisionShape");
								if (auto cy = c.find("wcylCollision"); cy && b.shape == 1) {
									b.center = vec3(cy->find("wpBase"), {});
									float r = cy->find("wdRadius") ? float(cy->find("wdRadius")->num) : 0;
									b.extent = {r, r, cy->find("wdHeight") ? float(cy->find("wdHeight")->num) : 0};
								} else if (auto bx = c.find("aabbCollision"); bx && b.shape == 2) {
									b.center = vec3(bx->find("wp"), {});
									b.extent = vec3(bx->find("wvExt"), {});
								}
								if (in("eNavBehavior") == 1 && b.extent[0] > 0 && b.extent[2] > 0) actor_body[m.sno] = b;
							}
							if (auto z = ar.find("tScaleRange"); z && z->is_array() && z->items.size() >= 2)   // W2c
								if (float a = float(z->items[0].num), b = float(z->items[1].num); a > 0 && (a != 1 || b > 0)) actor_size[m.sno] = {a, std::max(b, 0.0f)};
							if (auto v = ar.find("eVariantType"); v && v->as_int() > 0) actor_variant[m.sno] = int(v->as_int());
							if (auto l = ar.find("tDefaultLook"))
								if (auto h = l->find("dwLookHash")) actor_look[m.sno] = uint32_t(h->as_int());
							// G8: the actor's own visibility condition, for markers without one
							if (auto sd = ar.find("ptServerData"); sd && sd->is_array())
								for (auto &d : sd->items)
									if (int32_t c = sno_of(d.find("snoPhasingVisibilityCondition")); c > 0) actor_cond[m.sno] = c;
						}
					} catch (const std::exception &) {
					}
					it = actor_app.emplace(m.sno, app).first;
				}
				const auto marked = g.s;   // W6y: a hidden place is its marker's box, whatever size its actor's model has (tScaleRange 0.5)
				if (auto z = actor_size.find(m.sno); z != actor_size.end()) {
					// W2c: the least, and what chance adds to it. OURS: the chance goes by the marker, so that one keeps its size
					const uint32_t h = (uint32_t(m.id) * 2654435761u) ^ (uint32_t(m.layer) * 2246822519u);
					const float by = z->second[0] + z->second[1] * float((h >> 12) & 0xffffu) / 65535.0f;
					for (auto &k : g.s) k *= by;
					++s.sized;
				}
				int32_t cond = m.condition;
				if (cond <= 0)
					if (auto c = actor_cond.find(m.sno); c != actor_cond.end()) cond = c->second;
				const bool waits_for_script = cond <= 0 && lies_dressed.count(m.sno);
				cond = condition_and(cond, m.set_condition);
				if (auto fs = actor_fogs.find(m.sno); fs != actor_fogs.end())
					for (auto &part : fs->second) {
						V3 p = part.position, sc{part.scale, part.scale, part.scale};
						Q4 q = part.rotation;
						g.apply(p, q, sc);
						if (!part.fog) {
							SceneLight l = part.light;
							l.position = p, l.rotation = q, l.condition = cond, l.of_thing = true;
							s.lights.push_back(std::move(l));
							continue;
						}
						SceneFogVolume x = *part.fog;
						for (size_t i = 0; i < 3; ++i) x.scale[i] *= sc[i];
						x.position = p, x.rotation = q, x.condition = cond;
						s.fogs.push_back(std::move(x));
					}
				if (auto e = st.toc().by_id(m.sno); e && e->name == "MapSecret_Volume") s.secrets.push_back({g.p, g.q, marked});
				// W6r: one that carries an actor group is raised and taken away by a script of the server's (the barrier in the
				// doorway of a boss's hall, DRLGKit_fxKit_harmless_barrierWall_*). OURS: it shuts no way, for no script of ours raises it.
				if (auto b = actor_body.find(m.sno); b != actor_body.end() && !m.grouped) {
					SceneBlocker x = b->second;
					x.actor = m.sno, x.layer = m.layer, x.condition = cond;
					x.position = g.p, x.rotation = g.q, x.scale = g.s;
					s.blockers.push_back(x);
				}
				if (auto b = actor_door.find(m.sno); b != actor_door.end()) {
					SceneBlocker x = b->second;
					x.actor = m.sno, x.layer = m.layer, x.condition = cond;
					x.position = g.p, x.rotation = g.q, x.scale = g.s;
					(m.barrier ? s.blockers : s.passages).push_back(x);   // (W3p: a barrier is a wall while it stands)
				}
				if (auto t = actor_traverse.find(m.sno); m.traversal >= 0 && t != actor_traverse.end()) {
					SceneTraversal x;
					x.actor = m.sno, x.layer = m.layer, x.kind = m.traversal, x.radius = t->second.radius;
					x.condition = condition_and(cond, t->second.condition);
					x.way.push_back(g.p);
					bool out = false;
					for (int32_t id : m.links)
						for (auto &o : marks)
							if (o.id == id && o.layer == m.layer && !out) {
								V3 p = o.position, sc = o.scale;
								Q4 q = o.rotation;
								f.apply(p, q, sc);
								x.way.push_back(p);
								out = is_exit(o.sno);
								break;
							}
					if (out) s.traversals.push_back(std::move(x));
				}
				// the actor's prefab: a marker set placed where the actor stands (its drift, barrels, table)
				if (auto pre = actor_prefab.find(m.sno); pre != actor_prefab.end() && depth < 4) {
					SceneMarker pm;
					pm.group = MARKER_SET_GROUP, pm.sno = pre->second, pm.layer = m.layer, pm.condition = cond, pm.changes = m.changes, pm.changed = m.changed, pm.solid = m.solid, pm.look_over = m.look_over, pm.laid = m.laid;
					if (auto c = actor_core.find(m.sno); c != actor_core.end()) pm.without = c->second.id, pm.id = m.id;
					expand({pm}, g, depth + 1);
				}
				// W3u: what only throws light into the baked light is not seen. (A being or a quest's thing with the bit keeps its
				// place: a script may show it, and ours would not find it.)
				if (it->second > 0 && !waits_for_script && !(m.unseen && scenery.count(m.sno))) {
					SceneInstance x;
					x.appearance = it->second, x.layer = m.layer, x.actor = m.sno, x.condition = cond;
					x.position = g.p, x.rotation = g.q, x.scale = g.s, x.open = m.open, x.team = m.team, x.solid = m.solid, x.body = m.body, x.person = m.person;
					if (auto c = actor_core.find(m.sno); c != actor_core.end()) {
						V3 p = c->second.position, sc = c->second.scale;
						Q4 q = c->second.rotation;
						g.apply(p, q, sc);
						x.position = p, x.rotation = q, x.scale = sc;
					}
					// the look its marker names, else the actor's own (UberKit_Invisible_Cube_4m, 50099: the cube
					// in its look that is not drawn)
					x.look = m.look;
					if (x.look == 0 || x.look == 0xffffffffu)
						if (auto l = actor_look.find(m.sno); l != actor_look.end() && l->second != 0xffffffffu) x.look = l->second;
					x.look_over = m.look_over, x.laid = m.laid;
					if (auto v = actor_variant.find(m.sno); v != actor_variant.end()) x.variant = v->second;
					if (!(m.changed && baked_there(x))) {
						s.instances.push_back(x);
						++s.actors_placed;
					}
				}
			} else if (m.group == MARKER_SET_GROUP && depth < 4) {
				const LayoutReads::Read *set = nullptr;
				try {
					set = &get(WITH_PAYLOAD, m.sno);
				} catch (const std::exception &) {
					continue;
				}
				SceneLayout sub;
				add_marker_set(sub, m.sno, *set->value, set->payload.get(), &done, m.changes.get());
				++s.nested, s.customized += sub.customized, s.customized_things += sub.customized_things;
				by_small_quest(sub.markers);
				if (m.changes)
					for (auto &x : sub.markers) {   // (they reach the prefabs within, and go before those prefabs' own)
						if (x.changes) x.changes = join_changes(*x.changes, *m.changes);
						else x.changes = m.changes;
					}
				// W4d: a prefab's own height fields (a building's floor: Frac_Buildings_Inn_01_A lays
				// 16 x 12 m of Frac_Terrain_Wood_Floor_*), placed as its instances are
				for (auto &x : sub.terrains) {
					SceneTerrain y = x;
					V3 one{1, 1, 1};
					g.apply(y.position, y.rotation, one);
					y.size_x *= one[0], y.size_y *= one[1];
					y.nested = true, y.condition = condition_and(y.condition, mcond);
					s.terrains.push_back(std::move(y));
				}
				for (auto &x : sub.instances) {
					SceneInstance y = x;
					y.layer = m.layer, y.condition = condition_and(y.condition, mcond), y.solid = m.solid;
					if (y.look_over == 0) y.look_over = m.look_over;
					y.laid = join_laid(y.laid, m.laid);
					g.apply(y.position, y.rotation, y.scale);
					if (!(m.changed && baked_there(y))) s.instances.push_back(y);
				}
				// W10: a prefab's own fade volume (a building's inside: Frac_Buildings_Shed_01)
				for (auto &x : sub.fade_volumes) {
					SceneFadeVolume y = x;
					g.apply(y.position, y.rotation, y.scale);
					y.layer = m.layer;
					s.fade_volumes.push_back(y);
				}
				for (auto &x : sub.fogs) {   // W12
					SceneFogVolume y = x;
					g.apply(y.position, y.rotation, y.scale);
					y.condition = condition_and(y.condition, mcond);
					s.fogs.push_back(std::move(y));
				}
				for (auto &x : sub.lights) {
					SceneLight y = x;
					V3 sc{1, 1, 1};
					g.apply(y.position, y.rotation, sc);
					y.condition = condition_and(y.condition, mcond);
					s.lights.push_back(y);
				}
				if (m.without >= 0)
					sub.markers.erase(std::remove_if(sub.markers.begin(), sub.markers.end(), [&](const SceneMarker &x) { return x.id == m.without; }), sub.markers.end());
				// what else of it breaks goes with the foe (HYPOTHESIS: its damage stages take the pieces off one by one)
				if (m.without >= 0 && m.id >= 0)
					for (auto &x : sub.markers)
						if (x.gizmo == BREAKS_GIZMO) x.set_condition = condition_and(x.set_condition, condition_stands(m.layer, m.id));
				if (auto laid = server_lays.find(m.sno); laid != server_lays.end())   // W3t
					for (auto &x : laid->second) {
						sub.markers.push_back(x);
						sub.markers.back().layer = m.layer;
						++s.laid;
					}
				for (auto &x : sub.markers) x.set_condition = condition_and(x.set_condition, mcond), x.changed = x.changed || m.changed, x.solid = x.solid || m.solid, x.look_over = x.look_over ? x.look_over : m.look_over, x.laid = join_laid(x.laid, m.laid);
				expand(sub.markers, g, depth + 1);
			}
		}
	};
	{
		auto top = s.markers;
		expand(top, Frame{}, 0);
		// W6v2. A boss's door linked to a start within his hall. OURS: once it is counted as open (viewer quest_barriers.gd)
		// it is a way in, from the ground outside nearest to it to that start.
		for (auto &p : s.spawn_places) {
			auto within = std::find_if(top.begin(), top.end(), [&](const SceneMarker &m) {
				return m.layer == p.layer && m.gizmo == START_GIZMO && std::find(p.links.begin(), p.links.end(), m.id) != p.links.end();
			});
			if (within == top.end()) continue;
			SceneTraversal x;
			x.layer = p.layer, x.kind = TRAVERSAL_BOSS_DOOR, x.radius = 2.0f;
			x.condition = condition_and(p.condition, condition_counted(p.layer, p.id));
			x.way = {p.position, within->position};
			s.traversals.push_back(x);
			// ... and out again: the hall may have no other way (Duriel's, whose quest goes on in the palace outside)
			x.kind = TRAVERSAL_BOSS_DOOR_OUT, std::swap(x.way.front(), x.way.back());
			s.traversals.push_back(std::move(x));
		}
		// W3k. Ours: an invisible cube the game's server puts over a door and takes away by a script no file holds. The
		// door shuts the way by itself till it is opened, so the cube is left out (or it would stand behind it for good).
		if (!s.passages.empty()) {
			auto over_door = [&](const SceneBlocker &b) {
				auto e = st.toc().by_id(b.actor);
				if (!e || e->name.find("ServerProp_Collision") == std::string::npos) return false;
				for (auto &d : s.passages)
					if (d.layer == b.layer && b.box_holds({d.position[0], d.position[1], d.position[2] + 0.5f})) return true;
				return false;
			};
			s.blockers.erase(std::remove_if(s.blockers.begin(), s.blockers.end(), over_door), s.blockers.end());
		}
	}
	// G7: fade groups. An instance names the marker it was made from; that marker's tPrefabData
	// gives eFadeMethod and nFadeGroup (3 and 4: the methods the baked things with a group have).
	{
		std::map<int32_t, std::vector<std::pair<int, int>>> groups;  // marker set -> (fade method, fade group) per marker
		for (auto &i : s.instances) {
			if (i.source_set <= 0 || i.source_index < 0 || i.fade_baked) continue;
			auto it = groups.find(i.source_set);
			if (it == groups.end()) {
				std::vector<std::pair<int, int>> g;
				try {
					if (auto v = get(ALONE, i.source_set).value) {
						if (auto ms = v->find("tMarkerSet"); ms && ms->is_array())
							for (auto &m : ms->items) {
								int fg = 0, method = 0;
								if (auto pd = m.find("tPrefabData")) {
									auto fm = pd->find("eFadeMethod");
									auto ng = pd->find("nFadeGroup");
									if (fm) method = int(fm->as_int(0));
									if ((method == 3 || method == 4) && ng) fg = int(ng->as_int(0));
								}
								g.push_back({method, fg});
							}
					}
				} catch (const std::exception &) {
				}
				it = groups.emplace(i.source_set, std::move(g)).first;
			}
			if (size_t(i.source_index) < it->second.size()) {
				i.fade_method = it->second[size_t(i.source_index)].first;
				i.fade_group = it->second[size_t(i.source_index)].second;
			}
		}
	}
	// W2a: look hashes to look indices, one appearance record read per distinct appearance.
	std::map<int32_t, std::shared_ptr<const Value>> apps;
	// W2d: the variant of the tile: its own appearance's dwLookVariant (ProtoDun_Keep_N_01: 1; 0xffffffff: none), one of globals'
	// arLookVariants, which are the sets of tiles ("Cave_Ice" 0, "ProtoDun_Keep" 1, "Zak_Dark" 29...).
	int64_t variant_here = -1;
	if (s.appearance > 0 && look_variants.on)
		try {
			if (auto own_look = get(ALONE, s.appearance).value)
				if (auto v = own_look->find("dwLookVariant"); v && uint32_t(v->as_int(-1)) != 0xffffffffu) variant_here = int64_t(uint32_t(v->as_int(0)));
		} catch (const std::exception &) {
		}
	for (auto &i : s.instances) {
		if (i.look == 0 && i.look_over == 0 && variant_here < 0) continue;
		auto it = apps.find(i.appearance);
		if (it == apps.end()) {
			std::shared_ptr<const Value> v;
			try {
				v = get(ALONE, i.appearance).value;
			} catch (const std::exception &) {
			}
			it = apps.emplace(i.appearance, std::move(v)).first;
		}
		if (int at = i.look_over ? look_index_of(it->second ? *it->second : none, i.look_over) : -1; at >= 0) {   // W2b
			i.look = i.look_over, i.look_index = at;
			++s.looks_over;
			continue;
		}
		if (variant_here >= 0 && it->second)
			if (const uint32_t to = variant_look(*it->second, variant_here, i.look); to != i.look) i.look = to, ++s.looks_varied;
		if (i.look == 0) continue;
		i.look_index = std::max(0, look_index_of(it->second ? *it->second : none, i.look));
	}
	// W2d: a mark painted on the ground: its material's arDecalLookVariantMap {dwLookVariant, snoMaterialOverride}
	if (variant_here >= 0)
		for (auto &m : s.markers) {
			if (!m.decal || m.group != 57 || m.sno <= 0) continue;
			try {
				auto got = get(ALONE, m.sno).value;
				auto l = got ? got->find("arDecalLookVariantMap") : nullptr;
				if (!l || !l->is_array()) continue;
				for (auto &e : l->items)
					if (auto v = e.find("dwLookVariant"); v && v->as_int(-1) == variant_here)
						if (const int32_t to = sno_of(e.find("snoMaterialOverride")); to > 0) {
							m.sno = to, ++s.looks_varied;
							break;
						}
			} catch (const std::exception &) {
			}
		}
	// A7c: an actor of a kind of its own (the cold skeleton) has that kind's materials, where its appearance names them
	std::map<std::array<int, 3>, int> dressed;
	for (auto &i : s.instances) {
		if (i.variant <= 0) continue;
		auto [d, fresh] = dressed.try_emplace({i.appearance, i.look_index, i.variant}, i.look_index);
		if (fresh) {
			try {
				d->second = int(worn_look(st, defs, i.appearance, size_t(i.look_index), size_t(i.variant)));
			} catch (const std::exception &) {
			}
		}
		i.look_index = d->second;
	}
	// W6z: a helper of the ways (Nav_NonWalkable_Cube_A_01, ...) told to leave them alone is not there for the walk grid
	for (auto &i : s.instances)
		if (nav_leaves_alone(i.nav))
			if (auto e = st.toc().by_id(i.appearance); e && e->name.rfind("Nav_", 0) == 0) i.no_ways = true;
	// W7h: fUseLightSNOData (282 of 72,178 markers). HYPOTHESIS, by its name: the light is as its definition says.
	for (auto &l : s.lights) {
		if (!l.by_definition) continue;
		l.by_definition = false;
		try {
			SceneLight d;
			d.sno = l.sno, d.position = l.position, d.rotation = l.rotation, d.condition = l.condition;
			auto ld = read(l.sno);
			if (light_from_instance(ld.find("tInstanceData"), d)) l = std::move(d);
		} catch (const std::exception &) {   // (not in the storage: as the marker says)
		}
	}
	return s;
}

namespace {

const Value *path_nodes(const Value *v) {
	if (!v) return nullptr;
	if (v->is_array()) {
		if (v->items.empty()) return nullptr;
		v = &v->items[0];
	}
	if (auto pd = v->find("tPathData")) v = pd;
	auto n = v->find("ptArrayNodes");
	return n && n->is_array() && !n->items.empty() ? n : nullptr;
}

float key_num(const Value &node, const char *k, float def) {
	auto v = node.find(k);
	return v && v->kind == Value::Kind::Number ? float(v->num) : def;
}

}  // namespace

ParticleInfo load_particle(SnoStore &st, const TypeDefs &defs, int32_t id) {
	RecordReader rr(defs);
	auto rec = st.record(id);
	if (!rec) throw FormatError("SNO " + std::to_string(id) + " is not in the storage");
	Value p = rr.read_record(*rec, st.record_format_hash(id));
	ParticleInfo info;
	info.id = id;
	info.material = sno_of(p.find("snoMaterial"));
	info.appearance = sno_of(p.find("snoAppearance"));
	// a model (1) or a piece of debris (3) is drawn as its actor, though some name a material as well
	if (auto t = p.find("eType"); t && t->kind == Value::Kind::Number && (int(t->num) == 1 || int(t->num) == 3)) info.actor = sno_of(p.find("snoActor"));
	if (auto d = p.find("tSystemDuration"); d && d->kind == Value::Kind::Number) info.duration = float(d->num);
	if (auto n = path_nodes(p.find("pathSystemSpawnRate"))) info.spawn_rate = key_num(n->items[0], "tValueMax", 0);
	if (auto n = path_nodes(p.find("pathSystemCount"))) info.count = int(key_num(n->items[0], "tValueMax", 0));
	if (auto n = path_nodes(p.find("pathParticleDuration"))) info.lifetime = key_num(n->items[0], "tValueMax", 1);
	if (auto n = path_nodes(p.find("pathInitialScale"))) {
		info.scale_min = key_num(n->items[0], "tValueMin", 1);
		info.scale_max = key_num(n->items[0], "tValueMax", info.scale_min);
	}
	if (auto n = path_nodes(p.find("pathParticleScale"))) {
		info.scale_start = key_num(n->items.front(), "tValueMax", 1);
		info.scale_end = key_num(n->items.back(), "tValueMax", info.scale_start);
	}
	if (auto n = path_nodes(p.find("pathParticleAlpha"))) {
		float a = 0;
		for (auto &k : n->items) a = std::max(a, key_num(k, "tValueMax", 0));
		info.alpha = a;
	}
	if (auto n = path_nodes(p.find("pathParticleColorIntensity"))) info.intensity = key_num(n->items[0], "tValueMax", 1);
	if (auto n = path_nodes(p.find("pathParticleColor")))
		if (auto c = n->items[0].find("tValueMax"); c && c->is_array() && c->items.size() >= 4)
			for (size_t k = 0; k < 4; ++k) info.color[k] = float(c->items[k].num) / 255.0f;
	for (const char *name : {"pathInitialWorldRelativeVelocity", "pathInitialSourceRelativeVelocity", "pathMotionWorldVel"})
		if (auto n = path_nodes(p.find(name))) {
			auto lo = n->items[0].find("tValueMin"), hi = n->items[0].find("tValueMax");
			if (lo && hi && lo->is_array() && hi->is_array() && lo->items.size() >= 3 && hi->items.size() >= 3)
				for (size_t k = 0; k < 3; ++k) {
					info.velocity[k] += float(lo->items[k].num + hi->items[k].num) * 0.5f;
					info.velocity_spread[k] += float(std::abs(hi->items[k].num - lo->items[k].num)) * 0.5f;
				}
		}
	if (auto n = path_nodes(p.find("pathNoiseAmplitude"))) info.noise = key_num(n->items[0], "tValueMax", 0);
	if (auto n = path_nodes(p.find("pathSystemScale"))) info.system_scale = key_num(n->items[0], "tValueMax", 1);
	if (auto n = path_nodes(p.find("unk_b92bb9a")))
		if (auto lo = n->items[0].find("tValueMin"), hi = n->items[0].find("tValueMax");
			lo && hi && lo->is_array() && hi->is_array() && lo->items.size() >= 2 && hi->items.size() >= 2)
			for (size_t k = 0; k < 2; ++k) info.aspect[k] = float(lo->items[k].num + hi->items[k].num) * 0.5f;
	if (auto em = p.find("ptEmitter"); em && em->is_array() && !em->items.empty()) {
		auto &e = em->items[0];
		if (auto t = e.find("__type")) info.emitter = t->as_string();
		if (auto n = path_nodes(e.find("pathRadius"))) info.emitter_radius = key_num(n->items[0], "tValueMax", 0);
		if (auto n = path_nodes(e.find("pathHeight"))) info.emitter_height = key_num(n->items[0], "tValueMax", 0);
		if (auto n = path_nodes(e.find("pathCone"))) info.emitter_cone = key_num(n->items[0], "tValueMax", 0);
	}
	if (info.material > 0)
		if (auto mrec = st.record(info.material)) {
			Value m = rr.read_record(*mrec, st.record_format_hash(info.material));
			for (auto &t : material_textures(m)) {
				if (t.slot == 11) info.color_texture = t.texture;
				if (t.slot == 12) info.mask_texture = t.texture;
			}
			if (auto u = m.find("tUberMaterial"))
				if (auto list = u->find("ptMatTexList"); list && list->is_array())
					for (auto &e : list->items) {
						auto s = e.find("eShaderTex");
						auto mt = e.find("tMatTex");
						if (!s || !mt) continue;
						int slot = int(s->num);
						if (slot != 14 && slot != 97 && slot != 98) continue;
						auto tex = mt->find("snoTex");
						int32_t id = -1;
						if (tex && tex->is_object())
							if (auto sn = tex->find("sno")) id = int32_t(sn->num);
						if (id <= 0) continue;
						float us = 1;
						if (auto an = mt->find("ptTexAnim"); an && an->is_array() && !an->items.empty())
							if (auto f = an->items[0].find("flUScale"); f && f->num > 0) us = float(f->num);
						info.alpha_layers.push_back({id, us});
					}
		}
	if (info.mask_texture > 0)
		if (auto trec = st.record(info.mask_texture)) {
			Value t = rr.read_record(*trec, st.record_format_hash(info.mask_texture));
			if (auto fr = t.find("ptFrame"); fr && fr->is_array() && fr->items.size() > 1) {
				std::set<int> us, vs;
				for (auto &f : fr->items) {
					us.insert(int(std::lround(key_num(f, "flU0", 0) * 4096)));
					vs.insert(int(std::lround(key_num(f, "flV0", 0) * 4096)));
				}
				info.frames_x = int(us.size()), info.frames_y = int(vs.size()), info.frames = int(fr->items.size());
			}
		}
	return info;
}

}  // namespace sw::game
