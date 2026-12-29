#include "vat.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <optional>

#include "record.h"
#include "texture.h"

namespace sw::game {

// What the data shows (read on ProtoDun_South_Blocker_Dyn 1247414 and the other gates, docs/10_actors.md M18c):
// - a texture has a column for each piece and a row for each frame; the second UV of a vertex is its piece's texel in
//   the first row;
// - a position is where the piece's middle stands, in centimetres, as (y, x, z) of the model's axes;
// - the middle in the mesh as it is, in metres: y and z are the first numbers of the third and the fourth UV, x is the
//   fourth's second. The first row of the positions is the same point nearly always. ProtoDun_Keep_Blocker_Dyn 1077644
//   has other numbers for x, and some pieces of 2448519 do not begin where they stand in the mesh: the one of the two
//   nearer to the middle of the piece's own points is taken;
// - a turn is a quaternion's three smaller parts; the alpha of the position, in quarters, says which one is left out:
//   0 w, 1 x, 2 z, 3 y.
// The leaves of 1247414 turn by 102 and 109 degrees about hinges that stay where they are within 15 mm.
std::array<float, 4> vat_turn(const float *c, float part) {
	float x = c[0], y = c[1], z = c[2];
	float w = std::sqrt(std::max(0.f, 1.f - x * x - y * y - z * z));
	std::array<float, 4> q;
	switch (int(std::lround(part * 4)) & 3) {
		case 1: q = {w, -y, -z, x}; break;
		case 2: q = {-x, -y, w, z}; break;
		case 3: q = {-x, w, -z, y}; break;
		default: q = {x, y, z, w};
	}
	// x and y change places, which is a reflection: the turn goes the other way round
	std::array<float, 4> r{-q[1], -q[0], -q[2], q[3]};
	float l = std::sqrt(r[0] * r[0] + r[1] * r[1] + r[2] * r[2] + r[3] * r[3]);
	if (l > 0)
		for (float &v : r) v /= l;
	else r = {0, 0, 0, 1};
	return r;
}

bool is_vat_rigid(const std::string &shader) { return shader.find("vat_rigid_body_dynamic") != std::string::npos; }

bool is_vat_soft(const std::string &shader) { return shader.find("vat_soft_body_deformation") != std::string::npos; }

size_t vat_soft_rows(const float *t, size_t w, size_t h) {
	size_t n = 0;
	while (n < w * h && std::abs(t[n * 4]) + std::abs(t[n * 4 + 1]) + std::abs(t[n * 4 + 2]) < 1e-3f) ++n;
	size_t rows = w ? (n + w - 1) / w : 0;
	return rows && rows < h && h % rows == 0 ? rows : 0;
}

std::array<float, 3> vat_normal(const float *q) {
	const float x = q[0], y = q[1], z = q[2], w = q[3];
	return {2 * (y * z - w * x), 2 * (x * z + w * y), 1 - 2 * (x * x + y * y)};  // (0, 0, 1) turned, x and y changed over
}

namespace {

using KindOf = bool (*)(const std::string &);

struct Vat {
	int32_t pos = -1, rot = -1;
	float speed = 1, start = 0;
	bool plays = true, loops = false;
};

std::optional<Vat> vat_of(SnoStore &st, const TypeDefs &defs, int32_t material, KindOf kind) {
	auto rec = material > 0 ? st.record(material) : std::nullopt;
	if (!rec) return std::nullopt;
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	auto mp = material_params(rr.read_record(*rec, st.record_format_hash(material)));
	if (!kind(mp.shader_name)) return std::nullopt;
	Vat v;
	v.pos = mp.texture(SLOT_VAT_POS), v.rot = mp.texture(SLOT_VAT_ROT);
	if (v.pos <= 0 || v.rot <= 0) return std::nullopt;
	for (auto &kv : mp.scalars) {
		auto n = mp.value_names.find(kv.first);
		if (n == mp.value_names.end()) continue;
		if (n->second == "Vert Anim VAT Playback Speed") v.speed = kv.second;
		else if (n->second == "Vert Anim VAT Start Frame") v.start = kv.second;
		else if (n->second == "Vert Anim VAT Use Auto Playback") v.plays = kv.second != 0;
		else if (n->second == "Vert Anim VAT Use Looping Playback") v.loops = kv.second != 0;
	}
	return v;
}

// The VAT of a part of the model: of its material in `look`, else in the first look that has one.
std::optional<Vat> vat_of_part(SnoStore &st, const TypeDefs &defs, const Appearance &a, int32_t part, size_t look, bool any, KindOf kind = is_vat_rigid) {
	if (part < 0 || size_t(part) >= a.materials.size()) return std::nullopt;
	auto &looks = a.materials[size_t(part)].looks;
	if (look < looks.size())
		if (auto v = vat_of(st, defs, looks[look].material, kind)) return v;
	if (any)
		for (auto &l : looks)
			if (auto v = vat_of(st, defs, l.material, kind)) return v;
	return std::nullopt;
}

// Whether a part has a look in which it plays no such motion.
bool stands_in_some(SnoStore &st, const TypeDefs &defs, const Appearance &a, int32_t part, KindOf kind) {
	if (part < 0 || size_t(part) >= a.materials.size()) return false;
	for (auto &l : a.materials[size_t(part)].looks) {
		auto v = vat_of(st, defs, l.material, kind);
		if (!v || !v->plays) return true;
	}
	return false;
}

struct Frames {
	uint32_t pieces = 0, rows = 0;
	std::vector<float> texels;  // 4 a piece, row after row
	const float *at(uint32_t row, uint32_t piece) const { return &texels[(size_t(row) * pieces + piece) * 4]; }
};

Frames frames_of(SnoStore &st, const TypeDefs &defs, int32_t id) {
	Frames f;
	auto rec = st.record(id);
	if (!rec) return f;
	RecordReader rr(defs);
	auto t = Texture::from_record(id, rr.read_record(*rec, st.record_format_hash(id)), *rec);
	for (auto &lv : t.levels) {
		if (lv.face != 0 || lv.level != 0) continue;
		auto part = st.try_read(lv.part, id);
		if (!part) break;
		f.texels = decode_level_float(t, lv, *part);
		f.pieces = lv.width, f.rows = lv.height;
		break;
	}
	return f;
}

std::array<float, 3> place_of(const float *t) { return {t[1] * 0.01f, t[0] * 0.01f, t[2] * 0.01f}; }

std::string piece_name(int32_t texture, uint32_t piece) { return "vat_" + std::to_string(texture) + "_" + std::to_string(piece); }

// The parts drawn, by the material index: chunk and sub-object lead to it.
int32_t part_of(const Appearance &a, const Mesh &m, size_t lod) {
	const Chunk &ch = a.chunks[size_t(m.chunk)];
	return ch.lods[std::min(lod, ch.lods.size() - 1)].sub_objects[size_t(m.sub_object)].material;
}

// The piece of a vertex by its second UV; -1 for one of none.
int32_t piece_of(const Mesh &w, size_t vertex, const Frames &f) {
	float u = w.uv1[vertex * 2] * float(f.pieces), r = w.uv1[vertex * 2 + 1] * float(f.rows);
	return u >= 0 && u < float(f.pieces) && r >= 0 && r < 1 ? int32_t(u) : -1;
}

// Moves the bones of the pieces of one position texture to their middles in the mesh (`bones` stand by the first row).
void middles_of(const std::vector<Mesh> &meshes, const std::vector<Mesh> &whole, const Appearance &a, size_t lod,
				const std::map<int32_t, std::optional<Vat>> &parts, int32_t pos, const Frames &f, Bone *bones) {
	struct Box {
		std::array<float, 3> lo{1e9f, 1e9f, 1e9f}, hi{-1e9f, -1e9f, -1e9f}, told{0, 0, 0};
		bool any = false;
	};
	std::vector<Box> box(f.pieces);
	for (size_t i = 0; i < meshes.size() && i < whole.size(); ++i) {
		const Mesh &w = whole[i];
		const size_t nv = w.positions.size() / 3;
		if (!meshes[i].visible || w.uv1.size() != nv * 2 || w.uv2.size() != nv * 2 || w.uv3.size() != nv * 2) continue;
		auto p = parts.find(part_of(a, w, lod));
		if (p == parts.end() || !p->second || p->second->pos != pos) continue;
		for (size_t v = 0; v < nv; ++v) {
			int32_t k = piece_of(w, v, f);
			if (k < 0) continue;
			Box &b = box[size_t(k)];
			for (size_t c = 0; c < 3; ++c) b.lo[c] = std::min(b.lo[c], w.positions[v * 3 + c]), b.hi[c] = std::max(b.hi[c], w.positions[v * 3 + c]);
			b.told = {w.uv3[v * 2 + 1], w.uv2[v * 2], w.uv3[v * 2]};
			b.any = true;
		}
	}
	for (uint32_t k = 0; k < f.pieces; ++k) {
		if (!box[k].any) continue;
		float by_row = 0, by_uv = 0;
		for (size_t c = 0; c < 3; ++c) {
			float mid = (box[k].lo[c] + box[k].hi[c]) / 2, r = bones[k].transform.p[c] - mid, u = box[k].told[c] - mid;
			by_row += r * r, by_uv += u * u;
		}
		if (by_uv < by_row) bones[k].transform.p = bones[k].parent_relative.p = box[k].told;
	}
}

// A soft body's motion: the frames of a position texture and which of them are kept as shapes.
struct Soft {
	Frames pos;
	size_t rows = 0, frames = 0;
	std::vector<size_t> kept;  // the first, at rest, and the last among them
	const float *at(size_t frame, size_t texel) const { return &pos.texels[(frame * rows * pos.pieces + texel) * 4]; }
	size_t size() const { return rows * pos.pieces; }  // texels a frame
};

Soft soft_of(SnoStore &st, const TypeDefs &defs, int32_t texture) {
	Soft s;
	s.pos = frames_of(st, defs, texture);
	if (s.pos.texels.size() < size_t(s.pos.pieces) * s.pos.rows * 4) return s;
	s.rows = vat_soft_rows(s.pos.texels.data(), s.pos.pieces, s.pos.rows);
	if (!s.rows) return s;
	s.frames = s.pos.rows / s.rows;
	// (behind the last vertex a frame has numbers of no meaning)
	size_t used = 0;
	while (used < s.size() && std::abs(s.at(0, used)[0]) + std::abs(s.at(0, used)[1]) + std::abs(s.at(0, used)[2]) < 1e-3f) ++used;
	// OURS: a frame no vertex of which is farther than a centimetre from the even motion between its neighbours is left
	// out, 16 in a row at the most.
	const float CLOSE = 1.f;
	auto even = [&](size_t a, size_t b) {
		for (size_t f = a + 1; f < b; ++f) {
			const float w = float(f - a) / float(b - a);
			for (size_t k = 0; k < used; ++k) {
				const float *p = s.at(a, k), *q = s.at(b, k), *r = s.at(f, k);
				for (int c = 0; c < 3; ++c)
					if (std::abs(p[c] + (q[c] - p[c]) * w - r[c]) > CLOSE) return false;
			}
		}
		return true;
	};
	s.kept.push_back(0);
	for (size_t a = 0; a + 1 < s.frames;) {
		size_t b = a + 1;
		while (b + 1 < s.frames && b - a < 16 && even(a, b + 1)) ++b;
		s.kept.push_back(a = b);
	}
	return s;
}

std::string shape_name(int32_t texture, size_t frame) { return "vat_" + std::to_string(texture) + "_f" + std::to_string(frame); }

}  // namespace

void vat_shapes(SnoStore &st, const TypeDefs &defs, const Appearance &a, const Bytes &payload, size_t lod, size_t look, std::vector<Mesh> &meshes,
				const std::function<std::string(int32_t)> &shader_of) {
	std::map<int32_t, std::optional<Vat>> parts;
	bool any = false;
	for (auto &m : meshes) {
		if (!m.visible || !is_vat_soft(shader_of(m.material))) continue;
		int32_t p = part_of(a, m, lod);
		if (parts.count(p)) continue;
		std::optional<Vat> v;
		try {
			if (stands_in_some(st, defs, a, p, is_vat_soft)) v = vat_of_part(st, defs, a, p, look, true, is_vat_soft);
		} catch (const std::exception &) {
			// (a record not stored here: the model stands still)
		}
		any |= v.has_value();
		parts[p] = v;
	}
	if (!any) return;
	auto whole = build_meshes(a, payload, lod, look, nullptr, true);
	std::map<int32_t, std::pair<Soft, Frames>> read;
	for (size_t i = 0; i < meshes.size() && i < whole.size(); ++i) {
		Mesh &m = meshes[i];
		if (!m.visible) continue;
		auto found = parts.find(part_of(a, m, lod));
		const size_t nv = m.positions.size() / 3;
		if (found == parts.end() || !found->second || whole[i].uv1.size() != nv * 2) continue;
		const Vat &v = *found->second;
		if (!read.count(v.pos)) {
			try {
				read[v.pos] = {soft_of(st, defs, v.pos), frames_of(st, defs, v.rot)};
			} catch (const std::exception &) {
				read[v.pos] = {};
			}
		}
		const Soft &s = read[v.pos].first;
		const Frames &turn = read[v.pos].second;
		if (s.kept.empty()) continue;
		const bool turns = turn.pieces == s.pos.pieces && turn.rows == s.pos.rows && turn.texels.size() == s.pos.texels.size() && m.normals.size() == nv * 3;
		std::vector<int64_t> texel(nv, -1);
		for (size_t k = 0; k < nv; ++k) {
			const float x = whole[i].uv1[k * 2] * float(s.pos.pieces), y = whole[i].uv1[k * 2 + 1] * float(s.pos.rows);
			if (x >= 0 && x < float(s.pos.pieces) && y >= 0 && y < float(s.rows)) texel[k] = int64_t(y) * s.pos.pieces + int64_t(x);
		}
		for (size_t f : s.kept) {
			if (f == 0) continue;  // at rest
			Mesh::Shape sh;
			sh.name = shape_name(v.pos, f);
			sh.positions.assign(nv * 3, 0.f);
			if (turns) sh.normals.assign(nv * 3, 0.f);
			for (size_t k = 0; k < nv; ++k) {
				if (texel[k] < 0) continue;
				auto p = place_of(s.at(f, size_t(texel[k])));
				std::copy(p.begin(), p.end(), &sh.positions[k * 3]);
				if (!turns) continue;
				auto n0 = vat_normal(&turn.texels[size_t(texel[k]) * 4]), n = vat_normal(&turn.texels[(f * s.size() + size_t(texel[k])) * 4]);
				for (size_t c = 0; c < 3; ++c) sh.normals[k * 3 + c] = n[c] - n0[c];
			}
			m.shapes.push_back(std::move(sh));
		}
		size_t n = 0;
		for (size_t t = 0; t + 2 < m.indices.size(); t += 3) {
			if (texel[m.indices[t]] < 0 || texel[m.indices[t + 1]] < 0 || texel[m.indices[t + 2]] < 0) continue;
			for (size_t k = 0; k < 3; ++k) m.indices[n++] = m.indices[t + k];
		}
		m.indices.resize(n);
	}
}

void vat_pieces(SnoStore &st, const TypeDefs &defs, Appearance &a, const Bytes &payload, size_t lod, size_t look, std::vector<Mesh> &meshes,
				const std::function<std::string(int32_t)> &shader_of) {
	std::map<int32_t, std::optional<Vat>> parts;
	bool any = false;
	for (auto &m : meshes) {
		if (!m.visible || !is_vat_rigid(shader_of(m.material))) continue;
		int32_t p = part_of(a, m, lod);
		if (parts.count(p)) continue;
		std::optional<Vat> v;
		try {
			v = vat_of_part(st, defs, a, p, look, true);
		} catch (const std::exception &) {
			// (a texture or a record not stored here: the model stands still, whole)
		}
		any |= v.has_value();
		parts[p] = v;
	}
	if (!any) return;
	auto whole = build_meshes(a, payload, lod, look, nullptr, true);
	std::map<int32_t, size_t> first;  // position texture -> its first piece's bone
	std::map<int32_t, Frames> frames;
	for (size_t i = 0; i < meshes.size() && i < whole.size(); ++i) {
		Mesh &m = meshes[i];
		if (!m.visible) continue;
		auto found = parts.find(part_of(a, m, lod));
		if (found == parts.end()) continue;
		auto &v = found->second;
		const size_t nv = m.positions.size() / 3;
		if (!v || whole[i].uv1.size() != nv * 2) continue;
		if (!frames.count(v->pos)) frames[v->pos] = frames_of(st, defs, v->pos);
		const Frames &f = frames[v->pos];
		if (!f.pieces || !f.rows || a.bones.size() + f.pieces > 65535) continue;
		if (!first.count(v->pos)) {
			first[v->pos] = a.bones.size();
			for (uint32_t k = 0; k < f.pieces; ++k) {
				Bone b;
				b.name = piece_name(v->pos, k);
				b.transform.p = b.parent_relative.p = place_of(f.at(0, k));
				a.bones.push_back(std::move(b));
			}
			middles_of(meshes, whole, a, lod, parts, v->pos, f, &a.bones[first[v->pos]]);
		}
		const size_t from = first[v->pos];
		m.joints.assign(nv * 4, 0);
		m.weights.assign(nv * 4, 0.f);
		std::vector<char> loose(nv, 0);
		for (size_t k = 0; k < nv; ++k) {
			const int32_t piece = piece_of(whole[i], k, f);
			loose[k] = piece < 0;
			m.joints[k * 4] = uint16_t(from + size_t(std::max(piece, 0)));
			m.weights[k * 4] = 1.f;
		}
		size_t n = 0;
		for (size_t t = 0; t + 2 < m.indices.size(); t += 3) {
			if (loose[m.indices[t]] || loose[m.indices[t + 1]] || loose[m.indices[t + 2]]) continue;
			for (size_t k = 0; k < 3; ++k) m.indices[n++] = m.indices[t + k];
		}
		m.indices.resize(n);
	}
}

bool has_vat(SnoStore &st, const TypeDefs &defs, const Appearance &a) {
	for (size_t p = 0; p < a.materials.size(); ++p) {
		if (vat_of_part(st, defs, a, int32_t(p), 0, true)) return true;
		if (vat_of_part(st, defs, a, int32_t(p), 0, true, is_vat_soft) && stands_in_some(st, defs, a, int32_t(p), is_vat_soft)) return true;
	}
	return false;
}

VatMotion vat_motion(SnoStore &st, const TypeDefs &defs, const Appearance &a, size_t look, float fps, size_t keys) {
	VatMotion out;
	if (!(fps > 0)) return out;
	// HYPOTHESIS: 30 rows a second at speed 1. The gates' opening clips are of 30 frames a second and one key longer than
	// their textures have rows (1247418: 241 and 240), and their materials say speed 1.
	const float ROWS_A_SECOND = 30;
	std::map<int32_t, Vat> played;
	for (size_t p = 0; p < a.materials.size(); ++p)
		if (auto v = vat_of_part(st, defs, a, int32_t(p), look, false)) played.emplace(v->pos, *v);
	std::map<int32_t, std::pair<Vat, Soft>> soft;
	for (size_t p = 0; p < a.materials.size(); ++p)
		if (auto v = vat_of_part(st, defs, a, int32_t(p), look, false, is_vat_soft); v && !soft.count(v->pos) && stands_in_some(st, defs, a, int32_t(p), is_vat_soft))
			soft.emplace(v->pos, std::make_pair(*v, soft_of(st, defs, v->pos)));
	std::vector<std::pair<Frames, Frames>> read;
	out.keys = keys;
	for (auto &kv : soft) {
		const Vat &v = kv.second.first;
		const size_t n = kv.second.second.frames;
		if (v.plays && !v.loops && v.speed > 0 && n > 1)
			out.keys = std::max(out.keys, size_t(std::ceil(std::max(0.f, float(n - 1) - v.start) / (v.speed * ROWS_A_SECOND) * fps)) + 1);
	}
	for (auto &kv : played) {
		read.emplace_back(frames_of(st, defs, kv.first), frames_of(st, defs, kv.second.rot));
		auto &f = read.back().first;
		const Vat &v = kv.second;
		if (v.plays && !v.loops && v.speed > 0 && f.rows > 1)
			out.keys = std::max(out.keys, size_t(std::ceil(std::max(0.f, float(f.rows - 1) - v.start) / (v.speed * ROWS_A_SECOND) * fps)) + 1);
	}
	out.keys = std::min<size_t>(std::max<size_t>(out.keys, 1), 20000);
	out.speed.assign(out.keys, 0.f);
	for (auto &kv : soft) {
		const Vat &v = kv.second.first;
		const Soft &s = kv.second.second;
		if (s.kept.size() < 2) continue;
		const float last = float(s.frames - 1), rate = v.plays ? v.speed * ROWS_A_SECOND : 0.f, end = float(out.keys - 1) / fps;
		auto frame_at = [&](float t) {
			float f = v.start + t * rate;
			if (v.loops) f = std::fmod(std::max(f, 0.f), last + 1);
			return std::clamp(f, 0.f, last);
		};
		// the moments a kept frame is whole, and both ends
		std::vector<float> times{0.f, end};
		if (rate > 0)
			for (size_t turn = 0; turn < 10000; ++turn) {
				const float from = (float(turn) * (last + 1) - v.start) / rate;
				if (from > end || (turn && !v.loops)) break;
				for (size_t f : s.kept)
					if (float t = from + float(f) / rate; t > 0 && t < end) times.push_back(t);
			}
		std::sort(times.begin(), times.end());
		times.erase(std::unique(times.begin(), times.end(), [](float p, float q) { return q - p < 1e-5f; }), times.end());
		for (size_t j = 1; j < s.kept.size(); ++j) {
			VatShapeTrack t;
			t.shape = shape_name(kv.first, s.kept[j]);
			const float mine = float(s.kept[j]), before = float(s.kept[j - 1]), after = j + 1 < s.kept.size() ? float(s.kept[j + 1]) : mine + 1;
			std::vector<float> w;
			for (float x : times) {
				float f = frame_at(x);
				if (std::abs(f - mine) < 1e-3f) f = mine;
				w.push_back(f <= mine ? std::max(0.f, (f - before) / (mine - before)) : std::max(0.f, (after - f) / (after - mine)));
			}
			for (size_t i = 0; i < times.size(); ++i)
				if (i == 0 || w[i] > 0 || w[i - 1] > 0 || (i + 1 < times.size() && w[i + 1] > 0)) t.times.push_back(times[i]), t.weights.push_back(w[i]);
			out.shapes.push_back(std::move(t));
		}
		for (size_t i = 1; i < out.keys; ++i) {
			const float f1 = frame_at(float(i) / fps), f0 = frame_at(float(i - 1) / fps);
			if (f1 == f0) continue;
			const size_t a0 = size_t(f0), a1 = std::min(a0 + 1, s.frames - 1), b0 = size_t(f1), b1 = std::min(b0 + 1, s.frames - 1);
			for (size_t k = 0; k < s.size(); ++k) {
				if (std::abs(s.at(0, k)[0]) + std::abs(s.at(0, k)[1]) + std::abs(s.at(0, k)[2]) >= 1e-3f) break;
				float went = 0;
				for (int c = 0; c < 3; ++c) {
					float p = s.at(a0, k)[c] + (s.at(a1, k)[c] - s.at(a0, k)[c]) * (f0 - float(a0)), q = s.at(b0, k)[c] + (s.at(b1, k)[c] - s.at(b0, k)[c]) * (f1 - float(b0));
					went += (q - p) * (q - p);
				}
				out.speed[i] = std::max(out.speed[i], std::sqrt(went) * 0.01f);
			}
		}
	}
	size_t at = 0;
	for (auto &kv : played) {
		const Vat &v = kv.second;
		auto &pos = read[at].first;
		auto &rot = read[at].second;
		++at;
		if (!pos.pieces || !pos.rows || rot.pieces != pos.pieces || rot.rows != pos.rows) continue;
		out.pieces += pos.pieces;
		const float last = float(pos.rows - 1);
		for (uint32_t k = 0; k < pos.pieces; ++k) {
			VatTrack t;
			t.bone = piece_name(kv.first, k);
			t.rotation.reserve(out.keys * 4), t.translation.reserve(out.keys * 3);
			std::array<float, 4> was{0, 0, 0, 1};
			for (size_t i = 0; i < out.keys; ++i) {
				float row = v.start + (v.plays ? float(i) / fps * ROWS_A_SECOND * v.speed : 0.f);
				if (v.loops && last > 0) row = std::fmod(std::max(row, 0.f), last + 1);
				row = std::clamp(row, 0.f, last);  // (Start Frame 1000 of an open gate: the last)
				uint32_t r0 = uint32_t(row), r1 = std::min(r0 + 1, pos.rows - 1);
				const float w = row - float(r0);
				auto p0 = place_of(pos.at(r0, k)), p1 = place_of(pos.at(r1, k));
				auto q0 = vat_turn(rot.at(r0, k), pos.at(r0, k)[3]), q1 = vat_turn(rot.at(r1, k), pos.at(r1, k)[3]);
				auto near = [](std::array<float, 4> &q, const std::array<float, 4> &to) {
					if (q[0] * to[0] + q[1] * to[1] + q[2] * to[2] + q[3] * to[3] < 0)
						for (float &c : q) c = -c;
				};
				near(q0, was), near(q1, q0);
				std::array<float, 4> q;
				float l = 0;
				for (int c = 0; c < 4; ++c) q[c] = q0[c] + (q1[c] - q0[c]) * w, l += q[c] * q[c];
				l = l > 0 ? std::sqrt(l) : 1.f;
				for (float &c : q) c /= l;
				float went = 0;
				for (int c = 0; c < 3; ++c) {
					float p = p0[c] + (p1[c] - p0[c]) * w;
					if (i) went += (p - t.translation[(i - 1) * 3 + c]) * (p - t.translation[(i - 1) * 3 + c]);
					t.translation.push_back(p);
				}
				t.rotation.insert(t.rotation.end(), q.begin(), q.end());
				was = q;
				out.speed[i] = std::max(out.speed[i], std::sqrt(went));
			}
			out.tracks.push_back(std::move(t));
		}
	}
	return out;
}

}  // namespace sw::game
