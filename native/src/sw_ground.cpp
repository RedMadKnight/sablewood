#include "sw_ground.h"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <map>
#include <vector>

using namespace godot;

Array SwGround::pieces(const Dictionary &field, int each) {
	Array out;
	const Vector2i n = field.get("samples", Vector2i());
	const PackedFloat32Array raw = field.get("raw", PackedFloat32Array());
	const int64_t count = int64_t(n.x) * n.y;
	if (n.x < 2 || n.y < 2 || raw.size() < count) return out;
	const double d = field.get("density", 1.0), unit = field.get("unit", 1.0);
	const Vector3 p = field.get("position", Vector3());
	const Quaternion rot = field.get("rotation", Quaternion());
	const float *h = raw.ptr();

	// a sample far out of the others' range is taken as its neighbour's height (scenes.gd _terrain_step says why)
	std::vector<float> some(h, h + raw.size());
	auto at_share = [&](double share) {
		auto it = some.begin() + int64_t(double(some.size()) * share);
		std::nth_element(some.begin(), it, some.end());
		return double(*it);
	};
	const double lo = at_share(0.01), hi = at_share(0.99);
	const double margin = std::max(hi - lo, 1.0 / std::max(unit, 1e-6)) * 2.0;
	std::vector<Vector3> verts(count);
	std::vector<Vector2> uvs(count);
	double last = 0.0;
	for (int j = 0; j < n.y; ++j)
		for (int i = 0; i < n.x; ++i) {
			const int64_t k = int64_t(j) * n.x + i;
			double r = h[k];
			if (!(r <= hi + margin && r >= lo - margin)) r = last;
			last = r;
			verts[k] = p + rot.xform(Vector3(real_t(i / d), real_t(j / d), real_t(r * unit)));
			uvs[k] = Vector2(real_t(double(i) / (n.x - 1)), real_t(double(j) / (n.y - 1)));
		}

	// the triangles by piece, clockwise seen from above (Godot's front; the game's lists go the other way round)
	if (each <= 0) each = std::max(n.x, n.y);
	const int across = (n.x + each - 1) / each, down = (n.y + each - 1) / each;
	std::vector<std::vector<int32_t>> of(size_t(across) * down);
	if (field.has("triangles")) {
		const PackedInt32Array list = field["triangles"];
		const int32_t *t = list.ptr();
		for (int64_t k = 0; k + 2 < list.size(); k += 3) {
			const int32_t a = t[k], b = t[k + 1], c = t[k + 2];
			if (std::min({a, b, c}) < 0 || std::max({a, b, c}) >= count) continue;
			const int row = std::min({a, b, c}) / n.x, col = std::min({a % n.x, b % n.x, c % n.x});
			auto &piece = of[size_t(row / each) * across + col / each];
			piece.insert(piece.end(), {a, c, b});
		}
	} else {
		for (int j = 0; j < n.y - 1; ++j)
			for (int i = 0; i < n.x - 1; ++i) {
				const int32_t a = j * n.x + i;
				auto &piece = of[size_t(j / each) * across + i / each];
				piece.insert(piece.end(), {a, a + n.x, a + 1, a + 1, a + n.x, a + n.x + 1});
			}
	}

	// the normals as SurfaceTool makes them (the faces' own, summed), the tangents as mikktspace does (each face's, laid
	// into the point's plane and weighed by the angle the face has there)
	std::vector<Vector3> normals(count), tangents(count);
	for (auto &piece : of)
		for (size_t k = 0; k < piece.size(); k += 3) {
			const Vector3 &a = verts[piece[k]], &b = verts[piece[k + 1]], &c = verts[piece[k + 2]];
			const Vector3 face = (a - c).cross(a - b).normalized();
			for (int e = 0; e < 3; ++e) normals[piece[k + e]] += face;
		}
	for (auto &v : normals) v = v.normalized();
	for (auto &piece : of)
		for (size_t k = 0; k < piece.size(); k += 3) {
			const int32_t *t = &piece[k];
			const Vector3 d1 = verts[t[1]] - verts[t[0]], d2 = verts[t[2]] - verts[t[0]];
			const Vector2 u1 = uvs[t[1]] - uvs[t[0]], u2 = uvs[t[2]] - uvs[t[0]];
			const real_t area = u1.x * u2.y - u1.y * u2.x;
			if (area == 0) continue;
			const Vector3 along = (d1 * u2.y - d2 * u1.y) * (area < 0 ? real_t(-1) : real_t(1));
			for (int e = 0; e < 3; ++e) {
				const Vector3 &nor = normals[t[e]];
				auto flat = [&](const Vector3 &v) { return (v - nor * nor.dot(v)).normalized(); };
				const Vector3 to = flat(verts[t[(e + 1) % 3]] - verts[t[e]]), from = flat(verts[t[(e + 2) % 3]] - verts[t[e]]);
				tangents[t[e]] += flat(along) * std::acos(std::clamp(to.dot(from), real_t(-1), real_t(1)));
			}
		}
	for (int64_t k = 0; k < count; ++k)
		tangents[k] = tangents[k].is_zero_approx() ? Vector3(1, 0, 0) : tangents[k].normalized();

	std::vector<int32_t> place(count, -1);
	for (auto &piece : of) {
		if (piece.empty()) continue;
		std::vector<int32_t> own;   // the field's points the piece has
		PackedInt32Array index;
		index.resize(int64_t(piece.size()));
		int32_t *ix = index.ptrw();
		for (size_t k = 0; k < piece.size(); ++k) {
			int32_t &at = place[piece[k]];
			if (at < 0) at = int32_t(own.size()), own.push_back(piece[k]);
			ix[k] = at;
		}
		PackedVector3Array v, no;
		PackedVector2Array uv;
		PackedFloat32Array ta;
		const int64_t m = int64_t(own.size());
		v.resize(m), no.resize(m), uv.resize(m), ta.resize(m * 4);
		Vector3 *pv = v.ptrw(), *pn = no.ptrw();
		Vector2 *pu = uv.ptrw();
		float *pt = ta.ptrw();
		for (int64_t k = 0; k < m; ++k) {
			const int32_t g = own[k];
			pv[k] = verts[g], pn[k] = normals[g], pu[k] = uvs[g];
			pt[k * 4] = tangents[g].x, pt[k * 4 + 1] = tangents[g].y, pt[k * 4 + 2] = tangents[g].z, pt[k * 4 + 3] = -1.0f;   // (V grows with Y: SurfaceTool's sign)
			place[g] = -1;
		}
		Array a;
		a.resize(Mesh::ARRAY_MAX);
		a[Mesh::ARRAY_VERTEX] = v;
		a[Mesh::ARRAY_NORMAL] = no;
		a[Mesh::ARRAY_TANGENT] = ta;
		a[Mesh::ARRAY_TEX_UV] = uv;
		a[Mesh::ARRAY_INDEX] = index;
		out.push_back(a);
	}
	return out;
}

Array SwGround::patches(const Dictionary &field, const Array &boxes) {
	Array out;
	out.resize(boxes.size());
	for (int64_t b = 0; b < boxes.size(); ++b) out[b] = Array();
	const Array whole = pieces(field, 0);
	if (whole.is_empty()) return out;
	const Array all = whole[0];
	const PackedVector3Array verts = all[Mesh::ARRAY_VERTEX], normals = all[Mesh::ARRAY_NORMAL];
	const PackedInt32Array index = all[Mesh::ARRAY_INDEX];
	const Vector3 *v = verts.ptr(), *nor = normals.ptr();
	const int32_t *ix = index.ptr();
	const int64_t count = index.size() / 3;

	// the triangles by squares of SQUARE m, each in every one it touches
	const double SQUARE = 2.0;
	Vector3 low = v[0], high = v[0];
	for (int64_t k = 1; k < verts.size(); ++k) low = low.min(v[k]), high = high.max(v[k]);
	const int wide = int((high.x - low.x) / SQUARE) + 1, deep = int((high.y - low.y) / SQUARE) + 1;
	auto col = [&](double x) { return std::clamp(int((x - low.x) / SQUARE), 0, wide - 1); };
	auto row = [&](double y) { return std::clamp(int((y - low.y) / SQUARE), 0, deep - 1); };
	std::vector<std::vector<int32_t>> of(size_t(wide) * deep);
	for (int64_t t = 0; t < count; ++t) {
		const Vector3 &a = v[ix[t * 3]], &b = v[ix[t * 3 + 1]], &c = v[ix[t * 3 + 2]];
		const Vector3 lo = a.min(b).min(c), hi = a.max(b).max(c);
		for (int y = row(lo.y); y <= row(hi.y); ++y)
			for (int x = col(lo.x); x <= col(hi.x); ++x) of[size_t(y) * wide + x].push_back(int32_t(t));
	}

	std::vector<int32_t> place(verts.size(), -1);
	for (int64_t n = 0; n < boxes.size(); ++n) {
		const Array box = boxes[n];
		if (box.size() < 2) continue;
		const Transform3D at = box[0];
		const Vector3 size = box[1];
		const real_t steep = box.size() > 2 ? real_t(double(box[2])) : real_t(-2);
		if (size.x <= 0 || size.y <= 0 || size.z <= 0) continue;
		const Transform3D into = at.affine_inverse();
		Vector3 reach;      // of the box along the world's axes
		for (int k = 0; k < 3; ++k) reach += at.basis.get_column(k).abs() * size[k] * real_t(0.5);
		const Vector3 lo = at.origin - reach, hi = at.origin + reach;
		if (hi.x < low.x || hi.y < low.y || hi.z < low.z || lo.x > high.x || lo.y > high.y || lo.z > high.z) continue;
		std::vector<int32_t> tris;
		for (int y = row(lo.y); y <= row(hi.y); ++y)
			for (int x = col(lo.x); x <= col(hi.x); ++x) {
				const auto &here = of[size_t(y) * wide + x];
				tris.insert(tris.end(), here.begin(), here.end());
			}
		std::sort(tris.begin(), tris.end());
		tris.erase(std::unique(tris.begin(), tris.end()), tris.end());
		std::vector<int32_t> own, ids;
		for (const int32_t t : tris) {
			Vector3 p[3];
			for (int k = 0; k < 3; ++k) p[k] = into.xform(v[ix[t * 3 + k]]) / size;
			const Vector3 a = p[0].min(p[1]).min(p[2]), b = p[0].max(p[1]).max(p[2]);
			if (a.x > 0.5 || a.y > 0.5 || a.z > 0.5 || b.x < -0.5 || b.y < -0.5 || b.z < -0.5) continue;
			for (int k = 0; k < 3; ++k) {
				const int32_t g = ix[t * 3 + k];
				if (place[g] < 0) place[g] = int32_t(own.size()), own.push_back(g);
				ids.push_back(place[g]);
			}
		}
		if (ids.empty()) continue;
		const int64_t m = int64_t(own.size());
		PackedVector3Array pv, pn;
		PackedVector2Array uv, uv2;
		PackedFloat32Array ta;
		PackedColorArray co;
		PackedInt32Array pi;
		pv.resize(m), pn.resize(m), uv.resize(m), uv2.resize(m), ta.resize(m * 4), co.resize(m), pi.resize(int64_t(ids.size()));
		std::copy(ids.begin(), ids.end(), pi.ptrw());
		const Vector3 side = at.basis.get_column(0).normalized(), up = at.basis.get_column(1).normalized() * real_t(0.5) + Vector3(0.5, 0.5, 0.5);
		Vector3 *wv = pv.ptrw(), *wn = pn.ptrw();
		Vector2 *wu = uv.ptrw(), *wu2 = uv2.ptrw();
		float *wt = ta.ptrw();
		Color *wc = co.ptrw();
		for (int64_t k = 0; k < m; ++k) {
			const int32_t g = own[k];
			const Vector3 q = into.xform(v[g]) / size + Vector3(0.5, 0.5, 0.5);
			wv[k] = v[g], wn[k] = nor[g], wu[k] = Vector2(q.x, q.z), wu2[k] = Vector2(q.y, steep);
			wt[k * 4] = side.x, wt[k * 4 + 1] = side.y, wt[k * 4 + 2] = side.z, wt[k * 4 + 3] = 1.0f;
			wc[k] = Color(up.x, up.y, up.z);
			place[g] = -1;
		}
		Array a;
		a.resize(Mesh::ARRAY_MAX);
		a[Mesh::ARRAY_VERTEX] = pv;
		a[Mesh::ARRAY_NORMAL] = pn;
		a[Mesh::ARRAY_TANGENT] = ta;
		a[Mesh::ARRAY_COLOR] = co;
		a[Mesh::ARRAY_TEX_UV] = uv;
		a[Mesh::ARRAY_TEX_UV2] = uv2;
		a[Mesh::ARRAY_INDEX] = pi;
		out[n] = a;
	}
	return out;
}

namespace {

constexpr int STREW_ROW = 25;

// A number 0 to 1 for a point and a use of it: the same at every load.
struct Chance {
	uint32_t s;
	float next() {
		s += 0x9E3779B9u;
		uint32_t z = s;
		z = (z ^ (z >> 16)) * 0x85EBCA6Bu;
		z = (z ^ (z >> 13)) * 0xC2B2AE35u;
		z ^= z >> 16;
		return float(z >> 8) / 16777216.0f;
	}
};

}  // namespace

Array SwGround::strew(const Dictionary &field, const PackedFloat32Array &kinds, int each, double share, int seed) {
	Array out;
	const Vector2i n = field.get("samples", Vector2i());
	const PackedFloat32Array raw = field.get("raw", PackedFloat32Array());
	const PackedByteArray strewn = field.get("clutter", PackedByteArray());
	const int64_t count = int64_t(n.x) * n.y;
	if (n.x < 2 || n.y < 2 || raw.size() < count || strewn.size() < count * 8 || kinds.size() < STREW_ROW) return out;
	const double d = field.get("density", 1.0), unit = field.get("unit", 1.0);
	const Vector3 p = field.get("position", Vector3());
	const Quaternion rot = field.get("rotation", Quaternion());
	const float *h = raw.ptr(), *rows = kinds.ptr();
	const uint8_t *s = strewn.ptr();
	std::vector<std::vector<const float *>> of(256);
	for (int64_t k = 0; k + STREW_ROW <= kinds.size(); k += STREW_ROW) {
		const int slot = int(rows[k]);
		if (slot >= 0 && slot < 256) of[size_t(slot)].push_back(rows + k);
	}

	// where the field has a hole nothing grows
	std::vector<uint8_t> floor(size_t(count), field.has("triangles") ? 0 : 1);
	if (field.has("triangles")) {
		const PackedInt32Array list = field["triangles"];
		const int32_t *t = list.ptr();
		for (int64_t k = 0; k + 2 < list.size(); k += 3) {
			const int32_t a = t[k], b = t[k + 1], c = t[k + 2];
			if (std::min({a, b, c}) < 0 || std::max({a, b, c}) >= count) continue;
			floor[size_t(std::min({a, b, c}) / n.x) * size_t(n.x) + size_t(std::min({a % n.x, b % n.x, c % n.x}))] = 1;
		}
	}

	if (each <= 0) each = std::max(n.x, n.y);
	const double cell = 1.0 / d;
	for (int y0 = 0; y0 < n.y - 1; y0 += each)
		for (int x0 = 0; x0 < n.x - 1; x0 += each) {
			std::map<int, std::vector<float>> made;
			for (int j = y0; j < std::min(y0 + each, n.y - 1); ++j)
				for (int i = x0; i < std::min(x0 + each, n.x - 1); ++i) {
					const int64_t at = int64_t(j) * n.x + i;
					if (!floor[size_t(at)]) continue;
					Chance r{uint32_t(seed) * 0x9E3779B1u ^ uint32_t(j) * 0x85EBCA77u ^ uint32_t(i) * 0xC2B2AE3Du};
					const double h00 = h[at], h10 = h[at + 1], h01 = h[at + n.x], h11 = h[at + n.x + 1];
					// a lot for each place a plant of 0.25 m radius has in the cell, and the thinner ones oftener
					for (int lot = 0; lot < 4; ++lot) {
						const float u = r.next(), v = r.next(), which = r.next(), one = r.next(), keep = r.next();
						// the corner's list, the nearer the likelier: the edges of a growth come out uneven, no steps
						const int64_t from = at + (r.next() < u ? 1 : 0) + (r.next() < v ? n.x : 0);
						const uint8_t *e = s + from * 8;
						float w = which * 255.0f;
						int slot = -1;
						float weight = 0;
						for (int k = 0; k < 4; ++k) {
							if (w < e[4 + k]) {
								slot = e[k], weight = e[4 + k] / 255.0f;
								break;
							}
							w -= e[4 + k];
						}
						if (slot < 0 || of[size_t(slot)].empty()) continue;
						const auto &list = of[size_t(slot)];
						const float *q = list[std::min(size_t(one * float(list.size())), list.size() - 1)];
						const double wide = std::max(double(q[2]) * 2.0, 0.05);
						if (keep * 4.0 >= cell * cell / (wide * wide) * q[3] * share) continue;
						const Vector3 nor = Vector3(real_t(((h00 - h10) * (1 - v) + (h01 - h11) * v) * unit * d),
													real_t(((h00 - h01) * (1 - u) + (h10 - h11) * u) * unit * d), 1).normalized();
						const double slope = std::acos(std::clamp(double(nor.z), -1.0, 1.0));
						if (q[19] >= 0 && (slope < q[18] || slope > q[19])) continue;
						if (q[20] > 0) {
							const Vector3 to(real_t(std::cos(q[21]) * std::cos(q[22])), real_t(std::cos(q[21]) * std::sin(q[22])), real_t(std::sin(q[21])));
							if (std::acos(std::clamp(double(nor.dot(to)), -1.0, 1.0)) > q[23]) continue;
						}
						const float scale = (q[4] + q[5] * r.next()) * (q[24] + (1.0f - q[24]) * weight);
						const Vector3 size(scale * (q[6] + q[7] * r.next()), scale * (q[8] + q[9] * r.next()), scale * (q[10] + q[11] * r.next()));
						const double up = q[12] + q[13] * r.next(), lean = q[14] * r.next(), lean_to = Math_TAU * r.next(), turn = q[15] + q[16] * r.next();
						if (size.x <= 0 || size.y <= 0 || size.z <= 0) continue;
						Quaternion way = Quaternion(Vector3(0, 0, 1), nor) * Quaternion(Vector3(real_t(std::cos(lean_to)), real_t(std::sin(lean_to)), 0), real_t(lean)) *
										 Quaternion(Vector3(0, 0, 1), real_t(turn));
						const Basis b = Basis(rot * way) * Basis::from_scale(size);
						const double high = (h00 * (1 - u) * (1 - v) + h10 * u * (1 - v) + h01 * (1 - u) * v + h11 * u * v) * unit;
						const Vector3 o = p + rot.xform(Vector3(real_t((i + u) * cell), real_t((j + v) * cell), real_t(high + up)));
						auto &to = made[int(q[1])];
						for (int c = 0; c < 3; ++c) to.insert(to.end(), {float(b.rows[c].x), float(b.rows[c].y), float(b.rows[c].z), float(o[c])});
					}
				}
			if (made.empty()) continue;
			Array piece;
			for (auto &m : made) {
				PackedFloat32Array a;
				a.resize(int64_t(m.second.size()));
				std::copy(m.second.begin(), m.second.end(), a.ptrw());
				piece.push_back(Array::make(m.first, a, int(m.second.size() / 12)));
			}
			out.push_back(piece);
		}
	return out;
}

void SwGround::_bind_methods() {
	ClassDB::bind_static_method("SwGround", D_METHOD("strew", "field", "kinds", "each", "share", "seed"), &SwGround::strew);
	ClassDB::bind_static_method("SwGround", D_METHOD("patches", "field", "boxes"), &SwGround::patches);
	ClassDB::bind_static_method("SwGround", D_METHOD("pieces", "field", "each"), &SwGround::pieces);
}
