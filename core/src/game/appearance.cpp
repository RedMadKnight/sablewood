#include "appearance.h"
#include "hardpoint_names.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#include "../bcn.h"

namespace sw::game {

using json::Value;

// ---- vertex formats (A2) ----

uint32_t vertex_format_size(uint32_t f) {
	switch (f) {
		case 0: return 16;  // R32G32B32A32_FLOAT
		case 1: return 12;  // R32G32B32_FLOAT
		case 2:             // R32G32_FLOAT
		case 3:             // R16G16B16A16_SNORM
		case 10: return 8;  // R16G16B16A16_FLOAT
		case 4:             // R8G8B8A8_UINT
		case 5:             // R8G8B8A8_UNORM
		case 6:             // R32_FLOAT
		case 7:             // R16G16_FLOAT
		case 8:             // R8G8B8A8_SNORM
		case 9: return 4;   // R32_UINT
		default: return 0;
	}
}

bool decode_vertex_element(const uint8_t *p, uint32_t f, float o[4]) {
	auto f32 = [&](int i) {
		float v;
		std::memcpy(&v, p + 4 * i, 4);
		return v;
	};
	auto h16 = [&](int i) { return bcn::half_to_float(uint16_t(p[2 * i] | p[2 * i + 1] << 8)); };
	auto s16 = [&](int i) { return std::max(float(int16_t(p[2 * i] | p[2 * i + 1] << 8)) / 32767.f, -1.f); };
	o[0] = o[1] = o[2] = 0, o[3] = 1;
	switch (f) {
		case 0: o[0] = f32(0), o[1] = f32(1), o[2] = f32(2), o[3] = f32(3); return true;
		case 1: o[0] = f32(0), o[1] = f32(1), o[2] = f32(2); return true;
		case 2: o[0] = f32(0), o[1] = f32(1); return true;
		case 3: o[0] = s16(0), o[1] = s16(1), o[2] = s16(2), o[3] = s16(3); return true;
		case 4: o[0] = p[0], o[1] = p[1], o[2] = p[2], o[3] = p[3]; return true;
		case 5: o[0] = p[0] / 255.f, o[1] = p[1] / 255.f, o[2] = p[2] / 255.f, o[3] = p[3] / 255.f; return true;
		case 6: o[0] = f32(0); return true;
		case 7: o[0] = h16(0), o[1] = h16(1); return true;
		case 8:
			for (int i = 0; i < 4; ++i) o[i] = std::max(float(int8_t(p[i])) / 127.f, -1.f);
			return true;
		case 9: {
			uint32_t v;
			std::memcpy(&v, p, 4);
			o[0] = float(v);
			return true;
		}
		case 10: o[0] = h16(0), o[1] = h16(1), o[2] = h16(2), o[3] = h16(3); return true;
		default: return false;
	}
}

const VertexElement *VertexBuffer::element(VertexSemantic s) const {
	for (auto &e : elements)
		if (e.semantic == uint32_t(s)) return &e;
	return nullptr;
}

// ---- record ----

namespace {

int64_t num(const Value &o, const char *k, int64_t def = 0) {
	auto v = o.find(k);
	return v ? v->as_int(def) : def;
}
double flt(const Value *v) { return v && v->kind == Value::Kind::Number ? v->num : 0.0; }
const Value &arr(const Value &o, const char *k) {
	static const Value empty = json::make_array();
	auto v = o.find(k);
	return v && v->is_array() ? *v : empty;
}
int32_t sno_of(const Value *v) {
	if (!v || v->is_null()) return -1;
	if (v->is_object()) return int32_t(num(*v, "sno", -1));
	return int32_t(v->as_int(-1));
}
void range_of(const Value *v, uint32_t &off, uint32_t &size) {
	off = size = 0;
	if (!v || !v->is_object()) return;
	off = uint32_t(num(*v, "external_offset"));
	size = uint32_t(num(*v, "external_size"));
}
Transform transform_of(const Value *v) {
	Transform t;
	if (!v) return t;
	if (auto q = v->find("q")) t.q = {float(flt(q->find("x"))), float(flt(q->find("y"))), float(flt(q->find("z"))), float(flt(q->find("w")))};
	if (auto p = v->find("wp"); p && p->items.size() == 3) t.p = {float(p->items[0].num), float(p->items[1].num), float(p->items[2].num)};
	if (auto s = v->find("vScale"); s && s->items.size() == 3) t.s = {float(s->items[0].num), float(s->items[1].num), float(s->items[2].num)};
	return t;
}

std::array<float, 4> vec4_of(const Value &v) {
	std::array<float, 4> r{0, 0, 0, 0};
	for (size_t k = 0; k < 4 && k < v.items.size(); ++k) r[k] = float(v.items[k].num);
	return r;
}

Cloth cloth_of(const Value &c) {
	Cloth cl;
	if (auto m = c.find("clothDataMirror")) {
		std::string n;
		for (auto &ch : arr(*m, "name").items)
			if (ch.as_int()) n.push_back(char(ch.as_int()));
		cl.name = n;
		cl.vertex_count = uint32_t(num(*m, "vertexCount"));
		cl.kinematic_count = uint32_t(num(*m, "kinematicCount"));
	}
	const uint32_t nv = cl.vertex_count;
	auto &bv = arr(c, "ptBindVertices");
	auto &im = arr(c, "ptInvMasses");
	if (bv.items.size() < nv || im.items.size() < nv) throw FormatError("cloth " + cl.name + ": fewer vertices than vertexCount");
	for (uint32_t v = 0; v < nv; ++v) {
		auto p = vec4_of(bv.items[v]);
		cl.bind.insert(cl.bind.end(), {p[0], p[1], p[2]});
		cl.inv_mass.push_back(float(im.items[v].num));
	}
	// Drivers: ptDriverMap[skeleton bone] = driver; ptDriverInfluences: 4 drivers per vertex.
	std::vector<int32_t> driver_bone;
	auto &dm = arr(c, "ptDriverMap");
	for (size_t b = 0; b < dm.items.size(); ++b) {
		int64_t d = dm.items[b].as_int(0xFFFF);
		if (d == 0xFFFF) continue;
		if (size_t(d) >= driver_bone.size()) driver_bone.resize(size_t(d) + 1, -1);
		driver_bone[size_t(d)] = int32_t(b);
	}
	auto &di = arr(c, "ptDriverInfluences");
	auto &w = arr(c, "ptWeights");
	for (uint32_t v = 0; v < nv; ++v) {
		auto wv = v < w.items.size() ? vec4_of(w.items[v]) : std::array<float, 4>{1, 0, 0, 0};
		for (int k = 0; k < 4; ++k) {
			size_t at = size_t(v) * 4 + k;
			int64_t d = at < di.items.size() ? di.items[at].as_int(-1) : -1;
			cl.drivers.push_back(d >= 0 && size_t(d) < driver_bone.size() ? driver_bone[size_t(d)] : -1);
			cl.weights.push_back(wv[k]);
		}
	}
	auto &fo = arr(c, "ptFollowerIndices");
	auto &ti = arr(c, "ptTangentIndices");
	for (uint32_t v = 0; v < nv; ++v) {
		int64_t f = v < fo.items.size() ? fo.items[v].as_int(0xFFFF) : 0xFFFF;
		cl.follower.push_back(f == 0xFFFF ? -1 : int32_t(f));
		int64_t t = v < ti.items.size() ? ti.items[v].as_int(0xFFFF) : 0xFFFF;
		cl.tangent.push_back(t == 0xFFFF || t >= int64_t(nv) ? -1 : int32_t(t));
	}
	auto &pa = arr(c, "ptParentIndices");
	auto &kr = arr(c, "ptKinematicRoots");
	auto &al = arr(c, "ptAttachmentLengths");
	for (uint32_t v = 0; v < nv; ++v) {
		int64_t p = v < pa.items.size() ? pa.items[v].as_int(0xFFFF) : 0xFFFF;
		int64_t r = v < kr.items.size() ? kr.items[v].as_int(0xFFFF) : 0xFFFF;
		cl.parent.push_back(p >= int64_t(nv) ? -1 : int32_t(p));
		cl.root.push_back(r >= int64_t(nv) ? -1 : int32_t(r));
		cl.tether.push_back(v < al.items.size() ? float(al.items[v].num) : 0.f);
	}
	auto &le = arr(c, "ptLevels");
	auto &bl = arr(c, "ptBlendWeights");
	auto &an = arr(c, "ptAnimBlendFractions");
	for (uint32_t v = 0; v < nv; ++v) {
		cl.levels.push_back(v < le.items.size() ? int32_t(le.items[v].as_int()) : 0);
		cl.blend.push_back(v < bl.items.size() ? float(bl.items[v].num) : 1.f);
		cl.anim.push_back(v < an.items.size() ? float(an.items[v].num) : 0.f);
	}
	// the clusters are ranges of the list with its padding in
	std::vector<uint8_t> kind;
	const char *const clusters[] = {"ptWarpClusters", "ptWeftClusters", "ptShearClusters", "ptBendClusters"};
	for (uint8_t k = 0; k < 4; ++k)
		for (auto &g : arr(c, clusters[k]).items)
			for (size_t i = size_t(num(g, "startIndex")); i < size_t(num(g, "endIndex")); ++i) {
				if (i >= kind.size()) kind.resize(i + 1, 0);
				kind[i] = k;
			}
	auto &ci = arr(c, "ptConstraintIndices");
	auto &cl_len = arr(c, "ptConstraintLengths");
	for (size_t i = 0; i + 1 < ci.items.size() && i / 2 < cl_len.items.size(); i += 2) {
		uint32_t a0 = uint32_t(ci.items[i].as_int()), a1 = uint32_t(ci.items[i + 1].as_int());
		if (a0 == nv && a1 == nv) continue;  // A10: padding, the clusters are filled up to 8 with (vertexCount, vertexCount)
		if (a0 >= nv || a1 >= nv) throw FormatError("cloth " + cl.name + ": a constraint names a vertex past vertexCount");
		cl.constraints.insert(cl.constraints.end(), {a0, a1});
		cl.lengths.push_back(float(cl_len.items[i / 2].num));
		cl.kinds.push_back(i / 2 < kind.size() ? kind[i / 2] : 0);
	}
	for (auto &t : arr(c, "ptTriangles").items) cl.triangles.push_back(uint32_t(t.as_int()));
	auto place = [](const Value &def, Transform &local) {
		if (auto lt = def.find("localTransform")) {
			// A10b: the fields are stored the other way round: "q" holds the centre, "p" the rotation.
			auto centre = lt->find("q");
			auto rot = lt->find("p");
			if (rot) local.q = vec4_of(*rot);
			if (centre) {
				auto pv = vec4_of(*centre);
				local.p = {pv[0], pv[1], pv[2]};
			}
		}
	};
	for (auto &pp : arr(c, "ptPlaneDefs").items) {
		ClothPlane k;
		k.bone = int32_t(num(pp, "boneIndex", -1));
		place(pp, k.local);
		k.friction = float(flt(pp.find("friction")));
		cl.planes.push_back(k);
	}
	for (auto &cp : arr(c, "ptCapsuleDefs").items) {
		ClothCapsule k;
		k.bone = int32_t(num(cp, "boneIndex", -1));
		place(cp, k.local);
		k.friction = float(flt(cp.find("friction")));
		if (auto sc = cp.find("scale")) {
			auto sv = vec4_of(*sc);
			k.local.s = {sv[0], sv[1], sv[2]};
		}
		k.radius1 = float(flt(cp.find("radius1"))), k.radius2 = float(flt(cp.find("radius2"))), k.height = float(flt(cp.find("height")));
		cl.capsules.push_back(k);
	}
	return cl;
}

}  // namespace

Appearance Appearance::from_record(int32_t id, const std::string &name, const Value &r) {
	auto type = r.find("__type");
	if (!type || type->as_string() != "AppearanceDefinition") throw FormatError("SNO " + std::to_string(id) + " is not an AppearanceDefinition");
	Appearance a;
	a.id = id;
	a.name = name;
	const Value *st = r.find("tStructure");
	if (!st) throw FormatError("appearance " + std::to_string(id) + " has no tStructure");
	if (auto b = st->find("aabbBounds")) {
		auto &wp = arr(*b, "wp");
		auto &ext = arr(*b, "wvExt");
		for (size_t i = 0; i < 3 && i < wp.items.size() && i < ext.items.size(); ++i) a.center[i] = float(wp.items[i].num), a.extent[i] = float(ext.items[i].num);
	}
	for (auto &c : arr(*st, "ptChunks").items) {
		Chunk ch;
		for (auto &vb : arr(c, "ptChunkVertexBuffers").items) {
			VertexBuffer b;
			b.format = int32_t(num(vb, "eVBFormat"));
			b.stride = uint32_t(num(vb, "dwVertStride"));
			b.optional = num(vb, "fOptional") != 0;
			for (auto &e : arr(vb, "ptVertexElems").items)
				b.elements.push_back({uint32_t(num(e, "eSemantic")), uint32_t(num(e, "eFormat")), uint32_t(num(e, "nOffset"))});
			range_of(vb.find("ptChunkVertices"), b.offset, b.size);
			ch.vertex_buffers.push_back(std::move(b));
		}
		for (auto &ib : arr(c, "ptChunkIndexBuffers").items) {
			IndexBuffer b;
			b.optional = num(ib, "fOptional") != 0;
			range_of(ib.find("pdwChunkIndices"), b.offset, b.size);
			ch.index_buffers.push_back(b);
		}
		for (auto &l : arr(c, "ptLODs").items) {
			Lod lod;
			lod.distance = float(flt(l.find("flLODDistance")));
			for (auto &so : arr(l, "ptSubObjects").items) {
				SubObject s;
				s.flags = uint32_t(num(so, "dwFlags"));
				s.hash = uint32_t(num(so, "dwSubObjectHash"));
				s.material = int32_t(num(so, "nMaterialIndex"));
				s.vertex_buffer = int32_t(num(so, "nVertBufferIndex"));
				s.index_buffer = int32_t(num(so, "nIndexBufferIndex"));
				s.bone_parent = int32_t(num(so, "nSubObjectBoneParentIndex", -1));
				if (auto &cd = arr(so, "ptClothData"); !cd.items.empty()) {
					s.cloth = int32_t(a.cloth.size());
					a.cloth.push_back(cloth_of(cd.items[0]));
				}
				uint32_t stride = s.vertex_buffer >= 0 && size_t(s.vertex_buffer) < ch.vertex_buffers.size() ? ch.vertex_buffers[s.vertex_buffer].stride : 0;
				for (auto &sg : arr(so, "ptSegments").items) {
					Segment g;
					for (auto &b : arr(sg, "pBoneIDs").items) g.bones.push_back(int32_t(b.as_int(-1)));
					g.vertex_count = uint32_t(num(sg, "nVertCount"));
					uint32_t vo = uint32_t(num(sg, "nVertOffset"));
					if (stride && vo % stride) throw FormatError("appearance " + std::to_string(id) + ": a segment's vertex offset is not a whole vertex");
					g.first_vertex = stride ? vo / stride : 0;  // A3: nVertOffset is in bytes
					g.index_count = uint32_t(num(sg, "nIndexCount"));
					g.index_offset = uint32_t(num(sg, "nIndexOffset"));
					s.segments.push_back(std::move(g));
				}
				lod.sub_objects.push_back(std::move(s));
			}
			ch.lods.push_back(std::move(lod));
		}
		a.chunks.push_back(std::move(ch));
	}
	auto &bd = arr(*st, "ptBoneData");
	if (!bd.items.empty())
		for (auto &b : arr(bd.items[0], "ptBoneStructure").items) {
			Bone bone;
			bone.hash = uint32_t(num(b, "dwHash"));
			int64_t p = num(b, "nParentIndex", -1);
			bone.parent = p < 0 || p == 0xFFFF ? -1 : int32_t(p);
			bone.transform = transform_of(b.find("transform"));
			bone.parent_relative = transform_of(b.find("transformParentRel"));
			bone.skinning_inverse = transform_of(b.find("transformSkinningInv"));
			a.bones.push_back(bone);
		}
	for (auto &b : a.bones)
		if (b.parent >= int32_t(a.bones.size())) b.parent = -1;
	if (!bd.items.empty())
		for (auto &h : arr(bd.items[0], "ptHardpoints").items) {
			Hardpoint hp;
			if (auto ti = h.find("tInfo")) hp.hash = uint32_t(num(*ti, "dwHash"));
			int64_t bi = num(h, "nBoneIndex", -1);
			hp.bone = bi < 0 || bi >= int64_t(a.bones.size()) ? -1 : int32_t(bi);
			hp.transform = transform_of(h.find("transform"));
			hp.ignore_parent_orientation = num(h, "bIgnoreParentOrientation") != 0;
			a.hardpoints.push_back(hp);
		}
	for (auto &l : arr(r, "ptAppearanceLooks").items) a.looks.push_back(uint32_t(num(l, "szLookName")));
	for (auto &m : arr(r, "ptAppearanceMaterials").items) {
		AppearanceMaterial am;
		am.hash = uint32_t(num(m, "dwMaterialHash"));
		for (auto &s : arr(m, "ptSOAs").items) {
			am.looks.push_back({uint32_t(num(s, "dwFlags")), sno_of(s.find("snoMaterial")), sno_of(s.find("snoCloth")), sno_of(s.find("snoHighQualityClothOverride")), {}, {}, sno_of(s.find("snoOverrideMaterial")), {}});
			for (auto &c : arr(s, "arMountedClothOverrides").items) am.looks.back().cloth_mounted.push_back(sno_of(&c));
			am.looks.back().effects = sno_of(s.find("snoEffectGroup"));
			if (auto &ms = am.looks.back().cloth_mounted; std::none_of(ms.begin(), ms.end(), [](int32_t c) { return c > 0; })) ms.clear();
			for (auto &c : arr(s, "arAnimClothOverrides").items) {
				ClipCloth cc;
				cc.cloth = sno_of(c.find("snoClothOverride"));
				cc.blend = float(flt(c.find("flBlendTime")));
				for (auto &k : arr(c, "arSnoAnimations").items)
					if (int32_t id = sno_of(&k); id > 0) cc.clips.push_back(id);
				if (cc.cloth > 0 && !cc.clips.empty()) am.looks.back().cloth_clips.push_back(std::move(cc));
			}
			const auto &vs = arr(s, "arVariantMaterials").items;   // A7c
			for (size_t v = 0; v < vs.size(); ++v)
				if (int32_t id = sno_of(&vs[v]); id > 0) {
					am.looks.back().variants.resize(vs.size(), -1);
					am.looks.back().variants[v] = id;
				}
		}
		a.materials.push_back(std::move(am));
	}
	return a;
}

size_t Appearance::lod_count() const {
	size_t n = 0;
	for (auto &c : chunks) n = std::max(n, c.lods.size());
	return n;
}

// ---- meshes ----

std::vector<Mesh> build_meshes(const Appearance &a, const Bytes &payload, size_t lod_index, size_t look, MeshStats *st, bool more_uvs) {
	MeshStats local;
	MeshStats &s = st ? *st : local;
	std::vector<Mesh> out;
	for (size_t ci = 0; ci < a.chunks.size(); ++ci) {
		const Chunk &ch = a.chunks[ci];
		if (ch.lods.empty()) continue;
		const Lod &lod = ch.lods[std::min(lod_index, ch.lods.size() - 1)];
		for (size_t si = 0; si < lod.sub_objects.size(); ++si) {
			const SubObject &so = lod.sub_objects[si];
			if (so.vertex_buffer < 0 || size_t(so.vertex_buffer) >= ch.vertex_buffers.size() || so.index_buffer < 0 ||
				size_t(so.index_buffer) >= ch.index_buffers.size()) {
				++s.bad_ranges;
				continue;
			}
			const VertexBuffer &vb = ch.vertex_buffers[so.vertex_buffer];
			const IndexBuffer &ib = ch.index_buffers[so.index_buffer];
			if (size_t(vb.offset) + vb.size > payload.size() || size_t(ib.offset) + ib.size > payload.size())
				throw FormatError("appearance " + std::to_string(a.id) + ": a buffer lies past the payload (" + std::to_string(payload.size()) + " bytes)");
			Mesh m;
			m.chunk = int32_t(ci), m.sub_object = int32_t(si);
			if (so.material >= 0 && size_t(so.material) < a.materials.size()) {
				auto &looks = a.materials[so.material].looks;
				if (const size_t at = look_place(look); at < looks.size()) {
					m.material = looks[at].worn(look_variant(look)), m.visible = looks[at].visible(), m.over = looks[at].over;
					// (HYPOTHESIS: a part that names nothing under it, or the same one again, has its first look's there)
					if (m.over > 0 && (m.material <= 0 || m.material == m.over)) m.material = looks[0].worn(look_variant(look));
					if (m.material <= 0 || m.material == m.over) m.material = std::max(m.material, m.over), m.over = -1;
				}
			}
			// A6a: a sub-object with no material in this look is not drawn (cloth simulation
			// proxies, for one: they carry ptClothData and no material).
			if (m.material <= 0) {
				m.visible = false;
				++s.no_material;
			} else if (!m.visible) {
				++s.hidden;
			}
			const VertexElement *pos = vb.element(VertexSemantic::Position), *nor = vb.element(VertexSemantic::Normal),
								*uv = vb.element(VertexSemantic::Uv0), *col = vb.element(VertexSemantic::Color0),
								*bi = vb.element(VertexSemantic::BlendIndices), *bw = vb.element(VertexSemantic::BlendWeights),
								*tan = vb.element(VertexSemantic::Tangent);
			auto usable = [&](const VertexElement *e) {
				if (!e) return false;
				uint32_t n = vertex_format_size(e->format);
				if (!n) ++s.unknown_formats;
				return n && e->offset + n <= vb.stride;
			};
			if (!usable(pos)) {
				++s.unknown_formats;
				continue;
			}
			bool has_t = usable(tan);
			bool has_n = usable(nor), has_uv = usable(uv), has_c = usable(col), skinned = usable(bi) && usable(bw) && !a.bones.empty();
			const VertexElement *uv1 = vb.element(VertexSemantic::Uv1);
			const bool speedtree = (vb.format == 29 || vb.format == 30) && has_uv && usable(uv1);
			const uint8_t *base = payload.data() + vb.offset;
			const uint16_t *idx_base = nullptr;
			const size_t idx_total = ib.size / 2;
			for (const Segment &g : so.segments) {
				if (size_t(g.first_vertex) + g.vertex_count > vb.vertex_count() || size_t(g.index_offset) + g.index_count > idx_total) {
					++s.bad_ranges;
					continue;
				}
				uint32_t first_out = uint32_t(m.positions.size() / 3);
				for (uint32_t v = 0; v < g.vertex_count; ++v) {
					const uint8_t *p = base + size_t(g.first_vertex + v) * vb.stride;
					float f[4];
					decode_vertex_element(p + pos->offset, pos->format, f);
					m.positions.insert(m.positions.end(), {f[0], f[1], f[2]});
					if (speedtree) {
						// A2a (SpeedTree, formats 29 and 30): UV = (POSITION.w, UV0.w); byte 0 of
						// UV1 names the normal in a spherical Fibonacci set of 256 directions.
						float uvw[4];
						decode_vertex_element(p + uv->offset, uv->format, uvw);
						m.uv0.insert(m.uv0.end(), {f[3], uvw[3]});
						uint8_t i = p[uv1->offset];
						float z = 0.996094f - float(i) * 0.0078125f, r = std::sqrt(std::max(1.f - z * z, 0.f)), phi = float(i) * 2.39996f;
						m.normals.insert(m.normals.end(), {r * std::cos(phi), r * std::sin(phi), z});
						continue;
					}
					if (has_n) {
						decode_vertex_element(p + nor->offset, nor->format, f);
						float l = std::sqrt(f[0] * f[0] + f[1] * f[1] + f[2] * f[2]);
						if (l > 0) f[0] /= l, f[1] /= l, f[2] /= l;
						m.normals.insert(m.normals.end(), {f[0], f[1], f[2]});
					}
					if (has_t && has_n) {
						decode_vertex_element(p + tan->offset, tan->format, f);
						float l = std::sqrt(f[0] * f[0] + f[1] * f[1] + f[2] * f[2]);
						if (l > 0) f[0] /= l, f[1] /= l, f[2] /= l;
						else f[0] = 1, f[1] = f[2] = 0;
						m.tangents.insert(m.tangents.end(), {f[0], f[1], f[2], f[3] < 0 ? -1.f : 1.f});
					}
					if (has_uv) {
						decode_vertex_element(p + uv->offset, uv->format, f);
						m.uv0.insert(m.uv0.end(), {f[0], f[1]});
					}
					if (more_uvs)
						for (auto &w : {std::make_pair(VertexSemantic::Uv1, &m.uv1), std::make_pair(VertexSemantic::Uv2, &m.uv2), std::make_pair(VertexSemantic::Uv3, &m.uv3)})
							if (const VertexElement *e = vb.element(w.first); usable(e)) {
								decode_vertex_element(p + e->offset, e->format, f);
								w.second->insert(w.second->end(), {f[0], f[1]});
							}
					if (has_c) m.colors.insert(m.colors.end(), p + col->offset, p + col->offset + 4);
					if (skinned) {
						float ji[4], wi[4];
						decode_vertex_element(p + bi->offset, bi->format, ji);
						decode_vertex_element(p + bw->offset, bw->format, wi);
						float sum = wi[0] + wi[1] + wi[2] + wi[3];
						for (int k = 0; k < 4; ++k) {
							int32_t local_bone = int32_t(ji[k]), bone;
							if (g.bones.empty()) bone = so.bone_parent >= 0 ? so.bone_parent : 0;  // A4: a rigid part
							else bone = local_bone >= 0 && size_t(local_bone) < g.bones.size() ? g.bones[local_bone] : -1;
							if (bone < 0 || size_t(bone) >= a.bones.size()) {
								if (wi[k] > 0) ++s.bad_bones;
								bone = 0;
							}
							m.joints.push_back(uint16_t(bone));
							m.weights.push_back(sum > 0 ? wi[k] / sum : (k == 0 ? 1.f : 0.f));
						}
					}
				}
				idx_base = reinterpret_cast<const uint16_t *>(payload.data() + ib.offset);
				for (uint32_t i = 0; i < g.index_count; ++i) {
					uint16_t raw;
					std::memcpy(&raw, idx_base + g.index_offset + i, 2);
					if (raw >= g.vertex_count) {  // A3: indices count from the segment's first vertex
						++s.bad_indices;
						raw = 0;
					}
					m.indices.push_back(first_out + raw);
				}
			}
			if (!m.indices.empty()) out.push_back(std::move(m));
		}
	}
	return out;
}

std::vector<MaterialTexture> material_textures(const Value &r) {
	std::vector<MaterialTexture> out;
	auto um = r.find("tUberMaterial");
	if (!um) return out;
	for (auto &e : arr(*um, "ptMatTexList").items) {
		MaterialTexture t;
		t.slot = int32_t(num(e, "eShaderTex"));
		if (auto mt = e.find("tMatTex"); mt) {
			auto tex = mt->find("snoTex");
			t.texture = sno_of(tex);
			if (tex && tex->is_object())
				if (auto n = tex->find("name")) t.name = n->as_string();
			if (auto &an = arr(*mt, "ptTexAnim").items; !an.empty() && an[0].is_object()) {
				if (float u = float(num(an[0], "flUScale")); u > 0) t.u_scale = u;
				if (float v = float(num(an[0], "flVScale")); v > 0) t.v_scale = v;
			}
		}
		out.push_back(std::move(t));
	}
	return out;
}

MaterialParams material_params(const Value &r) {
	MaterialParams p;
	p.flags = uint32_t(num(r, "dwFlags"));
	if (auto s = r.find("flDuration")) p.seconds = float(s->num);
	p.textures = material_textures(r);
	auto um = r.find("tUberMaterial");
	if (!um) return p;
	if (auto sm = um->find("snoShaderMap")) {
		p.shader = sno_of(sm);
		if (sm->is_object())
			if (auto n = sm->find("name")) p.shader_name = n->as_string();
	}
	for (auto &rt : arr(*um, "ptRunTimeMaterialValues").items) {
		auto take = [&](const char *key, bool vector) {
			for (auto &e : arr(rt, key).items) {
				auto tv = e.find("tValue");
				if (!tv) continue;
				auto mv = tv->find("snoMaterialValue");
				int32_t id = sno_of(mv);
				if (id <= 0) continue;
				if (mv && mv->is_object())
					if (auto n = mv->find("name")) p.value_names[id] = n->as_string();
				auto v = tv->find("value");
				if (!v) continue;
				if (vector && v->is_array()) {
					std::array<float, 4> c{0, 0, 0, 1};
					for (size_t k = 0; k < 4 && k < v->items.size(); ++k) c[k] = float(v->items[k].num);
					p.vectors[id] = c;
				} else if (!vector) {
					p.scalars[id] = float(v->num);
				}
				// A9w, A7d: the curve the value names, by the clock or by the material's own time
				auto gi = tv->find("nPathValGraphIndex");
				const auto &graphs = arr(rt, vector ? "arMaterialVectorGraphs" : "arMaterialScalarGraphs").items;
				if (!gi || gi->as_int(-1) < 0 || size_t(gi->as_int(-1)) >= graphs.size()) continue;
				auto curve = graphs[size_t(gi->as_int(-1))].find("pathValGraph");
				if (!curve) continue;
				std::vector<std::pair<float, std::array<float, 4>>> keys;
				for (auto &n : arr(*curve, "ptArrayNodes").items) {
					auto t = n.find("tTime"), least = n.find("tValueMin");
					if (!t || !least) continue;
					std::array<float, 4> c{0, 0, 0, 1};
					if (vector && least->is_array())
						for (size_t k = 0; k < 4 && k < least->items.size(); ++k) c[k] = float(least->items[k].num);
					else if (!vector) c[0] = float(least->num);
					else continue;
					keys.push_back({float(t->num), c});
				}
				if (!keys.empty()) (p.flags & MATERIAL_BY_DAY ? p.by_day : p.by_time)[id] = std::move(keys);
			}
		};
		take("arMaterialScalarValues", false);
		take("arMaterialVectorValues", true);
	}
	return p;
}

MaterialParams MaterialParams::at(float tod) const {
	MaterialParams p = *this;
	for (auto &kv : by_day) {
		const auto &k = kv.second;
		// (a curve whose last key stands before the evening goes back in the afternoon as it came: W7, viewer/lamps.gd day_time)
		const float t = tod > 0.5f && k.back().first < 0.6f ? 1 - tod : tod;
		std::array<float, 4> v = k.front().second;
		for (size_t i = 0; i < k.size() && t > k[i].first; ++i) {
			v = k[i].second;
			if (i + 1 == k.size()) break;
			const float span = k[i + 1].first - k[i].first, s = span > 1e-5f ? std::clamp((t - k[i].first) / span, 0.f, 1.f) : 1;
			for (int c = 0; c < 4; ++c) v[c] += (k[i + 1].second[c] - v[c]) * s;
		}
		if (vectors.count(kv.first)) p.vectors[kv.first] = v;
		else p.scalars[kv.first] = v[0];
	}
	return p;
}

MaterialParams MaterialParams::when(float part) const {
	MaterialParams p = *this;
	for (auto &kv : by_time) {
		const auto &k = kv.second;
		std::array<float, 4> v = k.front().second;
		for (size_t i = 0; i < k.size() && part >= k[i].first; ++i) {
			v = k[i].second;
			if (i + 1 == k.size()) break;
			const float span = k[i + 1].first - k[i].first, s = span > 1e-5f ? std::clamp((part - k[i].first) / span, 0.f, 1.f) : 1;
			for (int c = 0; c < 4; ++c) v[c] += (k[i + 1].second[c] - v[c]) * s;
		}
		if (vectors.count(kv.first)) p.vectors[kv.first] = v;
		else p.scalars[kv.first] = v[0];
	}
	return p;
}

MaterialParams laid_over(const MaterialParams &base, const MaterialParams &over) {
	MaterialParams p = base;
	p.flags = over.flags, p.seconds = over.seconds;
	if (over.shader > 0) p.shader = over.shader, p.shader_name = over.shader_name;
	for (auto &t : over.textures) {
		if (t.texture <= 0) continue;
		p.textures.erase(std::remove_if(p.textures.begin(), p.textures.end(), [&](const MaterialTexture &b) { return b.slot == t.slot; }), p.textures.end());
		p.textures.push_back(t);
	}
	p.by_day = over.by_day, p.by_time = over.by_time;
	for (auto &kv : over.scalars) p.scalars[kv.first] = kv.second;
	for (auto &kv : over.vectors) p.vectors[kv.first] = kv.second;
	for (auto &kv : over.value_names) p.value_names[kv.first] = kv.second;
	return p;
}

ShaderDefaults shader_defaults(const Value &r) {
	ShaderDefaults out;
	for (auto &pass : arr(r, "ptPasses").items)
		for (const char *list : {"tUsedScalarMaterialValues", "tUsedVectorMaterialValues", "tUsedStaticBranchMaterialValues"})
			for (auto &e : arr(pass, list).items) {
				auto mv = e.find("snoMaterialValue");
				auto n = mv && mv->is_object() ? mv->find("name") : nullptr;
				if (!n) continue;
				std::vector<float> v;
				if (auto f = e.find("flDefaultValue")) v.push_back(float(f->num));
				else if (auto c = e.find("vDefaultValue"); c && c->is_array())
					for (auto &x : c->items) v.push_back(float(x.num));
				if (!v.empty()) out.emplace(n->as_string(), std::move(v));
			}
	return out;
}

bool shader_paints_nothing(const Value &r) {
	auto &passes = arr(r, "ptPasses").items;
	if (passes.empty()) return false;
	bool solid = false;
	for (auto &pass : passes) {
		auto l = pass.find("eRenderLayer");
		const int64_t layer = l ? l->as_int(-1) : -1;
		if (layer == 34) continue;
		if (layer == 4 || layer == 23) { solid = true; continue; }   // A9ae: bends or blurs what is drawn already
		if (layer != 0 && layer != 14) return false;
		solid = true;
		for (const char *list : {"tUsedScalarMaterialValues", "tUsedVectorMaterialValues", "tUsedStaticBranchMaterialValues"})
			if (!arr(pass, list).items.empty()) return false;
		for (auto &perm : arr(pass, "ptPerms").items)
			for (auto &program : arr(perm, "tPrograms").items)
				if (!arr(program, "ptResourceSlot").items.empty()) return false;
	}
	return solid;
}

int32_t shader_of_map(const Value &r) {
	auto f = r.find("hOptionalShaderMapFields");
	if (!f || !f->is_object()) return -1;
	for (const char *k : {"snoHighDefault", "snoMedDefault", "snoMinDefault"})
		if (int32_t id = sno_of(f->find(k)); id > 0) return id;
	return -1;
}

int32_t MaterialParams::texture(int32_t slot) const {
	for (auto &t : textures)
		if (t.slot == slot && t.texture > 0) return t.texture;
	return -1;
}

const std::array<float, 4> *MaterialParams::vector(int32_t value) const {
	auto it = vectors.find(value);
	return it == vectors.end() ? nullptr : &it->second;
}

TangentCheck check_tangents(const Mesh &m) {
	TangentCheck c;
	size_t nv = m.positions.size() / 3;
	if (m.tangents.size() != nv * 4 || m.uv0.size() != nv * 2 || m.normals.size() != nv * 3) return c;
	for (size_t t = 0; t + 2 < m.indices.size(); t += 3) {
		uint32_t i0 = m.indices[t], i1 = m.indices[t + 1], i2 = m.indices[t + 2];
		const float *p0 = &m.positions[i0 * 3], *p1 = &m.positions[i1 * 3], *p2 = &m.positions[i2 * 3];
		float e1[3] = {p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]}, e2[3] = {p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]};
		float du1 = m.uv0[i1 * 2] - m.uv0[i0 * 2], dv1 = m.uv0[i1 * 2 + 1] - m.uv0[i0 * 2 + 1];
		float du2 = m.uv0[i2 * 2] - m.uv0[i0 * 2], dv2 = m.uv0[i2 * 2 + 1] - m.uv0[i0 * 2 + 1];
		float det = du1 * dv2 - du2 * dv1;
		if (std::fabs(det) < 1e-8f) continue;
		float dpdu[3], dpdv[3];
		for (int k = 0; k < 3; ++k) dpdu[k] = (e1[k] * dv2 - e2[k] * dv1) / det, dpdv[k] = (e2[k] * du1 - e1[k] * du2) / det;
		const float *n = &m.normals[i0 * 3], *tg = &m.tangents[i0 * 4];
		float b[3] = {(n[1] * tg[2] - n[2] * tg[1]) * tg[3], (n[2] * tg[0] - n[0] * tg[2]) * tg[3], (n[0] * tg[1] - n[1] * tg[0]) * tg[3]};
		float tu = tg[0] * dpdu[0] + tg[1] * dpdu[1] + tg[2] * dpdu[2];
		float bv = b[0] * dpdv[0] + b[1] * dpdv[1] + b[2] * dpdv[2];
		++c.triangles;
		c.t_along_u += tu > 0;
		c.b_along_v += bv > 0;
		c.b_against_v += bv < 0;
	}
	return c;
}

const char *hardpoint_name(uint32_t hash) {
	auto it = hardpoint_names().find(hash);
	return it == hardpoint_names().end() ? "" : it->second;
}

}  // namespace sw::game
