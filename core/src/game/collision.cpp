#include "collision.h"
#include "model_export.h"

#include <cmath>
#include <cstring>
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

// Plain numbers of an array's elements, taken by the type's own field offsets. A scene's collision
// holds some hundred thousand vertices and triangles: as a tree of named values they took a second
// or two, and the thread that reads the game's files with them.
struct Columns {
	const uint8_t *data = nullptr;
	size_t count = 0, stride = 0;
	struct Field {
		size_t offset = 0;
		Dt dt = Dt::Null;   // Null: the element has no such field (0, as num() above)
	};
	std::vector<Field> fields;

	// False when a field is of a kind not read here (the array is then read as any other).
	bool set(const TypeDef &element, const uint8_t *d, size_t size, const std::vector<const char *> &names) {
		stride = element.size;
		if (stride == 0 || size % stride) return false;
		data = d, count = size / stride;
		for (const char *n : names) {
			Field f;
			for (auto &e : element.fields)
				if (e.name == n) {
					f = {size_t(e.offset), e.type.empty() || e.serialized_bits == 1 ? Dt::Other : dt_of(e.type[0])};
					break;
				}
			size_t w = f.dt == Dt::Null || f.dt == Dt::Byte ? 1 : f.dt == Dt::Word ? 2 : f.dt == Dt::Int || f.dt == Dt::Uint || f.dt == Dt::Enum || f.dt == Dt::Float ? 4 : 0;
			if (w == 0 || f.offset + w > stride) return false;
			fields.push_back(f);
		}
		return true;
	}
	float at(size_t row, size_t k) const {
		const uint8_t *p = data + row * stride + fields[k].offset;
		switch (fields[k].dt) {
			case Dt::Byte: return float(*p);
			case Dt::Word: return float(rd_u16le(p));
			case Dt::Int:
			case Dt::Enum: return float(double(int32_t(rd_u32le(p))));
			case Dt::Uint: return float(double(rd_u32le(p)));
			case Dt::Float: {
				uint32_t u = rd_u32le(p);
				float f;
				std::memcpy(&f, &u, 4);
				return f;
			}
			default: return 0.0f;
		}
	}
	const TypeDefs *defs = nullptr;
	Dt dt_of(uint32_t type) const {
		const TypeDef *t = defs->find(type);
		return t && t->basic ? t->dt : Dt::Other;
	}
};

const std::vector<const char *> VERTEX = {"x", "y", "z"}, TRIANGLE = {"i1", "i2", "i3", "dwGameFlags", "dwMaterialId", "dwIncludeMask"};

bool has_field(const TypeDef &t, const char *name) {
	for (auto &f : t.fields)
		if (f.name == name) return true;
	return false;
}

}  // namespace

// `taken`: the arrays read as columns; the tree holds their numbers (load_collision).
static std::vector<CollisionMesh> meshes_from(const Value &a, const std::vector<Columns> &taken) {
	std::vector<CollisionMesh> out;
	auto st = a.find("tStructure");
	auto ms = st ? st->find("ptCollisionMeshes") : nullptr;
	if (!ms || !ms->is_array()) return out;
	for (auto &m : ms->items) {
		CollisionMesh c;
		c.flags = uint32_t(num(m, "uFlags"));
		if (auto vs = m.find("ptDominoVertices"); vs && vs->is_array())
			for (auto &v : vs->items) c.vertices.push_back({num(v, "x"), num(v, "y"), num(v, "z")});
		else if (vs && vs->kind == Value::Kind::Number) {
			auto &k = taken.at(size_t(vs->integer));
			c.vertices.reserve(k.count);
			for (size_t i = 0; i < k.count; ++i) c.vertices.push_back({k.at(i, 0), k.at(i, 1), k.at(i, 2)});
		}
		if (auto ts = m.find("ptDominoTriangles"); ts && ts->is_array())
			for (auto &t : ts->items) {
				std::array<uint32_t, 3> i{uint32_t(num(t, "i1")), uint32_t(num(t, "i2")), uint32_t(num(t, "i3"))};
				if (i[0] >= c.vertices.size() || i[1] >= c.vertices.size() || i[2] >= c.vertices.size()) continue;
				c.triangles.push_back(i);
				c.game_flags.push_back(uint16_t(num(t, "dwGameFlags")));
				c.material.push_back(uint16_t(num(t, "dwMaterialId")));
				c.include_mask.push_back(uint16_t(num(t, "dwIncludeMask")));
			}
		else if (ts && ts->kind == Value::Kind::Number) {
			auto &k = taken.at(size_t(ts->integer));
			c.triangles.reserve(k.count), c.game_flags.reserve(k.count), c.material.reserve(k.count), c.include_mask.reserve(k.count);
			for (size_t t = 0; t < k.count; ++t) {
				std::array<uint32_t, 3> i{uint32_t(k.at(t, 0)), uint32_t(k.at(t, 1)), uint32_t(k.at(t, 2))};
				if (i[0] >= c.vertices.size() || i[1] >= c.vertices.size() || i[2] >= c.vertices.size()) continue;
				c.triangles.push_back(i);
				c.game_flags.push_back(uint16_t(k.at(t, 3)));
				c.material.push_back(uint16_t(k.at(t, 4)));
				c.include_mask.push_back(uint16_t(k.at(t, 5)));
			}
		}
		out.push_back(std::move(c));
	}
	return out;
}

std::vector<CollisionMesh> collision_from_record(const Value &a) { return meshes_from(a, {}); }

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

bool look_draws(SnoStore &store, const TypeDefs &defs, int32_t appearance, int look) {
	if (look > 0) look = int(look_place(size_t(look)));   // (a variant changes the materials, not the parts, A7c)
	auto rec = store.record(appearance);
	if (!rec) return true;
	RecordReader rr(defs);
	rr.keep = [](const TypeDef &t, const FieldDef &f) { return !has_field(t, "ptAppearanceMaterials") || f.name == "ptAppearanceMaterials"; };
	Value a = rr.read_record(*rec, store.record_format_hash(appearance));
	auto ms = a.find("ptAppearanceMaterials");
	if (!ms || !ms->is_array() || ms->items.empty()) return true;
	for (auto &m : ms->items) {
		auto of = m.find("ptSOAs");
		if (!of || !of->is_array() || look < 0 || size_t(look) >= of->items.size()) return true;
		auto &l = of->items[size_t(look)];
		auto mat = l.find("snoMaterial");
		if ((uint32_t(num(l, "dwFlags")) & 1) && mat && !mat->is_null()) return true;
	}
	return false;
}

size_t worn_look(SnoStore &store, const TypeDefs &defs, int32_t appearance, size_t look, size_t variant) {
	if (variant == 0 || variant >= 0x4000 || appearance <= 0) return look;
	auto rec = store.record(appearance);
	if (!rec) return look;
	RecordReader rr(defs);
	rr.keep = [](const TypeDef &t, const FieldDef &f) { return !has_field(t, "ptAppearanceMaterials") || f.name == "ptAppearanceMaterials"; };
	Value a = rr.read_record(*rec, store.record_format_hash(appearance));
	auto ms = a.find("ptAppearanceMaterials");
	if (!ms || !ms->is_array()) return look;
	for (auto &m : ms->items) {
		auto of = m.find("ptSOAs");
		if (!of || !of->is_array() || look >= of->items.size()) continue;
		auto vs = of->items[look].find("arVariantMaterials");
		if (vs && vs->is_array() && variant < vs->items.size() && !vs->items[variant].is_null()) return look | variant << LOOK_VARIANT_SHIFT;
	}
	return look;
}

std::vector<CollisionMesh> load_collision(SnoStore &store, const TypeDefs &defs, int32_t appearance) {
	// (what is there for its shadow alone stops nobody: a cube of these filled the doorway of a hall of Kor Valar)
	if (auto e = store.toc().by_id(appearance); e && is_shadow_blocker(e->name)) return {};
	auto rec = store.record(appearance);
	if (!rec) throw FormatError("SNO " + std::to_string(appearance) + " is not in the storage");
	RecordReader rr(defs);
	auto payload = store.try_read(Part::Payload, appearance);
	rr.external = payload ? &*payload : nullptr;
	// only the way to the meshes is read of the record, and their vertices and triangles as columns
	rr.keep = [](const TypeDef &t, const FieldDef &f) {
		for (const char *on_the_way : {"tStructure", "ptCollisionMeshes"})
			if (has_field(t, on_the_way)) return f.name == on_the_way;
		if (has_field(t, "ptDominoVertices")) return f.name == "uFlags" || f.name == "ptDominoVertices" || f.name == "ptDominoTriangles";
		return true;
	};
	std::vector<Columns> taken;
	rr.bulk = [&](const FieldDef &f, const TypeDef &element, const uint8_t *data, size_t size) {
		const bool vertices = f.name == "ptDominoVertices";
		if (!vertices && f.name != "ptDominoTriangles") return json::make_null();
		Columns c;
		c.defs = &defs;
		if (!c.set(element, data, size, vertices ? VERTEX : TRIANGLE)) return json::make_null();
		taken.push_back(std::move(c));
		return json::make_int(int64_t(taken.size()) - 1);
	};
	Value a = rr.read_record(*rec, store.record_format_hash(appearance));
	return meshes_from(a, taken);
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
