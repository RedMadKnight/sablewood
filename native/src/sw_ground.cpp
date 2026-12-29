#include "sw_ground.h"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <algorithm>
#include <cmath>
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

void SwGround::_bind_methods() {
	ClassDB::bind_static_method("SwGround", D_METHOD("pieces", "field", "each"), &SwGround::pieces);
}
