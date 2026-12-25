#include "collision.h"

#include <cmath>
#include <string>

#include "../bytes.h"
#include "record.h"
#include "sno_store.h"
#include "types.h"

namespace sw::game {

using json::Value;

namespace {

float num(const Value &v, const char *k) {
	auto x = v.find(k);
	return x && x->kind == Value::Kind::Number ? float(x->num) : 0.0f;
}

}  // namespace

std::vector<CollisionMesh> collision_from_record(const Value &a) {
	std::vector<CollisionMesh> out;
	auto st = a.find("tStructure");
	auto ms = st ? st->find("ptCollisionMeshes") : nullptr;
	if (!ms || !ms->is_array()) return out;
	for (auto &m : ms->items) {
		CollisionMesh c;
		c.flags = uint32_t(num(m, "uFlags"));
		if (auto vs = m.find("ptDominoVertices"); vs && vs->is_array())
			for (auto &v : vs->items) c.vertices.push_back({num(v, "x"), num(v, "y"), num(v, "z")});
		if (auto ts = m.find("ptDominoTriangles"); ts && ts->is_array())
			for (auto &t : ts->items) {
				std::array<uint32_t, 3> i{uint32_t(num(t, "i1")), uint32_t(num(t, "i2")), uint32_t(num(t, "i3"))};
				if (i[0] >= c.vertices.size() || i[1] >= c.vertices.size() || i[2] >= c.vertices.size()) continue;
				c.triangles.push_back(i);
				c.game_flags.push_back(uint16_t(num(t, "dwGameFlags")));
				c.material.push_back(uint16_t(num(t, "dwMaterialId")));
				c.include_mask.push_back(uint16_t(num(t, "dwIncludeMask")));
			}
		out.push_back(std::move(c));
	}
	return out;
}

std::vector<CollisionHeightField> heightfields_from_record(const Value &a) {
	std::vector<CollisionHeightField> out;
	auto st = a.find("tStructure");
	auto sd = st ? st->find("ptSceneData") : nullptr;
	if (!sd || !sd->is_array()) return out;
	for (auto &d : sd->items) {
		auto hs = d.find("ptCollisionHeightFields");
		if (!hs || !hs->is_array()) continue;
		for (auto &h : hs->items) {
			CollisionHeightField f;
			if (auto t = h.find("transform")) {
				if (auto q = t->find("q")) f.rotation = {num(*q, "x"), num(*q, "y"), num(*q, "z"), num(*q, "w")};
				if (auto p = t->find("wp"); p && p->is_array() && p->items.size() >= 3)
					for (size_t k = 0; k < 3; ++k) f.position[k] = float(p->items[k].num);
			}
			f.water = num(h, "fWater") != 0, f.landscape = num(h, "fLandscape") != 0;
			if (auto m = h.find("heightDataMirror")) {
				f.count_x = int(num(*m, "countX")), f.count_y = int(num(*m, "countY"));
				f.cell = num(*m, "cellWidth"), f.scale = num(*m, "scale");
			}
			auto s = h.find("ptDominoHeightSamples");
			if (!s || !s->is_array() || f.count_x <= 0 || f.count_y <= 0 || s->items.size() != size_t(f.count_x) * size_t(f.count_y)) continue;
			// The file stores the samples column-major (index i*count_y + j, i along x). We expose
			// them row-major so heights[j*count_x + i] is the sample at (i, j) (docs/09 W9b).
			f.heights.resize(s->items.size());
			f.game_flags.resize(s->items.size());
			f.sample_flags.resize(s->items.size());
			for (int i = 0; i < f.count_x; ++i)
				for (int j = 0; j < f.count_y; ++j) {
					size_t src = size_t(i) * size_t(f.count_y) + size_t(j);
					size_t dst = size_t(j) * size_t(f.count_x) + size_t(i);
					f.heights[dst] = num(s->items[src], "height") * f.scale;
					f.game_flags[dst] = uint8_t(num(s->items[src], "gameFlags"));
					f.sample_flags[dst] = uint8_t(num(s->items[src], "unk_38adf8e"));
				}
			out.push_back(std::move(f));
		}
	}
	return out;
}

Collision load_collision_all(SnoStore &store, const TypeDefs &defs, int32_t appearance) {
	auto rec = store.record(appearance);
	if (!rec) throw FormatError("SNO " + std::to_string(appearance) + " is not in the storage");
	RecordReader rr(defs);
	auto payload = store.try_read(Part::Payload, appearance);
	rr.external = payload ? &*payload : nullptr;
	Value a = rr.read_record(*rec, store.record_format_hash(appearance));
	rr.external = nullptr;
	return {collision_from_record(a), heightfields_from_record(a)};
}

std::vector<CollisionMesh> load_collision(SnoStore &store, const TypeDefs &defs, int32_t appearance) {
	auto rec = store.record(appearance);
	if (!rec) throw FormatError("SNO " + std::to_string(appearance) + " is not in the storage");
	RecordReader rr(defs);
	auto payload = store.try_read(Part::Payload, appearance);
	rr.external = payload ? &*payload : nullptr;
	Value a = rr.read_record(*rec, store.record_format_hash(appearance));
	rr.external = nullptr;
	return collision_from_record(a);
}

float collision_normal_z(const CollisionMesh &m, size_t t) {
	auto &p0 = m.vertices[m.triangles[t][0]], &p1 = m.vertices[m.triangles[t][1]], &p2 = m.vertices[m.triangles[t][2]];
	float ax = p1[0] - p0[0], ay = p1[1] - p0[1], az = p1[2] - p0[2];
	float bx = p2[0] - p0[0], by = p2[1] - p0[1], bz = p2[2] - p0[2];
	float nx = ay * bz - az * by, ny = az * bx - ax * bz, nz = ax * by - ay * bx;
	float l = std::sqrt(nx * nx + ny * ny + nz * nz);
	return l > 0 ? nz / l : 0.0f;
}

}  // namespace sw::game
