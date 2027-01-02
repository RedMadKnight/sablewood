#include "model_export.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <limits>
#include <mutex>
#include <set>
#include <string>

#include "../json.h"
#include "../png.h"
#include "record.h"
#include "texture.h"
#include "vat.h"

namespace sw::game {

// ---- matrices ----

Mat4 transform_matrix(const Transform &t) {
	float x = t.q[0], y = t.q[1], z = t.q[2], w = t.q[3];
	Mat4 m{};
	m[0] = (1 - 2 * (y * y + z * z)) * t.s[0];
	m[1] = (2 * (x * y + z * w)) * t.s[0];
	m[2] = (2 * (x * z - y * w)) * t.s[0];
	m[4] = (2 * (x * y - z * w)) * t.s[1];
	m[5] = (1 - 2 * (x * x + z * z)) * t.s[1];
	m[6] = (2 * (y * z + x * w)) * t.s[1];
	m[8] = (2 * (x * z + y * w)) * t.s[2];
	m[9] = (2 * (y * z - x * w)) * t.s[2];
	m[10] = (1 - 2 * (x * x + y * y)) * t.s[2];
	m[12] = t.p[0], m[13] = t.p[1], m[14] = t.p[2], m[15] = 1;
	return m;
}

Mat4 mat_mul(const Mat4 &a, const Mat4 &b) {
	Mat4 r{};
	for (int c = 0; c < 4; ++c)
		for (int rr = 0; rr < 4; ++rr) {
			float s = 0;
			for (int k = 0; k < 4; ++k) s += a[k * 4 + rr] * b[c * 4 + k];
			r[c * 4 + rr] = s;
		}
	return r;
}

Mat4 mat_inverse(const Mat4 &m) {
	// Gauss-Jordan on a row-major copy.
	double a[4][8];
	for (int r = 0; r < 4; ++r)
		for (int c = 0; c < 4; ++c) a[r][c] = m[c * 4 + r], a[r][c + 4] = r == c;
	for (int c = 0; c < 4; ++c) {
		int piv = c;
		for (int r = c + 1; r < 4; ++r)
			if (std::fabs(a[r][c]) > std::fabs(a[piv][c])) piv = r;
		if (std::fabs(a[piv][c]) < 1e-12) {
			Mat4 id{};
			id[0] = id[5] = id[10] = id[15] = 1;
			return id;
		}
		std::swap(a[c], a[piv]);
		double d = a[c][c];
		for (int k = 0; k < 8; ++k) a[c][k] /= d;
		for (int r = 0; r < 4; ++r)
			if (r != c) {
				double f = a[r][c];
				for (int k = 0; k < 8; ++k) a[r][k] -= f * a[c][k];
			}
	}
	Mat4 out{};
	for (int r = 0; r < 4; ++r)
		for (int c = 0; c < 4; ++c) out[c * 4 + r] = float(a[r][c + 4]);
	return out;
}

std::vector<Mat4> bone_world_matrices(const Appearance &a) {
	std::vector<Mat4> w(a.bones.size());
	std::vector<char> done(a.bones.size(), 0);
	// Parents may come after children: resolve with a few passes.
	for (size_t pass = 0; pass <= a.bones.size(); ++pass) {
		bool all = true;
		for (size_t i = 0; i < a.bones.size(); ++i) {
			if (done[i]) continue;
			int32_t p = a.bones[i].parent;
			Mat4 local = transform_matrix(a.bones[i].parent_relative);
			if (p < 0) w[i] = local, done[i] = 1;
			else if (done[p]) w[i] = mat_mul(w[p], local), done[i] = 1;
			else all = false;
		}
		if (all) break;
	}
	return w;
}

// ---- GLB ----

namespace {

struct Bin {
	Bytes data;
	json::Value views = json::make_array(), accessors = json::make_array();
	size_t add_view(const void *p, size_t n, int target) {
		while (data.size() % 4) data.push_back(0);
		json::Value v = json::make_object();
		v.fields.emplace_back("buffer", json::make_int(0));
		v.fields.emplace_back("byteOffset", json::make_int(int64_t(data.size())));
		v.fields.emplace_back("byteLength", json::make_int(int64_t(n)));
		if (target) v.fields.emplace_back("target", json::make_int(target));
		const uint8_t *b = static_cast<const uint8_t *>(p);
		data.insert(data.end(), b, b + n);
		views.items.push_back(std::move(v));
		return views.items.size() - 1;
	}
	size_t add_accessor(const void *p, size_t count, int comps, int ctype, size_t elem_bytes, int target, const char *type,
						const float *mn = nullptr, const float *mx = nullptr, bool normalized = false) {
		size_t view = add_view(p, count * elem_bytes, target);
		json::Value a = json::make_object();
		a.fields.emplace_back("bufferView", json::make_int(int64_t(view)));
		a.fields.emplace_back("componentType", json::make_int(ctype));
		a.fields.emplace_back("count", json::make_int(int64_t(count)));
		a.fields.emplace_back("type", json::make_string(type));
		if (normalized) a.fields.emplace_back("normalized", json::make_bool(true));
		if (mn && mx) {
			json::Value lo = json::make_array(), hi = json::make_array();
			for (int i = 0; i < comps; ++i) lo.items.push_back(json::make_number(mn[i])), hi.items.push_back(json::make_number(mx[i]));
			a.fields.emplace_back("min", std::move(lo));
			a.fields.emplace_back("max", std::move(hi));
		}
		accessors.items.push_back(std::move(a));
		return accessors.items.size() - 1;
	}
};

json::Value num_array(const float *v, int n) {
	json::Value a = json::make_array();
	for (int i = 0; i < n; ++i) a.items.push_back(json::make_number(v[i]));
	return a;
}


}  // namespace

const char *const BLOCKS_MIME = "image/x-sablewood-blocks";

uint64_t pixel_sum(const std::vector<uint8_t> &rgba) {
	uint64_t h = 1469598103934665603ull;  // FNV-1a over the pixels, eight bytes a step
	size_t i = 0;
	for (; i + 8 <= rgba.size(); i += 8) {
		uint64_t v;
		std::memcpy(&v, rgba.data() + i, 8);
		h = (h ^ v) * 1099511628211ull;
	}
	for (; i < rgba.size(); ++i) h = (h ^ rgba[i]) * 1099511628211ull;
	return h;
}

bool blocks_stand(const RgbaImage &img) {
	return img.block_kind != 0 && !img.blocks.empty() && pixel_sum(img.rgba) == img.rgba_sum;
}

std::vector<uint8_t> smaller_levels(uint32_t w, uint32_t h, size_t block, const std::vector<uint8_t> &first,
									const std::function<std::vector<uint8_t>(uint32_t w, uint32_t h)> &next) {
	std::vector<uint8_t> out, last = first;
	bool own = true;
	while (w > 1 || h > 1) {
		uint32_t lw = (w + 3) / 4, lh = (h + 3) / 4;
		bool may_end = std::min(w, h) <= 4;
		w = std::max(1u, w >> 1), h = std::max(1u, h >> 1);
		uint32_t bw = (w + 3) / 4, bh = (h + 3) / 4;
		std::vector<uint8_t> b;
		if (own) b = next(w, h);
		if (b.size() != size_t(bw) * bh * block) {
			if (!may_end || last.size() != size_t(lw) * lh * block) return {};
			own = false;
			b.resize(size_t(bw) * bh * block);
			for (uint32_t y = 0; y < bh; ++y)
				for (uint32_t x = 0; x < bw; ++x)
					std::memcpy(b.data() + (size_t(y) * bw + x) * block, last.data() + (size_t(y * lh / bh) * lw + x * lw / bw) * block, block);
		}
		out.insert(out.end(), b.begin(), b.end());
		last = std::move(b);
	}
	return out;
}

// All pixels the same in the first channel?
static bool is_even(const RgbaImage &img) {
	for (size_t i = 4; i < img.rgba.size(); i += 4)
		if (img.rgba[i] != img.rgba[0]) return false;
	return !img.rgba.empty();
}

bool is_cutout(const RgbaImage &img) {
	size_t n = size_t(img.width) * img.height, low = 0;
	for (size_t i = 0; i < n && i * 4 + 3 < img.rgba.size(); ++i) low += img.rgba[i * 4 + 3] < 128;
	return n && low * 200 > n;
}

std::string bone_name(const Bone &b, size_t i) {
	if (!b.name.empty()) return b.name;
	char buf[32];
	std::snprintf(buf, sizeof buf, "bone_%zu_%08x", i, b.hash);
	return buf;
}

Bytes export_glb(const Appearance &a, const std::vector<Mesh> &meshes, const std::map<int32_t, DrawMaterial> &draw,
				 const std::vector<Clip> &clips, size_t look) {
	Bin bin;
	json::Value nodes = json::make_array(), gl_meshes = json::make_array(), materials = json::make_array(), textures = json::make_array(),
				images = json::make_array(), skins = json::make_array();
	std::map<int32_t, size_t> material_index;
	bool any_unlit = false, any_transform = false;
	auto material_for = [&](int32_t sno) -> int64_t {
		auto it = material_index.find(sno);
		if (it != material_index.end()) return int64_t(it->second);
		json::Value m = json::make_object();
		char name[24];
		auto d = draw.find(sno);
		// (one with another laid over it, A7d, has no number of its own: it is called by the upper one's)
		std::snprintf(name, sizeof name, "material_%d", d != draw.end() && d->second.over.material > 0 ? d->second.over.material : sno);
		m.fields.emplace_back("name", json::make_string(name));
		json::Value pbr = json::make_object();
		bool used_unlit = false;
		// (`one`: a picture of one channel, read as red alone; elsewhere such blocks are a grey picture and unpacked)
		auto image = [&](const RgbaImage &img, bool one = false) -> int64_t {
			if (img.rgba.empty()) return -1;
			json::Value im = json::make_object();
			if ((one || img.block_kind != 4) && blocks_stand(img)) {
				// the file's own blocks: nothing unpacked, a quarter or an eighth of the memory
				Bytes b(16 + img.blocks.size() + img.smaller.size());
				std::memcpy(b.data(), "SWBC", 4);
				b[4] = img.block_kind, b[5] = img.smaller.empty() ? 0 : 1, b[6] = b[7] = 0;
				for (int k = 0; k < 4; ++k) b[8 + k] = uint8_t(img.width >> (8 * k)), b[12 + k] = uint8_t(img.height >> (8 * k));
				std::memcpy(b.data() + 16, img.blocks.data(), img.blocks.size());
				if (!img.smaller.empty()) std::memcpy(b.data() + 16 + img.blocks.size(), img.smaller.data(), img.smaller.size());
				size_t view = bin.add_view(b.data(), b.size(), 0);
				im.fields.emplace_back("bufferView", json::make_int(int64_t(view)));
				im.fields.emplace_back("mimeType", json::make_string(BLOCKS_MIME));
			} else {
				Bytes png_bytes = png::encode_rgba(img.rgba.data(), img.width, img.height);
				size_t view = bin.add_view(png_bytes.data(), png_bytes.size(), 0);
				im.fields.emplace_back("bufferView", json::make_int(int64_t(view)));
				im.fields.emplace_back("mimeType", json::make_string("image/png"));
			}
			images.items.push_back(std::move(im));
			json::Value tex = json::make_object();
			tex.fields.emplace_back("source", json::make_int(int64_t(images.items.size() - 1)));
			textures.items.push_back(std::move(tex));
			return int64_t(textures.items.size() - 1);
		};
		auto info = [](int64_t t) {
			json::Value i = json::make_object();
			i.fields.emplace_back("index", json::make_int(t));
			return i;
		};
		if (d != draw.end()) {
			const DrawMaterial &dm = d->second;
			if (dm.tint != std::array<float, 4>{1, 1, 1, 1}) pbr.fields.emplace_back("baseColorFactor", num_array(dm.tint.data(), 4));
			if (int64_t t = image(dm.color); t >= 0) {
				json::Value ti = info(t);
				if (dm.uv_scale != 1) {
					// A9g: KHR_texture_transform's scale multiplies the UVs.
					json::Value tr = json::make_object(), ext = json::make_object();
					float sc[2] = {dm.uv_scale, dm.uv_scale};
					tr.fields.emplace_back("scale", num_array(sc, 2));
					ext.fields.emplace_back("KHR_texture_transform", std::move(tr));
					ti.fields.emplace_back("extensions", std::move(ext));
					any_transform = true;
				}
				pbr.fields.emplace_back("baseColorTexture", std::move(ti));
			}
			if (dm.apart) {
				// Each map alone: glTF has no place for that, so roughness and metalness are named in "extras"
				// (viewer/glb_blocks.gd gives them to the material).
				if (int64_t t = image(dm.ao, true); t >= 0) m.fields.emplace_back("occlusionTexture", info(t));
				json::Value maps = json::make_object();
				int64_t r = image(dm.rough, true), k = image(dm.metal, true);
				if (r >= 0) maps.fields.emplace_back("rough", json::make_int(r));
				if (k >= 0) maps.fields.emplace_back("metal", json::make_int(k));
				pbr.fields.emplace_back("metallicFactor", json::make_number(k >= 0 ? 1 : dm.metal_even));
				pbr.fields.emplace_back("roughnessFactor", json::make_number(r >= 0 ? dm.rough_scale : dm.rough_even));
				if (r >= 0 || k >= 0) {
					json::Value ex = json::make_object();
					ex.fields.emplace_back("sw_maps", std::move(maps));
					m.fields.emplace_back("extras", std::move(ex));
				}
			} else if (int64_t t = image(dm.orm); t >= 0) {
				pbr.fields.emplace_back("metallicRoughnessTexture", info(t));
				m.fields.emplace_back("occlusionTexture", info(t));
				pbr.fields.emplace_back("metallicFactor", json::make_number(1));
				pbr.fields.emplace_back("roughnessFactor", json::make_number(dm.rough_scale));
			} else {
				pbr.fields.emplace_back("metallicFactor", json::make_number(0));
				pbr.fields.emplace_back("roughnessFactor", json::make_number(dm.even_rough ? dm.rough_even : 0.8f));
			}
			if (int64_t t = image(dm.normal); t >= 0) m.fields.emplace_back("normalTexture", info(t));
			if (int64_t t = image(dm.emissive); t >= 0) {
				m.fields.emplace_back("emissiveTexture", info(t));
				m.fields.emplace_back("emissiveFactor", num_array(dm.emissive_factor.data(), 3));
			}
			if (dm.alpha == AlphaMode::Mask) {
				m.fields.emplace_back("alphaMode", json::make_string("MASK"));
				m.fields.emplace_back("alphaCutoff", json::make_number(dm.cutoff));
			} else if (dm.alpha == AlphaMode::Blend) {
				m.fields.emplace_back("alphaMode", json::make_string("BLEND"));
			}
			for (auto &w : {std::make_pair("sw_soft", dm.soft_near > 0 ? dm.soft_near : -1), std::make_pair("sw_alpha", dm.shown)}) {
				if (w.second < 0) continue;
				json::Value *ex = nullptr;
				for (auto &f : m.fields)
					if (f.first == "extras") ex = &f.second;
				if (!ex) m.fields.emplace_back("extras", json::make_object()), ex = &m.fields.back().second;
				ex->fields.emplace_back(w.first, json::make_number(w.second));
			}
			if (dm.stuff) {   // A9ad
				json::Value *ex = nullptr;
				for (auto &f : m.fields)
					if (f.first == "extras") ex = &f.second;
				if (!ex) m.fields.emplace_back("extras", json::make_object()), ex = &m.fields.back().second;
				ex->fields.emplace_back("sw_behind", num_array(dm.behind.data(), 3));
			}
			if (!dm.by_day.empty()) {   // A9w
				json::Value *ex = nullptr;
				for (auto &f : m.fields)
					if (f.first == "extras") ex = &f.second;
				if (!ex) m.fields.emplace_back("extras", json::make_object()), ex = &m.fields.back().second;
				ex->fields.emplace_back("sw_day", num_array(dm.by_day.data(), int(dm.by_day.size())));
			}
			if (dm.over.steps > 0) {   // A7d
				json::Value *ex = nullptr;
				for (auto &f : m.fields)
					if (f.first == "extras") ex = &f.second;
				if (!ex) m.fields.emplace_back("extras", json::make_object()), ex = &m.fields.back().second;
				json::Value o = json::make_object();
				o.fields.emplace_back("dissolves", json::make_int(dm.over.dissolves));
				o.fields.emplace_back("by_place", json::make_int(dm.over.by_place));
				o.fields.emplace_back("again", json::make_int(dm.over.again));
				o.fields.emplace_back("seconds", json::make_number(dm.over.seconds));
				o.fields.emplace_back("steps", json::make_int(dm.over.steps));
				o.fields.emplace_back("rows", num_array(dm.over.rows.data(), int(dm.over.rows.size())));
				o.fields.emplace_back("light_scale", num_array(dm.over.light_scale, 2));
				if (int64_t t = image(dm.over.mask); t >= 0) o.fields.emplace_back("mask", json::make_int(t)), o.fields.emplace_back("mask_scale", num_array(dm.over.mask_scale, 2));
				if (int64_t t = image(dm.over.noise); t >= 0) o.fields.emplace_back("noise", json::make_int(t)), o.fields.emplace_back("noise_scale", num_array(dm.over.noise_scale, 2));
				o.fields.emplace_back("mask_srgb", json::make_int(dm.over.mask.srgb));
				o.fields.emplace_back("noise_srgb", json::make_int(dm.over.noise.srgb));
				ex->fields.emplace_back("sw_over", std::move(o));
			}
			if (dm.double_sided) m.fields.emplace_back("doubleSided", json::make_bool(true));
			if (dm.unlit) {
				json::Value ext = json::make_object();
				ext.fields.emplace_back("KHR_materials_unlit", json::make_object());
				m.fields.emplace_back("extensions", std::move(ext));
				used_unlit = true;
			}
		} else {
			pbr.fields.emplace_back("metallicFactor", json::make_number(0));
			pbr.fields.emplace_back("roughnessFactor", json::make_number(0.8));
		}
		any_unlit |= used_unlit;
		m.fields.emplace_back("pbrMetallicRoughness", std::move(pbr));
		materials.items.push_back(std::move(m));
		material_index[sno] = materials.items.size() - 1;
		return int64_t(materials.items.size() - 1);
	};

	// Root node: Z-up to Y-up.
	json::Value root = json::make_object();
	root.fields.emplace_back("name", json::make_string(a.name.empty() ? "appearance" : a.name));
	float rot[4] = {-0.70710678f, 0, 0, 0.70710678f};
	root.fields.emplace_back("rotation", num_array(rot, 4));
	// A7e: the effect groups of the look's parts, which the viewer plays about the model (worn_effects.gd).
	json::Value worn = json::make_array();
	std::set<int32_t> told;
	for (auto &m : a.materials)      // (a part that is not drawn plays nothing: the barbarian's first look names an emote's effect on one)
		if (look_place(look) < m.looks.size() && m.looks[look_place(look)].visible())
			if (int32_t g = m.looks[look_place(look)].effects; g > 0 && told.insert(g).second) worn.items.push_back(json::make_int(g));
	if (!worn.items.empty()) {
		json::Value ex = json::make_object();
		ex.fields.emplace_back("worn_effects", std::move(worn));
		ex.fields.emplace_back("appearance", json::make_int(a.id));
		root.fields.emplace_back("extras", std::move(ex));
	}
	json::Value root_children = json::make_array();
	nodes.items.push_back(std::move(root));

	// Bones.
	bool any_skinned = false;
	for (auto &m : meshes) any_skinned |= m.visible && !m.joints.empty();
	// A7a: a model with bones and nothing to draw (e.g. npcM_base_invisible, the skeleton NPC
	// bodies are put on) still gets its skin, so that a glTF reader builds the skeleton.
	bool drawn = false;
	for (auto &m : meshes) drawn |= m.visible && !m.indices.empty();
	if (!drawn) any_skinned = true;
	size_t first_bone = nodes.items.size();
	int64_t skin = -1;
	if (any_skinned && !a.bones.empty()) {
		for (size_t i = 0; i < a.bones.size(); ++i) {
			const Bone &b = a.bones[i];
			json::Value n = json::make_object();
			n.fields.emplace_back("name", json::make_string(bone_name(b, i)));
			n.fields.emplace_back("translation", num_array(b.parent_relative.p.data(), 3));
			n.fields.emplace_back("rotation", num_array(b.parent_relative.q.data(), 4));
			n.fields.emplace_back("scale", num_array(b.parent_relative.s.data(), 3));
			json::Value kids = json::make_array();
			for (size_t k = 0; k < a.bones.size(); ++k)
				if (a.bones[k].parent == int32_t(i)) kids.items.push_back(json::make_int(int64_t(first_bone + k)));
			if (!kids.items.empty()) n.fields.emplace_back("children", std::move(kids));
			nodes.items.push_back(std::move(n));
			if (b.parent < 0) root_children.items.push_back(json::make_int(int64_t(first_bone + i)));
		}
		auto world = bone_world_matrices(a);
		std::vector<float> ibm;
		for (auto &w : world) {
			Mat4 inv = mat_inverse(w);
			ibm.insert(ibm.end(), inv.begin(), inv.end());
		}
		json::Value s = json::make_object();
		s.fields.emplace_back("inverseBindMatrices", json::make_int(int64_t(bin.add_accessor(ibm.data(), world.size(), 16, 5126, 64, 0, "MAT4"))));
		json::Value joints = json::make_array();
		for (size_t i = 0; i < a.bones.size(); ++i) joints.items.push_back(json::make_int(int64_t(first_bone + i)));
		s.fields.emplace_back("joints", std::move(joints));
		skins.items.push_back(std::move(s));
		skin = 0;
	}

	for (size_t mi = 0; mi < meshes.size(); ++mi) {
		const Mesh &m = meshes[mi];
		if (!m.visible) continue;
		size_t nv = m.positions.size() / 3;
		float mn[3] = {std::numeric_limits<float>::max(), std::numeric_limits<float>::max(), std::numeric_limits<float>::max()},
			  mx[3] = {-mn[0], -mn[1], -mn[2]};
		for (size_t v = 0; v < nv; ++v)
			for (int k = 0; k < 3; ++k) mn[k] = std::min(mn[k], m.positions[v * 3 + k]), mx[k] = std::max(mx[k], m.positions[v * 3 + k]);
		json::Value attrs = json::make_object();
		attrs.fields.emplace_back("POSITION", json::make_int(int64_t(bin.add_accessor(m.positions.data(), nv, 3, 5126, 12, 34962, "VEC3", mn, mx))));
		if (m.normals.size() == nv * 3)
			attrs.fields.emplace_back("NORMAL", json::make_int(int64_t(bin.add_accessor(m.normals.data(), nv, 3, 5126, 12, 34962, "VEC3"))));
		if (m.tangents.size() == nv * 4 && m.normals.size() == nv * 3)
			attrs.fields.emplace_back("TANGENT", json::make_int(int64_t(bin.add_accessor(m.tangents.data(), nv, 4, 5126, 16, 34962, "VEC4"))));
		if (m.uv0.size() == nv * 2)
			attrs.fields.emplace_back("TEXCOORD_0", json::make_int(int64_t(bin.add_accessor(m.uv0.data(), nv, 2, 5126, 8, 34962, "VEC2"))));
		// A7d: a picture that lies by the place on the body: the place at rest, in metres (x, y in the second UVs, z in the third)
		if (auto d = draw.find(m.material); d != draw.end() && d->second.over.by_place) {
			std::vector<float> xy(nv * 2), z(nv * 2, 0.f);
			for (size_t v = 0; v < nv; ++v) xy[v * 2] = m.positions[v * 3], xy[v * 2 + 1] = m.positions[v * 3 + 1], z[v * 2] = m.positions[v * 3 + 2];
			attrs.fields.emplace_back("TEXCOORD_1", json::make_int(int64_t(bin.add_accessor(xy.data(), nv, 2, 5126, 8, 34962, "VEC2"))));
			attrs.fields.emplace_back("TEXCOORD_2", json::make_int(int64_t(bin.add_accessor(z.data(), nv, 2, 5126, 8, 34962, "VEC2"))));
		}
		// A9q: how much of a see-through surface shows at each vertex. The colour is left white: it is not one on many of them.
		if (auto d = draw.find(m.material); d != draw.end() && d->second.alpha == AlphaMode::Blend && d->second.by_vertex && fades_by_vertex(m)) {
			std::vector<uint8_t> shown(nv * 4, 255);
			for (size_t v = 0; v < nv; ++v) shown[v * 4 + 3] = m.colors[v * 4 + 3];
			attrs.fields.emplace_back("COLOR_0", json::make_int(int64_t(bin.add_accessor(shown.data(), nv, 4, 5121, 4, 34962, "VEC4", nullptr, nullptr, true))));
		}
		bool skinned = skin >= 0 && m.joints.size() == nv * 4;
		if (skinned) {
			attrs.fields.emplace_back("JOINTS_0", json::make_int(int64_t(bin.add_accessor(m.joints.data(), nv, 4, 5123, 8, 34962, "VEC4"))));
			attrs.fields.emplace_back("WEIGHTS_0", json::make_int(int64_t(bin.add_accessor(m.weights.data(), nv, 4, 5126, 16, 34962, "VEC4"))));
		}
		json::Value prim = json::make_object();
		prim.fields.emplace_back("attributes", std::move(attrs));
		prim.fields.emplace_back("indices", json::make_int(int64_t(bin.add_accessor(m.indices.data(), m.indices.size(), 1, 5125, 4, 34963, "SCALAR"))));
		prim.fields.emplace_back("material", json::make_int(material_for(m.material)));
		json::Value shape_names = json::make_array(), targets = json::make_array();
		for (const Mesh::Shape &sh : m.shapes) {
			if (sh.positions.size() != nv * 3) continue;
			float lo[3] = {0, 0, 0}, hi[3] = {0, 0, 0};
			for (size_t v = 0; v < nv; ++v)
				for (int k = 0; k < 3; ++k) lo[k] = std::min(lo[k], sh.positions[v * 3 + k]), hi[k] = std::max(hi[k], sh.positions[v * 3 + k]);
			json::Value t = json::make_object();
			t.fields.emplace_back("POSITION", json::make_int(int64_t(bin.add_accessor(sh.positions.data(), nv, 3, 5126, 12, 34962, "VEC3", lo, hi))));
			if (sh.normals.size() == nv * 3 && m.normals.size() == nv * 3)
				t.fields.emplace_back("NORMAL", json::make_int(int64_t(bin.add_accessor(sh.normals.data(), nv, 3, 5126, 12, 34962, "VEC3"))));
			targets.items.push_back(std::move(t));
			shape_names.items.push_back(json::make_string(sh.name));
		}
		const bool shaped = !targets.items.empty();
		if (shaped) prim.fields.emplace_back("targets", std::move(targets));
		json::Value prims = json::make_array();
		prims.items.push_back(std::move(prim));
		json::Value gm = json::make_object();
		char name[48];
		std::snprintf(name, sizeof name, "chunk%d_sub%d", m.chunk, m.sub_object);
		gm.fields.emplace_back("name", json::make_string(name));
		gm.fields.emplace_back("primitives", std::move(prims));
		if (shaped) {
			json::Value ex = json::make_object();
			ex.fields.emplace_back("targetNames", std::move(shape_names));
			gm.fields.emplace_back("extras", std::move(ex));
		}
		gl_meshes.items.push_back(std::move(gm));
		json::Value n = json::make_object();
		n.fields.emplace_back("name", json::make_string(name));
		n.fields.emplace_back("mesh", json::make_int(int64_t(gl_meshes.items.size() - 1)));
		if (skinned) n.fields.emplace_back("skin", json::make_int(skin));
		nodes.items.push_back(std::move(n));
		root_children.items.push_back(json::make_int(int64_t(nodes.items.size() - 1)));
	}
	if (!root_children.items.empty()) nodes.items[0].fields.emplace_back("children", std::move(root_children));

	json::Value doc = json::make_object();
	json::Value asset = json::make_object();
	asset.fields.emplace_back("version", json::make_string("2.0"));
	asset.fields.emplace_back("generator", json::make_string("sablewood"));
	doc.fields.emplace_back("asset", std::move(asset));
	if (any_unlit || any_transform) {
		json::Value used = json::make_array();
		if (any_unlit) used.items.push_back(json::make_string("KHR_materials_unlit"));
		if (any_transform) used.items.push_back(json::make_string("KHR_texture_transform"));
		doc.fields.emplace_back("extensionsUsed", std::move(used));
	}
	doc.fields.emplace_back("scene", json::make_int(0));
	json::Value scene = json::make_object(), scene_nodes = json::make_array();
	scene_nodes.items.push_back(json::make_int(0));
	scene.fields.emplace_back("nodes", std::move(scene_nodes));
	json::Value scenes = json::make_array();
	scenes.items.push_back(std::move(scene));
	doc.fields.emplace_back("scenes", std::move(scenes));
	doc.fields.emplace_back("nodes", std::move(nodes));
	doc.fields.emplace_back("meshes", std::move(gl_meshes));
	doc.fields.emplace_back("materials", std::move(materials));
	if (!textures.items.empty()) {
		doc.fields.emplace_back("textures", std::move(textures));
		doc.fields.emplace_back("images", std::move(images));
	}
	if (!skins.items.empty()) doc.fields.emplace_back("skins", std::move(skins));
	// Animations (08 N6): one per clip, each track a bone node's rotation, translation (and scale).
	json::Value anims = json::make_array();
	for (const Clip &c : (skin >= 0 ? clips : std::vector<Clip>{})) {
		if (c.times.empty() || c.tracks.empty()) continue;
		float t0 = c.times.front(), t1 = c.times.back();
		size_t input = bin.add_accessor(c.times.data(), c.times.size(), 1, 5126, 4, 0, "SCALAR", &t0, &t1);
		json::Value samplers = json::make_array(), channels = json::make_array();
		auto add = [&](const std::vector<float> &v, int comps, const char *type, const char *path, int32_t bone) {
			if (v.size() != c.times.size() * size_t(comps)) return;
			json::Value smp = json::make_object();
			smp.fields.emplace_back("input", json::make_int(int64_t(input)));
			smp.fields.emplace_back("output", json::make_int(int64_t(bin.add_accessor(v.data(), c.times.size(), comps, 5126, size_t(comps) * 4, 0, type))));
			smp.fields.emplace_back("interpolation", json::make_string("LINEAR"));
			samplers.items.push_back(std::move(smp));
			json::Value ch = json::make_object(), target = json::make_object();
			ch.fields.emplace_back("sampler", json::make_int(int64_t(samplers.items.size() - 1)));
			target.fields.emplace_back("node", json::make_int(int64_t(first_bone + size_t(bone))));
			target.fields.emplace_back("path", json::make_string(path));
			ch.fields.emplace_back("target", std::move(target));
			channels.items.push_back(std::move(ch));
		};
		for (const ClipTrack &t : c.tracks) {
			if (t.bone < 0 || size_t(t.bone) >= a.bones.size()) continue;
			add(t.rotation, 4, "VEC4", "rotation", t.bone);
			add(t.translation, 3, "VEC3", "translation", t.bone);
			add(t.scale, 3, "VEC3", "scale", t.bone);
		}
		json::Value an = json::make_object();
		an.fields.emplace_back("name", json::make_string(c.name));
		an.fields.emplace_back("samplers", std::move(samplers));
		an.fields.emplace_back("channels", std::move(channels));
		anims.items.push_back(std::move(an));
	}
	if (!anims.items.empty()) doc.fields.emplace_back("animations", std::move(anims));
	if (bin.data.empty()) bin.data.resize(4, 0);  // glTF needs byteLength >= 1
	while (bin.data.size() % 4) bin.data.push_back(0);
	json::Value buffers = json::make_array(), buffer = json::make_object();
	buffer.fields.emplace_back("byteLength", json::make_int(int64_t(bin.data.size())));
	buffers.items.push_back(std::move(buffer));
	doc.fields.emplace_back("buffers", std::move(buffers));
	doc.fields.emplace_back("bufferViews", std::move(bin.views));
	doc.fields.emplace_back("accessors", std::move(bin.accessors));

	std::string js;
	json::write(js, doc, -1);
	while (js.size() % 4) js.push_back(' ');
	Bytes out;
	auto u32 = [&](uint32_t v) {
		for (int i = 0; i < 4; ++i) out.push_back(uint8_t(v >> (8 * i)));
	};
	u32(0x46546C67), u32(2), u32(uint32_t(12 + 8 + js.size() + 8 + bin.data.size()));
	u32(uint32_t(js.size())), u32(0x4E4F534A);
	out.insert(out.end(), js.begin(), js.end());
	u32(uint32_t(bin.data.size())), u32(0x004E4942);
	out.insert(out.end(), bin.data.begin(), bin.data.end());
	return out;
}

// ---- preview ----

RgbaImage render_preview(const std::vector<Mesh> &meshes, const std::map<int32_t, RgbaImage> &color, uint32_t size) {
	RgbaImage img;
	img.width = img.height = size;
	img.rgba.assign(size_t(size) * size * 4, 0);
	for (size_t i = 0; i < size_t(size) * size; ++i) img.rgba[i * 4] = 40, img.rgba[i * 4 + 1] = 44, img.rgba[i * 4 + 2] = 52, img.rgba[i * 4 + 3] = 255;
	// View: azimuth -35 deg (front-left, looking along +y), elevation 25 deg; Z up.
	const float az = -0.61f, el = 0.44f;
	const float right[3] = {std::cos(az), std::sin(az), 0};
	const float fwd[3] = {-std::sin(az) * std::cos(el), std::cos(az) * std::cos(el), -std::sin(el)};
	const float up[3] = {right[1] * fwd[2] - right[2] * fwd[1], right[2] * fwd[0] - right[0] * fwd[2], right[0] * fwd[1] - right[1] * fwd[0]};  // right x fwd
	auto dot = [](const float *a, const float *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; };
	float lo[2] = {1e30f, 1e30f}, hi[2] = {-1e30f, -1e30f};
	for (auto &m : meshes) {
		if (!m.visible) continue;
		for (size_t v = 0; v + 2 < m.positions.size(); v += 3) {
			float x = dot(&m.positions[v], right), y = dot(&m.positions[v], up);
			lo[0] = std::min(lo[0], x), hi[0] = std::max(hi[0], x), lo[1] = std::min(lo[1], y), hi[1] = std::max(hi[1], y);
		}
	}
	if (lo[0] > hi[0]) return img;
	float span = std::max(hi[0] - lo[0], hi[1] - lo[1]) * 1.08f;
	if (span <= 0) span = 1;
	float cx = (lo[0] + hi[0]) / 2, cy = (lo[1] + hi[1]) / 2, scale = size / span;
	std::vector<float> depth(size_t(size) * size, std::numeric_limits<float>::max());
	const float light[3] = {-fwd[0] * 0.6f + up[0] * 0.5f - right[0] * 0.3f, -fwd[1] * 0.6f + up[1] * 0.5f - right[1] * 0.3f,
							-fwd[2] * 0.6f + up[2] * 0.5f - right[2] * 0.3f};
	float ll = std::sqrt(dot(light, light));
	for (auto &m : meshes) {
		if (!m.visible) continue;
		auto ci = color.find(m.material);
		const RgbaImage *tex = ci != color.end() && ci->second.width ? &ci->second : nullptr;
		for (size_t t = 0; t + 2 < m.indices.size(); t += 3) {
			uint32_t ix[3] = {m.indices[t], m.indices[t + 1], m.indices[t + 2]};
			float sx[3], sy[3], sz[3];
			for (int k = 0; k < 3; ++k) {
				const float *p = &m.positions[size_t(ix[k]) * 3];
				sx[k] = (dot(p, right) - cx) * scale + size / 2.f;
				sy[k] = size / 2.f - (dot(p, up) - cy) * scale;
				sz[k] = dot(p, fwd);
			}
			// Face normal for light; use vertex normals when present.
			const float *p0 = &m.positions[size_t(ix[0]) * 3], *p1 = &m.positions[size_t(ix[1]) * 3], *p2 = &m.positions[size_t(ix[2]) * 3];
			float e1[3] = {p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]}, e2[3] = {p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]};
			float fn[3] = {e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]};
			float fl = std::sqrt(dot(fn, fn));
			if (fl > 0) fn[0] /= fl, fn[1] /= fl, fn[2] /= fl;
			int x0 = std::max(0, int(std::floor(std::min({sx[0], sx[1], sx[2]})))), x1 = std::min(int(size) - 1, int(std::ceil(std::max({sx[0], sx[1], sx[2]}))));
			int y0 = std::max(0, int(std::floor(std::min({sy[0], sy[1], sy[2]})))), y1 = std::min(int(size) - 1, int(std::ceil(std::max({sy[0], sy[1], sy[2]}))));
			float area = (sx[1] - sx[0]) * (sy[2] - sy[0]) - (sx[2] - sx[0]) * (sy[1] - sy[0]);
			if (std::fabs(area) < 1e-9f) continue;
			for (int y = y0; y <= y1; ++y)
				for (int x = x0; x <= x1; ++x) {
					float px = x + 0.5f, py = y + 0.5f;
					float w0 = ((sx[1] - px) * (sy[2] - py) - (sx[2] - px) * (sy[1] - py)) / area;
					float w1 = ((sx[2] - px) * (sy[0] - py) - (sx[0] - px) * (sy[2] - py)) / area;
					float w2 = 1 - w0 - w1;
					if (w0 < 0 || w1 < 0 || w2 < 0) continue;
					float z = w0 * sz[0] + w1 * sz[1] + w2 * sz[2];
					size_t at = size_t(y) * size + x;
					if (z >= depth[at]) continue;
					float n[3] = {fn[0], fn[1], fn[2]};
					if (m.normals.size() == m.positions.size()) {
						for (int k = 0; k < 3; ++k)
							n[k] = w0 * m.normals[size_t(ix[0]) * 3 + k] + w1 * m.normals[size_t(ix[1]) * 3 + k] + w2 * m.normals[size_t(ix[2]) * 3 + k];
						float nl = std::sqrt(dot(n, n));
						if (nl > 0) n[0] /= nl, n[1] /= nl, n[2] /= nl;
					}
					float shade = 0.3f + 0.7f * std::fabs(dot(n, light) / ll);  // two-sided
					float c[3] = {170, 170, 170};
					if (tex && m.uv0.size() * 3 == m.positions.size() * 2) {
						float u = w0 * m.uv0[ix[0] * 2] + w1 * m.uv0[ix[1] * 2] + w2 * m.uv0[ix[2] * 2];
						float v = w0 * m.uv0[ix[0] * 2 + 1] + w1 * m.uv0[ix[1] * 2 + 1] + w2 * m.uv0[ix[2] * 2 + 1];
						u -= std::floor(u), v -= std::floor(v);
						uint32_t tx = std::min(tex->width - 1, uint32_t(u * tex->width)), ty = std::min(tex->height - 1, uint32_t(v * tex->height));
						const uint8_t *s = &tex->rgba[(size_t(ty) * tex->width + tx) * 4];
						if (s[3] < 128) continue;  // alpha test (leaves, hair)
						c[0] = s[0], c[1] = s[1], c[2] = s[2];
					}
					depth[at] = z;
					uint8_t *d = &img.rgba[at * 4];
					for (int k = 0; k < 3; ++k) d[k] = uint8_t(std::min(255.f, c[k] * shade));
					d[3] = 255;
				}
		}
	}
	return img;
}

// ---- loading ----

Appearance load_appearance(SnoStore &st, const TypeDefs &defs, int32_t id, Bytes &payload) {
	auto rec = st.record(id);
	if (!rec) throw NotFoundError("no record for SNO " + std::to_string(id));
	auto pl = st.try_read(Part::Payload, id);
	if (!pl) throw NotFoundError("no payload for SNO " + std::to_string(id));
	payload = std::move(*pl);
	RecordReader rr(defs);
	rr.external = &payload;
	// Of tStructure only what Appearance::from_record takes: a world chunk's collision meshes, height
	// fields and surface trees lie there too, millions of values (half a gigabyte as a tree).
	rr.keep = [](const TypeDef &t, const FieldDef &f) {
		for (auto &o : t.fields)
			if (o.name == "ptChunks") return f.name == "ptChunks" || f.name == "aabbBounds" || f.name == "ptBoneData";
		return true;
	};
	auto e = st.toc().by_id(id);
	return Appearance::from_record(id, e ? e->name : std::string(), rr.read_record(*rec, st.record_format_hash(id)));
}

thread_local uint32_t texture_max_size = 0;
std::array<std::array<uint8_t, 3>, 3> hero_hair_color{{{32, 15, 4}, {45, 22, 6}, {82, 46, 20}}};  // 002DarkBrown, root, mid, tip (HAIR_STOPS)
SkinTint hero_skin_tint, person_skin_tint;
PersonHair person_hair;
HeroLooks hero_looks;
Dye chosen_dye;

std::optional<Dye> read_dye(SnoStore &st, const TypeDefs &defs, int32_t id) {
	try {
		auto rec = st.record(id);
		if (!rec) return std::nullopt;
		RecordReader rr(defs);
		auto r = rr.read_record(*rec, st.record_format_hash(id));
		auto s = r.find("arColorSamples");
		if (!s || !s->is_array() || s->items.size() < 30) return std::nullopt;
		Dye d;
		d.id = id;
		if (auto e = st.toc().by_id(id)) d.name = e->name;
		if (auto h = r.find("fHiddenFromUI")) d.hidden = h->as_int() != 0;
		for (size_t i = 0; i < 30; ++i)
			for (size_t k = 0; k < 3 && k < s->items[i].items.size(); ++k) d.samples[i][k] = float(s->items[i].items[k].num);
		if (auto w = r.find("rgbaWardrobeColorSwatch"); w && w->is_array())
			for (size_t i = 0; i < 4 && i < w->items.size(); ++i)
				for (size_t k = 0; k < 3 && k < w->items[i].items.size(); ++k) d.swatch[i][k] = uint8_t(w->items[i].items[k].as_int());
		return d;
	} catch (const std::exception &) {
		return std::nullopt;
	}
}

std::vector<Dye> all_dyes(SnoStore &st, const TypeDefs &defs) {
	std::vector<Dye> out;
	for (auto &e : st.toc().entries())
		if (e.group == DYE_GROUP)
			if (auto d = read_dye(st, defs, e.id)) out.push_back(std::move(*d));
	return out;
}

std::optional<RgbaImage> texture_rgba(SnoStore &st, const TypeDefs &defs, int32_t tex) {
	try {
		if (tex <= 0) return std::nullopt;
		auto trec = st.record(tex);
		if (!trec) return std::nullopt;
		RecordReader rr(defs);
		auto t = Texture::from_record(tex, rr.read_record(*trec, st.record_format_hash(tex)), *trec);
		// The first level within texture_max_size; a texture with no level that small (the hero's
		// iris and sclera have one level only: under the scenes' limit the eyes had no texture and
		// drew white) gives its smallest level instead of nothing.
		for (int pass = 0; pass < 2; ++pass) {
			const decltype(t.levels.data()) smallest = [&]() -> decltype(t.levels.data()) {
				decltype(t.levels.data()) best = nullptr;
				for (auto &lv : t.levels)
					if (!lv.face && (!best || std::max(lv.width, lv.height) < std::max(best->width, best->height))) best = &lv;
				return best;
			}();
			for (auto &lv : t.levels) {
				if (lv.face) continue;
				if (pass == 0 && texture_max_size && std::max(lv.width, lv.height) > texture_max_size) continue;
				if (pass == 1 && &lv != smallest) continue;
				std::optional<Bytes> part;
				try {
					part = st.try_read(lv.part, tex);
				} catch (const std::exception &) {
				}
				if (!part) continue;
				RgbaImage img;
				img.width = lv.width, img.height = lv.height, img.rgba = decode_level(t, lv, *part);
				// The level's own blocks beside the pixels, for a format the engine reads as it is and
				// a size of whole blocks. Not a BC1 level with pixels cut out (read as opaque there).
				// BC4 (one channel) is read as red alone, unpacked it is grey: export_glb writes its blocks
				// only for a map of one channel.
				if (auto f = tex_format(t.format)) img.srgb = f->srgb;
				if (auto f = tex_format(t.format); f && lv.width % 4 == 0 && lv.height % 4 == 0) {
					using K = TexFormat::Kind;
					uint8_t kind = f->kind == K::BC1 ? 1 : f->kind == K::BC2 ? 2 : f->kind == K::BC3 ? 3 : f->kind == K::BC4 ? 4 : f->kind == K::BC5 ? 5 : f->kind == K::BC7 ? 7 : 0;
					if (kind) {
						bool cut = false;
						img.blocks = level_blocks(t, lv, *part, &cut);
						if (cut || img.blocks.empty()) img.blocks.clear();
						else img.block_kind = kind, img.rgba_sum = pixel_sum(img.rgba);
						if (img.block_kind) {
							uint32_t at = lv.level;
							std::optional<Bytes> other;  // the part the smaller levels lie in, when it is another
							img.smaller = smaller_levels(lv.width, lv.height, kind == 1 || kind == 4 ? 8 : 16, img.blocks, [&](uint32_t w, uint32_t h) {
								++at;
								for (auto &o : t.levels) {
									if (o.face || o.level != at || o.width != w || o.height != h) continue;
									if (o.part != lv.part && !other) try {
											other = st.try_read(o.part, tex);
										} catch (const std::exception &) {
										}
									if (o.part != lv.part && !other) break;
									bool gone = false;
									auto b = level_blocks(t, o, o.part == lv.part ? *part : *other, &gone);
									if (!gone) return b;
								}
								return std::vector<uint8_t>();
							});
						}
					}
				}
				return img;
			}
			if (!texture_max_size) break;
		}
	} catch (const std::exception &) {
	}
	return std::nullopt;
}

static bool has(const std::string &s, const char *part) {
	std::string a = s, b = part;
	for (auto &c : a) c = char(std::tolower(uint8_t(c)));
	for (auto &c : b) c = char(std::tolower(uint8_t(c)));
	return a.find(b) != std::string::npos;
}

void shader_draw_mode(const std::string &sh, DrawMaterial &m) {
	// A9a: our reading of the shader map names (1,442 names over 104,630 materials).
	if (has(sh, "alphatest") || has(sh, "_alpha") || has(sh, "cutout") || has(sh, "hair")) m.alpha = AlphaMode::Mask;
	else if (has(sh, "_blend") && (has(sh, "vfx") || has(sh, "unlit"))) m.alpha = AlphaMode::Blend;
	// 10 M12: actor_transparent_pbr (the heroes' eye shadow: black, its alpha the shade)
	else if (has(sh, "actor_transparent")) m.alpha = AlphaMode::Blend;
	m.double_sided = has(sh, "twosided") || has(sh, "speed_tree") || has(sh, "hair") || m.alpha == AlphaMode::Mask;
	m.unlit = has(sh, "unlit");
}

// Nearest-texel sample of channel `ch` at (x, y) of a w x h grid.
static uint8_t sample(const RgbaImage &img, uint32_t x, uint32_t y, uint32_t w, uint32_t h, int ch) {
	uint32_t tx = uint32_t(uint64_t(x) * img.width / w), ty = uint32_t(uint64_t(y) * img.height / h);
	return img.rgba[(size_t(ty) * img.width + tx) * 4 + ch];
}

static float srgb_to_linear(float v) { return v <= 0.04045f ? v / 12.92f : std::pow((v + 0.055f) / 1.055f, 2.4f); }
static float linear_to_srgb(float v) {
	v = std::clamp(v, 0.f, 1.f);
	return v <= 0.0031308f ? v * 12.92f : 1.055f * std::pow(v, 1 / 2.4f) - 0.055f;
}

// 10 M11: the skin colour choice on a hero_opaque_skin material (see SkinTint in the header).
// A townsperson's: npc_opaque_skin, npc_opaque_alphatest_skin.
static bool is_person_skin_shader(const std::string &shader) { return shader.rfind("npc_", 0) == 0 && shader.find("_skin") != std::string::npos; }

static void apply_skin_tint(SnoStore &st, const TypeDefs &defs, const MaterialParams &mp, RgbaImage &color, const SkinTint &t) {
	static const int32_t base_slot[4] = {SLOT_COLOR, SLOT_SKIN_COLOR2, SLOT_SKIN_FRECKLE, SLOT_SKIN_VITILIGO};
	int b = std::clamp(t.base, 0, 3);
	if (b != 0)
		if (auto c = texture_rgba(st, defs, mp.texture(base_slot[b]))) color = std::move(*c);
	if (color.rgba.empty()) return;
	auto mask = texture_rgba(st, defs, mp.texture(SLOT_SKIN_MASK));
	for (uint32_t y = 0; y < color.height; ++y)
		for (uint32_t x = 0; x < color.width; ++x) {
			uint8_t *p = &color.rgba[(size_t(y) * color.width + x) * 4];
			float r = p[0] / 255.f, g = p[1] / 255.f, bl = p[2] / 255.f;
			// RGB -> HSV, hue in turns
			float mx = std::max({r, g, bl}), mn = std::min({r, g, bl}), dl = mx - mn, h = 0;
			if (dl > 0) {
				if (mx == r) h = std::fmod((g - bl) / dl, 6.f);
				else if (mx == g) h = (bl - r) / dl + 2;
				else h = (r - g) / dl + 4;
				h /= 6;
			}
			float s = mx > 0 ? dl / mx : 0, v = mx;
			h = h + t.hue, h -= std::floor(h);
			s = std::clamp(s + t.saturation, 0.f, 1.f), v = std::clamp(v + t.value, 0.f, 1.f);
			// HSV -> RGB
			float hh = h * 6, c = v * s, xx = c * (1 - std::fabs(std::fmod(hh, 2.f) - 1)), m = v - c, o[3];
			int sec = int(hh) % 6;
			const float tab[6][3] = {{c, xx, 0}, {xx, c, 0}, {0, c, xx}, {0, xx, c}, {xx, 0, c}, {c, 0, xx}};
			float w = mask ? sample(*mask, x, y, color.width, color.height, 0) / 255.f : 1.f;
			for (int k = 0; k < 3; ++k) {
				o[k] = linear_to_srgb(srgb_to_linear(tab[sec][k] + m) * t.darken);
				float base = p[k] / 255.f;
				p[k] = uint8_t(std::lround(std::clamp(base + (o[k] - base) * w, 0.f, 1.f) * 255));
			}
		}
}

// 10 M12 (see HeroLooks): the eye, makeup and markings.
static void bake_eye(SnoStore &st, const TypeDefs &defs, const MaterialParams &mp, RgbaImage &color) {
	// a Hero_Eye material without textures (global_eyeball_mat) takes the base eye's
	auto sclera = texture_rgba(st, defs, mp.texture(SLOT_LAYER1_COLOR) > 0 ? mp.texture(SLOT_LAYER1_COLOR) : EYE_SCLERA);
	if (color.rgba.empty())
		if (auto c = texture_rgba(st, defs, EYE_IRIS)) color = std::move(*c);
	if (color.rgba.empty() || !sclera) return;
	const RgbaImage iris = color;  // the iris texture fills the UVs; the eyeball's UVs are wider
	std::optional<RgbaImage> mask;
	if (hero_looks.eye) mask = texture_rgba(st, defs, EYE_IRIS_MASK);
	for (uint32_t y = 0; y < color.height; ++y)
		for (uint32_t x = 0; x < color.width; ++x) {
			uint8_t *p = &color.rgba[(size_t(y) * color.width + x) * 4];
			// the iris at EYE_IRIS_SCALE of the eyeball's UVs, around their middle
			float u = 0.5f + ((x + 0.5f) / color.width - 0.5f) / EYE_IRIS_SCALE, v = 0.5f + ((y + 0.5f) / color.height - 0.5f) / EYE_IRIS_SCALE;
			float a = 0, c[3] = {0, 0, 0};
			if (u >= 0 && u < 1 && v >= 0 && v < 1) {
				uint32_t ix = uint32_t(u * iris.width), iy = uint32_t(v * iris.height);
				const uint8_t *q = &iris.rgba[(size_t(iy) * iris.width + ix) * 4];
				a = q[3] / 255.f;
				for (int k = 0; k < 3; ++k) c[k] = q[k] / 255.f;
				if (hero_looks.eye) {
					// the grey iris (about 0.45 on average) carries the chosen colour
					float g = (c[0] + c[1] + c[2]) / 3 / 0.45f;
					float t = mask ? mask->rgba[(size_t(uint32_t(v * mask->height)) * mask->width + uint32_t(u * mask->width)) * 4] / 255.f : 0.5f;
					for (int k = 0; k < 3; ++k)
						c[k] = std::clamp((hero_looks.iris_inner[k] + (hero_looks.iris_outer[k] - hero_looks.iris_inner[k]) * t) * g, 0.f, 1.f);
				}
			}
			for (int k = 0; k < 3; ++k) {
				float s = sample(*sclera, x, y, color.width, color.height, k) / 255.f;
				p[k] = uint8_t(std::lround((s + (c[k] - s) * a) * 255));
			}
			p[3] = 255;
		}
}

static void bake_makeup(SnoStore &st, const TypeDefs &defs, RgbaImage &color) {
	auto m = texture_rgba(st, defs, hero_looks.makeup);
	if (!m) return;
	for (uint32_t y = 0; y < color.height; ++y)
		for (uint32_t x = 0; x < color.width; ++x) {
			uint8_t *p = &color.rgba[(size_t(y) * color.width + x) * 4];
			float a = std::clamp(sample(*m, x, y, color.width, color.height, 3) / 255.f * hero_looks.makeup_intensity, 0.f, 1.f);
			for (int k = 0; k < 3; ++k) {
				float s = sample(*m, x, y, color.width, color.height, k);
				p[k] = uint8_t(std::lround(p[k] + (s - p[k]) * a));
			}
		}
}

static void bake_marking(SnoStore &st, const TypeDefs &defs, int32_t tex, RgbaImage &color) {
	if (tex <= 0) return;
	auto m = texture_rgba(st, defs, tex);
	if (!m || m->width < 16) return;  // the 4 x 4 stand-ins: no marking on this part
	const auto &pt = hero_looks.mark_paint;
	for (uint32_t y = 0; y < color.height; ++y)
		for (uint32_t x = 0; x < color.width; ++x) {
			float w = sample(*m, x, y, color.width, color.height, 0) / 255.f;
			if (w <= 0) continue;
			uint8_t *p = &color.rgba[(size_t(y) * color.width + x) * 4];
			// along the samples: 0 at the mask's edge, 2 at its full value
			float f = w * 2;
			int i = std::min(int(f), 1);
			for (int k = 0; k < 3; ++k) {
				float lin = pt[i][k] + (pt[i + 1][k] - pt[i][k]) * (f - i);
				float s = linear_to_srgb(lin) * 255;
				p[k] = uint8_t(std::lround(p[k] + (s - p[k]) * std::min(w * 1.25f, 0.95f)));
			}
		}
}

// 07 A15: the chosen dye over the colour texture where the dye mask names a zone.
static void bake_dye(SnoStore &st, const TypeDefs &defs, const MaterialParams &mp, RgbaImage &color) {
	auto mask = texture_rgba(st, defs, mp.texture(SLOT_DYE_MASK));
	auto ramp = texture_rgba(st, defs, mp.texture(SLOT_DYE_RAMP));
	if (!mask || !ramp || mask->width < 8) return;
	const auto &sm = chosen_dye.samples;
	for (uint32_t y = 0; y < color.height; ++y)
		for (uint32_t x = 0; x < color.width; ++x) {
			int zone = int(std::lround(sample(*mask, x, y, color.width, color.height, 0) * 10.f / 255.f));
			if (zone <= 0) continue;
			zone = std::min(zone, 9);
			float t = sample(*ramp, x, y, color.width, color.height, 0) / 255.f;
			const auto &lo = sm[zone * 3], &md = sm[zone * 3 + 1], &hi = sm[zone * 3 + 2];
			uint8_t *p = &color.rgba[(size_t(y) * color.width + x) * 4];
			for (int k = 0; k < 3; ++k) {
				float v = t < 0.5f ? lo[k] + (md[k] - lo[k]) * t * 2 : md[k] + (hi[k] - md[k]) * (t - 0.5f) * 2;
				p[k] = uint8_t(std::lround(std::clamp(linear_to_srgb(v), 0.f, 1.f) * 255));
			}
		}
}

bool is_crystal_material(const MaterialParams &mp) {
	if (mp.shader_name.find("crystal") != std::string::npos) return true;
	if (mp.shader_name.find("emissive") != std::string::npos) return false;
	for (auto &kv : mp.value_names)
		if (kv.second == "Crystal Mask Bias") return true;
	return false;
}

std::array<float, 3> emissive_factor(const MaterialParams &mp, const std::array<float, 3> *through) {
	float power = 1, texture_power = 1, env_power = 1;
	const std::array<float, 4> *color = nullptr, *own = nullptr;
	bool sourced = has_emissive_source(mp);
	for (auto &kv : mp.value_names) {
		auto s = mp.scalars.find(kv.first);
		if (kv.second == "emissive multiplier" && s != mp.scalars.end()) power = s->second;
		if (kv.second == "Emissive Texture Multiplier" && s != mp.scalars.end()) texture_power = s->second;
		if (kv.second == "Env Emissive Multiplier" && s != mp.scalars.end()) env_power = s->second;  // the scenery's name for it
		if (kv.second == "emissive color") color = mp.vector(kv.first);
		if (kv.second == "color") own = mp.vector(kv.first);
	}
	power *= texture_power * env_power;
	if (sourced) color = nullptr;
	if (mp.texture(SLOT_COLOR) > 0) own = nullptr;
	std::array<float, 3> f;
	float most = 1;
	for (int k = 0; k < 3; ++k) {
		f[k] = std::max(0.f, power * (color ? (*color)[k] : 1.f) * (own ? (*own)[k] : 1.f) * (through ? (*through)[k] : 1.f));
		most = std::max(most, f[k]);
	}
	// Over 1 the whole colour is brought down, not each part cut: a strong blue stays blue.
	for (float &v : f) v /= most;
	return f;
}

static bool is_glass(const std::string &shader) { return shader.find("glass") != std::string::npos; }

static bool light_goes_by_day(const MaterialParams &mp) {
	for (auto &kv : mp.by_day) {
		auto n = mp.value_names.find(kv.first);
		if (n != mp.value_names.end() && (n->second == "emissive multiplier" || n->second == "emissive color" ||
				n->second == "Emissive Texture Multiplier" || n->second == "Env Emissive Multiplier"))
			return true;
	}
	return false;
}

bool has_emissive_source(const MaterialParams &mp) {
	if (mp.texture(SLOT_LAYER1_COLOR) <= 0) return false;
	for (auto &kv : mp.value_names)
		if (kv.second == "Emissive Color Source")
			if (auto s = mp.scalars.find(kv.first); s != mp.scalars.end()) return s->second == 1;
	return false;
}

void color_emissive(RgbaImage &mask, const RgbaImage &color, float u_scale, float v_scale) {
	if (mask.rgba.empty() || color.rgba.empty()) return;
	float lin[256];
	for (int i = 0; i < 256; ++i) lin[i] = srgb_to_linear(i / 255.f);
	for (uint32_t y = 0; y < mask.height; ++y)
		for (uint32_t x = 0; x < mask.width; ++x) {
			uint8_t *p = &mask.rgba[(size_t(y) * mask.width + x) * 4];
			float u = (x + 0.5f) / mask.width * u_scale, v = (y + 0.5f) / mask.height * v_scale;
			uint32_t cx = std::min(uint32_t((u - std::floor(u)) * color.width), color.width - 1);
			uint32_t cy = std::min(uint32_t((v - std::floor(v)) * color.height), color.height - 1);
			const uint8_t *c = &color.rgba[(size_t(cy) * color.width + cx) * 4];
			float m = lin[std::max({p[0], p[1], p[2]})];
			for (int k = 0; k < 3; ++k) p[k] = uint8_t(std::lround(linear_to_srgb(m * lin[c[k]]) * 255));
		}
	mask.blocks.clear(), mask.block_kind = 0;  // no longer the game's own blocks
}

float named_scalar(const MaterialParams &mp, const char *name, float other) {
	for (auto &kv : mp.value_names)
		if (kv.second == name)
			if (auto s = mp.scalars.find(kv.first); s != mp.scalars.end()) return s->second;
	return other;
}

const ShaderDefaults &map_defaults(SnoStore &st, const TypeDefs &defs, int32_t shader_map) {
	static std::mutex lock;
	static std::map<int32_t, ShaderDefaults> known;  // a map's nodes stay where they are
	std::lock_guard<std::mutex> hold(lock);
	auto it = known.find(shader_map);
	if (it != known.end()) return it->second;
	ShaderDefaults found;
	try {
		RecordReader rr(defs);
		rr.sno_name = [&](int32_t id) {
			auto e = st.toc().by_id(id);
			return e ? e->name : std::string();
		};
		int32_t shader = -1;
		if (shader_map > 0)
			if (auto m = st.record(shader_map)) shader = shader_of_map(rr.read_record(*m, st.record_format_hash(shader_map)));
		// Only the lists of values: the record also holds the compiled programs.
		rr.keep = [](const TypeDef &, const FieldDef &f) {
			for (const char *n : {"ptPasses", "tUsedScalarMaterialValues", "tUsedVectorMaterialValues", "tUsedStaticBranchMaterialValues",
								  "snoMaterialValue", "flDefaultValue", "vDefaultValue"})
				if (f.name == n) return true;
			return false;
		};
		if (shader > 0)
			if (auto r = st.record(shader)) found = shader_defaults(rr.read_record(*r, st.record_format_hash(shader)));
	} catch (const std::exception &) {
	}
	return known.emplace(shader_map, std::move(found)).first->second;
}

bool paints_nothing(SnoStore &st, const TypeDefs &defs, int32_t shader_map) {
	static std::mutex lock;
	static std::map<int32_t, bool> known;
	{
		std::lock_guard<std::mutex> hold(lock);
		if (auto it = known.find(shader_map); it != known.end()) return it->second;
	}
	bool nothing = false;
	try {
		RecordReader rr(defs);
		int32_t shader = -1;
		if (shader_map > 0)
			if (auto m = st.record(shader_map)) shader = shader_of_map(rr.read_record(*m, st.record_format_hash(shader_map)));
		rr.keep = [](const TypeDef &, const FieldDef &f) {   // (the compiled programs themselves stay unread)
			for (const char *n : {"ptPasses", "eRenderLayer", "ptPerms", "tPrograms", "ptResourceSlot", "tUsedScalarMaterialValues",
								  "tUsedVectorMaterialValues", "tUsedStaticBranchMaterialValues", "snoMaterialValue"})
				if (f.name == n) return true;
			return false;
		};
		if (shader > 0)
			if (auto r = st.record(shader)) nothing = shader_paints_nothing(rr.read_record(*r, st.record_format_hash(shader)));
	} catch (const std::exception &) {
		// (a shader that cannot be read says nothing of itself: drawn as before)
	}
	std::lock_guard<std::mutex> hold(lock);
	return known.emplace(shader_map, nothing).first->second;
}

// A named colour of a material, or its shader's default for it; nothing when the shader does not list it.
static std::optional<std::array<float, 3>> shader_color(const MaterialParams &mp, const ShaderDefaults &defaults, const char *name) {
	auto k = defaults.find(name);
	if (k == defaults.end() || k->second.size() < 3) return std::nullopt;
	if (auto c = named_vector(mp, name)) return std::array<float, 3>{(*c)[0], (*c)[1], (*c)[2]};
	return std::array<float, 3>{k->second[0], k->second[1], k->second[2]};
}

std::optional<std::array<float, 3>> color_let_through(const MaterialParams &mp, const ShaderDefaults &defaults) {
	if (defaults.count("emissive color")) return std::nullopt;
	return shader_color(mp, defaults, "Translucency Color");
}

const std::array<float, 4> *named_vector(const MaterialParams &mp, const char *name) {
	for (auto &kv : mp.value_names)
		if (kv.second == name)
			if (auto v = mp.vector(kv.first)) return v;
	return nullptr;
}

void gradient_emissive(RgbaImage &mask, const RgbaImage &gradient, float row) {
	if (mask.rgba.empty() || gradient.rgba.empty()) return;
	uint32_t y = uint32_t(std::lround(std::clamp(row, 0.f, 1.f) * (gradient.height - 1)));
	const uint8_t *line = &gradient.rgba[size_t(y) * gradient.width * 4];
	for (size_t i = 0; i + 3 < mask.rgba.size(); i += 4) {
		uint8_t *p = &mask.rgba[i];
		uint32_t level = std::max({p[0], p[1], p[2]});
		const uint8_t *c = line + size_t(level * (gradient.width - 1) / 255) * 4;
		// The mask counts too: a gradient white all along (the lamps') must not light the dark parts.
		float m = srgb_to_linear(level / 255.f);
		for (int k = 0; k < 3; ++k) p[k] = uint8_t(std::lround(linear_to_srgb(m * srgb_to_linear(c[k] / 255.f)) * 255));
	}
	mask.blocks.clear(), mask.block_kind = 0;  // no longer the game's own blocks
}

// Linear sample of channel `ch` (0..1) at (u, v); `wrap` repeats the picture.
static float sample_at(const RgbaImage &img, float u, float v, int ch, bool wrap) {
	auto place = [wrap](float t, uint32_t size, uint32_t &a, uint32_t &b) {
		float p = (wrap ? t - std::floor(t) : std::clamp(t, 0.f, 1.f)) * float(size) - 0.5f, lo = std::floor(p);
		int n = int(size), i = int(lo), k = i + 1;
		a = uint32_t(wrap ? (i + n) % n : std::clamp(i, 0, n - 1)), b = uint32_t(wrap ? (k + n) % n : std::clamp(k, 0, n - 1));
		return p - lo;
	};
	uint32_t x0, x1, y0, y1;
	float fx = place(u, img.width, x0, x1), fy = place(v, img.height, y0, y1);
	auto at = [&](uint32_t x, uint32_t y) { return img.rgba[(size_t(y) * img.width + x) * 4 + ch] / 255.f; };
	return (at(x0, y0) * (1 - fx) + at(x1, y0) * fx) * (1 - fy) + (at(x0, y1) * (1 - fx) + at(x1, y1) * fx) * fy;
}

RgbaImage effect_picture(const EffectPaint &e) {
	RgbaImage out;
	if (!e.mask || !e.color || e.mask->rgba.empty() || e.color->rgba.empty()) return out;
	// OURS: up to 256 a side. 512 made the kept models a quarter larger and twice as long to make.
	uint32_t w = e.mask->width, h = e.mask->height;
	for (auto &n : e.noise)
		if (n.image && !n.image->rgba.empty()) {
			w = std::max(w, uint32_t(n.image->width * std::max(n.u_scale, 1.f)));
			h = std::max(h, uint32_t(n.image->height * std::max(n.v_scale, 1.f)));
		}
	w = std::clamp(w, 4u, 256u), h = std::clamp(h, 4u, 256u);
	out.width = w, out.height = h, out.rgba.resize(size_t(w) * h * 4);
	auto tone = [&e](float u, float v, bool wrap) {
		float c[3], most = 1;
		for (int k = 0; k < 3; ++k) {
			c[k] = srgb_to_linear(sample_at(*e.color, u, v, k, wrap)) * std::max(e.intensity, 0.f);
			most = std::max(most, c[k]);
		}
		// Over 1 the whole colour is brought down, as the light is (A9k).
		std::array<uint8_t, 3> t;
		for (int k = 0; k < 3; ++k) t[k] = uint8_t(std::lround(linear_to_srgb(c[k] / most) * 255));
		return t;
	};
	std::vector<std::array<uint8_t, 3>> line;  // the gradient's row, once for every level
	if (e.along)
		for (int i = 0; i < 1024; ++i) line.push_back(tone(i / 1023.f, e.row, false));
	for (uint32_t y = 0; y < h; ++y)
		for (uint32_t x = 0; x < w; ++x) {
			float u = (x + 0.5f) / w, v = (y + 0.5f) / h;
			float level = sample_at(*e.mask, u * e.mask_u, v * e.mask_v, 0, true);
			for (auto &n : e.noise)
				if (n.image && !n.image->rgba.empty()) {
					float s = sample_at(*n.image, u * n.u_scale, v * n.v_scale, 0, true);
					level *= s + (1 - s) * std::clamp(n.to_white, 0.f, 1.f);
				}
			level *= std::max(e.gain, 0.f);
			auto c = e.along ? line[size_t(std::lround(std::clamp(level, 0.f, 1.f) * 1023))] : tone(u, v, true);
			uint8_t *p = &out.rgba[(size_t(y) * w + x) * 4];
			std::copy(c.begin(), c.end(), p);
			p[3] = uint8_t(std::lround(std::clamp(level * e.alpha, 0.f, 1.f) * 255));
		}
	return out;
}

RgbaImage zone_colors(const RgbaImage &mask, const std::array<std::array<float, 3>, 5> &colors) {
	RgbaImage out;
	out.width = mask.width, out.height = mask.height, out.rgba.resize(mask.rgba.size());
	for (size_t i = 0; i + 3 < mask.rgba.size(); i += 4) {
		auto c = colors[0];
		for (int z = 0; z < 4; ++z)
			for (int k = 0; k < 3; ++k) c[k] += (colors[z + 1][k] - c[k]) * (mask.rgba[i + z] / 255.f);
		for (int k = 0; k < 3; ++k) out.rgba[i + k] = uint8_t(std::lround(linear_to_srgb(std::clamp(c[k], 0.f, 1.f)) * 255));
		out.rgba[i + 3] = 255;
	}
	return out;
}

RgbaImage zone_values(const RgbaImage &mask, const std::array<float, 5> &values) {
	RgbaImage out;
	out.width = mask.width, out.height = mask.height, out.rgba.resize(mask.rgba.size());
	for (size_t i = 0; i + 3 < mask.rgba.size(); i += 4) {
		float v = values[0];
		for (int z = 0; z < 4; ++z) v += (values[z + 1] - v) * (mask.rgba[i + z] / 255.f);
		uint8_t b = uint8_t(std::lround(std::clamp(v, 0.f, 1.f) * 255));
		out.rgba[i] = out.rgba[i + 1] = out.rgba[i + 2] = b, out.rgba[i + 3] = 255;
	}
	return out;
}

bool rows_alike(const RgbaImage &g) {
	// 16 of 255: block compression leaves small steps between equal rows.
	size_t line = size_t(g.width) * 4;
	for (size_t i = line; i < g.rgba.size(); ++i)
		if (i % 4 != 3 && std::abs(int(g.rgba[i]) - int(g.rgba[i % line])) > 16) return false;
	return !g.rgba.empty();
}

bool is_gradient_light(const std::string &shader) {
	return has(shader, "emis") && !has(shader, "dissolve") && !has(shader, "iridescent") && !has(shader, "colornoise");
}

bool is_grey(const RgbaImage &img) {
	// 12 of 255: BC7 holds a grey picture with a few steps between its channels.
	for (size_t i = 0; i + 3 < img.rgba.size(); i += 4) {
		auto [lo, hi] = std::minmax({img.rgba[i], img.rgba[i + 1], img.rgba[i + 2]});
		if (hi - lo > 12) return false;
	}
	return true;
}

bool fades_by_vertex(const Mesh &m) {
	if (m.positions.empty() || m.colors.size() / 4 != m.positions.size() / 3) return false;
	for (size_t i = 3; i < m.colors.size(); i += 4)
		if (m.colors[i] != 255) return true;
	return false;
}

float shown_of(const MaterialParams &mp) {
	return has(mp.shader_name, "actor_transparent") && has(mp.shader_name, "fog") ? named_scalar(mp, "Alpha Brightness Global", -1) : -1;
}

bool lies_softly(const std::string &sh) { return has(sh, "gsoft") && !has(sh, "dissolve"); }

// (distance / d) ^ power is half where this much of a curve that is half at its middle is
float soft_distance(float distance, float power) {
	if (distance <= 0) return 0;
	return power <= 0 ? 0 : std::min(distance, 2 * distance * std::pow(0.5f, 1 / power));
}

void soft_sheet(DrawMaterial &d, const RgbaImage &mask) {
	if (mask.rgba.empty()) return;
	auto &c = d.color;
	for (uint32_t y = 0; y < c.height; ++y)
		for (uint32_t x = 0; x < c.width; ++x) c.rgba[(size_t(y) * c.width + x) * 4 + 3] = sample(mask, x, y, c.width, c.height, 0);
	c.blocks.clear(), c.block_kind = 0;   // (the file's own blocks do not have this alpha)
	d.alpha = AlphaMode::Blend;
}

// A9ag: the shaders of several flows or depths: the lava of the living and the ice about a soulstone.
const int32_t SLOT_LAYER2_COLOR = 13, SLOT_LAYER1_NORMAL = 47, SLOT_LAYER2_NORMAL = 48, SLOT_LAYER1_LIGHT = 201;
bool is_lava(const std::string &shader) { return shader.rfind("procgen_lava", 0) == 0; }
bool is_deep(const std::string &shader) { return is_lava(shader) || has(shader, "parallax_ice"); }

// A9ah. Shaders that bring their own pictures (ShaderDefinition.ptPasses[].tDefaultTextures, what fills a slot the material leaves
// empty): the swarmers' seed, whose materials name none at all, and the falling water.
static bool is_seed(const std::string &shader) { return shader.rfind("SwarmerSeed", 0) == 0; }
static bool is_falling_water(const std::string &shader) { return shader.rfind("waterfall_blend", 0) == 0; }
static bool paints_by_shader(const std::string &shader) { return is_seed(shader) || is_falling_water(shader); }
static int32_t shader_picture(SnoStore &st, const TypeDefs &defs, int32_t shader_map, int32_t slot) {
	static std::mutex lock;
	static std::map<int32_t, std::map<int32_t, int32_t>> known;
	std::lock_guard<std::mutex> hold(lock);
	auto it = known.find(shader_map);
	if (it == known.end()) {
		std::map<int32_t, int32_t> found;
		try {
			RecordReader rr(defs);
			int32_t shader = -1;
			if (auto m = st.record(shader_map)) shader = shader_of_map(rr.read_record(*m, st.record_format_hash(shader_map)));
			rr.keep = [](const TypeDef &, const FieldDef &f) {
				return f.name == "ptPasses" || f.name == "tDefaultTextures" || f.name == "eShaderTex" || f.name == "snoTexture";
			};
			if (shader > 0)
				if (auto r = st.record(shader)) {
					const json::Value rec = rr.read_record(*r, st.record_format_hash(shader));
					if (auto passes = rec.find("ptPasses"); passes && passes->is_array())
						for (auto &pass : passes->items)
							if (auto list = pass.find("tDefaultTextures"); list && list->is_array())
								for (auto &e : list->items) {
									auto at = e.find("eShaderTex"), t = e.find("snoTexture");
									if (!at || !t) continue;
									const int64_t id = t->is_object() ? (t->find("sno") ? t->find("sno")->as_int(-1) : -1) : t->as_int(-1);
									if (id > 0) found.emplace(int32_t(at->as_int(-1)), int32_t(id));
								}
				}
		} catch (const std::exception &) {
			// (not stored here: nothing is known of it)
		}
		it = known.emplace(shader_map, std::move(found)).first;
	}
	auto k = it->second.find(slot);
	return k == it->second.end() ? -1 : k->second;
}

static std::optional<MaterialParams> params_of(SnoStore &st, const TypeDefs &defs, int32_t material) {
	auto rec = st.record(material);
	if (!rec) return std::nullopt;
	RecordReader rr(defs);
	rr.sno_name = [&](int32_t id) {
		auto e = st.toc().by_id(id);
		return e ? e->name : std::string();
	};
	return material_params(rr.read_record(*rec, st.record_format_hash(material)));
}

// A7d. What of the laid over material `mp` (merged with the one under it) goes by its time, and how it dissolves.
// HYPOTHESIS: with "Alpha Dissolve" what shows is where slot 94 is under it (1 is the whole body, 0 none of it: so the looks "..._teleportIn"
// and "..._teleportOut" have it), and inside that edge lie three bands, each as wide as its "thickness" (below 0: inwards), of its own
// colour, which also shines by "Dissolve Emissive Intensity". With "Character Dissolve" the picture is slot 46 mixed with slot 94 by
// "Character Dissolve Swipe". "Dissolve UV Method" 0 is the mesh's UVs ("..._DissolveUsesUVs" differs by it from its twin).
static void lay_over(SnoStore &st, const TypeDefs &defs, const MaterialParams &mp, DrawMaterial &d) {
	auto &o = d.over;
	o.seconds = mp.seconds, o.again = (mp.flags & 0x800) != 0;
	const auto &defaults = map_defaults(st, defs, mp.shader);
	const bool dissolving = has(d.shader, "issolve") && mp.texture(SLOT_DISSOLVE) > 0 && d.alpha != AlphaMode::Blend;
	if (dissolving) o.dissolves = defaults.count("Alpha Dissolve") ? 1 : defaults.count("Character Dissolve") ? 2 : 0;
	// (the one shader with both, monster_opaque_skin_dissolve, leaves the first at 1 in all of its materials laid over)
	if (o.dissolves == 1 && has(d.shader, "skin_dissolve") && defaults.count("Character Dissolve")) o.dissolves = 2;
	const bool lit = !d.emissive.rgba.empty() || !d.emissive.blocks.empty();
	static const std::set<std::string> shown = {"Alpha Dissolve", "Character Dissolve", "Character Dissolve Swipe", "Dissolve Emissive Intensity",
		"Dissolve Layer 1 thickness", "Dissolve Layer 2 thickness", "Dissolve Layer 3 thickness", "dissolve layer 1 color",
		"dissolve layer 2 color", "dissolve layer 3 color"};
	bool moves = false;
	for (auto &kv : mp.by_time)
		if (auto n = mp.value_names.find(kv.first); n != mp.value_names.end())
			moves |= (o.dissolves && shown.count(n->second)) || (lit && n->second.find("missive") != std::string::npos);
	if (!o.dissolves && (!moves || d.alpha == AlphaMode::Blend)) return;
	const int steps = moves ? 64 : 2;
	auto number = [&](const MaterialParams &p, const char *name, float other) {
		auto k = defaults.find(name);
		return named_scalar(p, name, k != defaults.end() && k->second.size() == 1 ? k->second[0] : other);
	};
	std::vector<float> rows(size_t(OVER_ROWS) * steps * 4, 0.f);
	for (int i = 0; i < steps; ++i) {
		const MaterialParams p = mp.when(float(i) / (steps - 1));
		auto at = [&](int row) { return &rows[(size_t(row) * steps + i) * 4]; };
		at(0)[0] = number(p, o.dissolves == 2 ? "Character Dissolve" : "Alpha Dissolve", 1);
		at(0)[1] = number(p, "Character Dissolve Swipe", 0);
		at(0)[2] = number(p, "Dissolve Emissive Intensity", 0);
		const auto light = emissive_factor(p, nullptr);
		for (int k = 0; k < 3; ++k) at(2)[k] = light[k];
		for (int b = 0; b < 3; ++b) {
			const std::string n = std::to_string(b + 1);
			at(1)[b] = number(p, ("Dissolve Layer " + n + " thickness").c_str(), 0);
			if (auto c = shader_color(p, defaults, ("dissolve layer " + n + " color").c_str()))
				for (int k = 0; k < 3; ++k) at(3 + b)[k] = (*c)[k];
		}
	}
	o.rows = std::move(rows), o.steps = steps;
	o.by_place = o.dissolves == 1 && number(mp, "Dissolve UV Method", 0) == 1;
	for (auto &t : mp.textures) {
		if (t.texture <= 0) continue;
		float *to = t.slot == SLOT_DISSOLVE ? o.mask_scale : t.slot == SLOT_DISSOLVE_NOISE ? o.noise_scale : t.slot == SLOT_EMISSIVE ? o.light_scale : nullptr;
		if (to) to[0] = t.u_scale, to[1] = t.v_scale;
	}
	if (o.dissolves)
		if (auto m = texture_rgba(st, defs, mp.texture(SLOT_DISSOLVE))) o.mask = std::move(*m);
	if (o.dissolves == 2)
		if (auto m = texture_rgba(st, defs, mp.texture(SLOT_DISSOLVE_NOISE))) o.noise = std::move(*m);
}

DrawMaterial draw_material(SnoStore &st, const TypeDefs &defs, int32_t material, bool pbr, int32_t over) {
	DrawMaterial d;
	MaterialParams mp;
	try {
		auto own = params_of(st, defs, material);
		if (!own) return d;
		mp = std::move(*own);
	} catch (const std::exception &) {
		return d;
	}
	MaterialParams still;   // A7d: the merged one as its record has it; `mp` is drawn with each value at its most, so that no light is left out
	if (over > 0) {
		try {
			if (auto o = params_of(st, defs, over)) {
				still = mp = laid_over(mp, *o);
				for (auto &kv : mp.by_time)
					if (mp.scalars.count(kv.first)) {
						float most = kv.second.front().second[0];
						for (auto &k : kv.second) most = std::max(most, k.second[0]);
						mp.scalars[kv.first] = most;
					}
				d.over.material = over;
			}
		} catch (const std::exception &) {
			// (encrypted or not here: the one under it alone)
		}
	}
	d.shader = mp.shader_name;
	d.never_drawn = (mp.flags & 8) != 0;
	d.bare = std::none_of(mp.textures.begin(), mp.textures.end(), [](const MaterialTexture &t) { return t.texture > 0; });
	if (auto e = st.toc().by_id(d.over.material > 0 ? over : material)) d.name = e->name;
	d.paints_nothing = mp.shader <= 0 || paints_nothing(st, defs, mp.shader);   // A9ac (no shader at all: the eyes' shadows and lashes of 25 materials)
	shader_draw_mode(d.shader, d);
	if (auto t = mp.vector(MV_COLOR_GLOBAL_TINT)) d.tint = *t;
	if (auto c = texture_rgba(st, defs, mp.texture(SLOT_COLOR))) d.color = std::move(*c), d.own_color = !d.color.rgba.empty();
	d.shaped = mp.texture(SLOT_SHAPE_MASK) > 0;
	d.shown = shown_of(mp);
	d.by_vertex = d.alpha == AlphaMode::Blend;   // (not a sheet on the ground, A9p: the alpha of some of those is something else)
	// A9e: an effect by its shader's name, or (HYPOTHESIS) by its record: the effects' way of colouring
	// ("zSwitch Actor Color Method") with a shape mask and no colour texture. 278 materials of 20
	// shaders with names of their own: the wandering death's skirt, Inarius's wings, steam, god rays.
	d.effect = d.shader.rfind("vfx_", 0) == 0;
	if (!d.effect && d.shaped && mp.texture(SLOT_COLOR) <= 0)
		for (auto &kv : mp.value_names) d.effect |= kv.second == "zSwitch Actor Color Method";
	// A9o: slot 1 holds zones, not colours.
	std::optional<RgbaImage> zone_rough, zone_metal;
	if (d.own_color && has(d.shader, "multimat")) {
		const auto &defaults = map_defaults(st, defs, mp.shader);
		if (defaults.count("MultiMat_Albedo_00")) {
			std::array<std::array<float, 3>, 5> colors;
			std::array<float, 5> rough, metal;
			for (int z = 0; z < 5; ++z) {
				std::string n = "_0" + std::to_string(z);
				auto number = [&](const std::string &name) {
					auto k = defaults.find(name);
					return named_scalar(mp, name.c_str(), k != defaults.end() && k->second.size() == 1 ? k->second[0] : 0.f);
				};
				rough[z] = number("MultiMat_Roughness" + n), metal[z] = number("MultiMat_Metallic" + n);
				auto c = named_vector(mp, ("MultiMat_Albedo" + n).c_str());
				auto k = defaults.find("MultiMat_Albedo" + n);
				for (int i = 0; i < 3; ++i) colors[z][i] = c ? (*c)[i] : k != defaults.end() && k->second.size() >= 3 ? k->second[i] : 1.f;
			}
			zone_rough = zone_values(d.color, rough), zone_metal = zone_values(d.color, metal);
			d.color = zone_colors(d.color, colors);
		}
	}
	// A9l: a surface with no colour texture at all has its "color" (the mage halls' lamp glasses).
	// A body's shader (actor_...) that has one lays it over the picture: Andariel's hair, a white picture and a dark red
	// (HYPOTHESIS; of 7,564 bodies' materials only hers have both). Its slow pulse in the record is not drawn.
	if (!d.effect && ((mp.texture(SLOT_COLOR) <= 0 && mp.texture(SLOT_LAYER1_COLOR) <= 0) || d.shader.rfind("actor_", 0) == 0))
		if (auto c = named_vector(mp, "color"))
			for (int k = 0; k < 3; ++k) d.tint[k] = std::clamp(d.tint[k] * (*c)[k], 0.f, 1.f);
	// A9ad: a gem's or a liquid's colour stands in a value of its own; such a shader reads no picture of colour (an amethyst names
	// one in slot 1, its roughness). HYPOTHESIS: the second colour is what shows with the light behind it.
	// What the gem's gradient, its own light and the liquid's level do is not drawn.
	const bool stuff = std::any_of(mp.value_names.begin(), mp.value_names.end(), [](auto &kv) {
		return kv.second.rfind("Gem_", 0) == 0 || kv.second.rfind("Liquid ", 0) == 0;
	});
	if (!d.effect && (stuff || has(d.shader, "_gem") || has(d.shader, "LiquidFill"))) {
		const auto &defaults = map_defaults(st, defs, mp.shader);
		for (auto &names : {std::make_pair("Gem_Color", "Gem_Translucency_Color"), std::make_pair("Liquid Color", "Liquid Surface Color")})
			if (auto c = shader_color(mp, defaults, names.first)) {
				d.color = RgbaImage(), d.own_color = false, d.stuff = true;
				for (int k = 0; k < 3; ++k) d.tint[k] = std::clamp((*c)[k], 0.f, 1.f);
				if (auto b = shader_color(mp, defaults, names.second)) d.behind = *b;
				auto number = [&](const char *name, float other) {
					auto k = defaults.find(name);
					return named_scalar(mp, name, k != defaults.end() && k->second.size() == 1 ? k->second[0] : other);
				};
				d.rough_scale = std::clamp(number("Gem_Roughness_Mult", 1), 0.f, 1.f);
				d.even_rough = number("Gem_Use_Roughness_Texture", 1) == 0;
			}
	}
	// A9g: layered world materials ("..._layered_..." shaders) have no colour of their own: slot 11
	// is layer 1's tileable colour, repeated `layered_tiling_1` times over the UVs (our reading;
	// layer 2, the mask in slot 108 and the edge and cavity colours are laid over it by the player). A few name slot 1 too
	// (Skov_Peat_Bog_Overhang_Flat_C_Drowned 2532527: the grass of its layer 2): it is not the stone.
	const bool layers = has(d.shader, "_global_layered_") || has(d.shader, "_gbuff_layered_");
	if ((d.color.rgba.empty() || layers) && !d.stuff && mp.texture(SLOT_LAYER1_COLOR) > 0)
		if (auto c = texture_rgba(st, defs, mp.texture(SLOT_LAYER1_COLOR))) {
			d.color = std::move(*c);
			float scale = 1;
			for (auto &kv : mp.value_names)
				if (kv.second == "layered_tiling_1" || kv.second == "Layer 1 - U Scale")
					if (auto s = mp.scalars.find(kv.first); s != mp.scalars.end() && s->second > 0) scale *= s->second;
			if (scale != 1) d.uv_scale = scale;
		}
	// A9ag (HYPOTHESIS): of those the colour is the first layer's that names one (slot 11, then 13); the lava that names no
	// picture of light (the flow's) shines by its colour.
	if (d.color.rgba.empty() && (is_deep(d.shader) || has(d.shader, "hollow_monster")))
		for (auto &t : mp.textures)
			if (t.slot == SLOT_LAYER2_COLOR && t.texture > 0)
				if (auto c = texture_rgba(st, defs, t.texture)) {
					d.color = std::move(*c);
					d.uv_scale = t.u_scale > 0 ? t.u_scale : 1;
					break;
				}
	// A9ah (HYPOTHESIS): falling water is such a surface too, of the colour its shader has for slot 11 (white).
	if (is_falling_water(d.shader) && d.shaped && d.color.rgba.empty())
		if (auto c = texture_rgba(st, defs, shader_picture(st, defs, mp.shader, SLOT_LAYER1_COLOR))) d.color = std::move(*c), d.effect = true;
	// A9n (HYPOTHESIS): an effect surface with a shape mask (slot 12) and no colour of its own.
	if (d.effect && d.shaped && !d.own_color && !d.color.rgba.empty()) {
		const int32_t slots[4] = {SLOT_SHAPE_MASK, SLOT_EFFECT_NOISE1, SLOT_EFFECT_NOISE1B, SLOT_EFFECT_NOISE2};
		std::optional<RgbaImage> image[4];
		const MaterialTexture *place[4] = {};
		for (int i = 0; i < 4; ++i) {
			if (i == 2 && image[1]) continue;  // slot 94 stands in for slot 97
			image[i] = texture_rgba(st, defs, mp.texture(slots[i]));
			for (auto &t : mp.textures)
				if (t.slot == slots[i] && t.texture > 0 && !place[i]) place[i] = &t;
		}
		// What the material leaves out is its shader's default; `other` when the shader has none.
		const auto &defaults = map_defaults(st, defs, mp.shader);
		auto value = [&](const char *name, float other) {
			auto k = defaults.find(name);
			return named_scalar(mp, name, k != defaults.end() && k->second.size() == 1 ? k->second[0] : other);
		};
		EffectPaint e;
		e.color = &d.color;
		if (image[0]) e.mask = &*image[0];
		if (place[0]) e.mask_u = place[0]->u_scale, e.mask_v = place[0]->v_scale;
		const char *white[2] = {"Noise 1 - Alpha lerp to white", "Noise 2 - Alpha lerp to white"};
		for (int k = 0; k < 2; ++k) {
			int i = k ? 3 : image[1] ? 1 : 2;
			if (image[i] && place[i]) e.noise[k] = {&*image[i], place[i]->u_scale, place[i]->v_scale, value(white[k], 0)};
		}
		e.along = value("zSwitch Actor Color Method", 0) == 2;
		e.row = value("Color Gradient V", 0);
		e.alpha = value(is_falling_water(d.shader) ? "Alpha Brightness" : "Alpha Brightness Global", 1);
		e.gain = value("Alpha Noise Multiplier", 1) * value("Alpha Shape-Noise Multiplier", 1);
		e.intensity = value("Color Intensity", 1);
		if (auto p = effect_picture(e); !p.rgba.empty()) d.color = std::move(p), d.painted = d.by_vertex = true, d.uv_scale = 1, d.alpha = AlphaMode::Blend;
	}
	// 10 M11 (HYPOTHESIS): a hero's skin colour choice (see SkinTint).
	if (hero_skin_tint.on && is_hero_skin_shader(d.shader)) apply_skin_tint(st, defs, mp, d.color, hero_skin_tint);
	if (person_skin_tint.on && is_person_skin_shader(d.shader)) apply_skin_tint(st, defs, mp, d.color, person_skin_tint);
	if (has(d.shader, "hero_eye")) bake_eye(st, defs, mp, d.color);
	if (chosen_dye.id > 0 && !d.color.rgba.empty() && mp.texture(SLOT_DYE_MASK) > 0 && mp.texture(SLOT_DYE_RAMP) > 0)
		bake_dye(st, defs, mp, d.color);
	if (is_hero_skin_shader(d.shader) && !d.color.rgba.empty()) {
		if (has(d.name, "_hed")) {
			if (hero_looks.makeup > 0) bake_makeup(st, defs, d.color);
			bake_marking(st, defs, hero_looks.mark_face, d.color);
		} else if (has(d.name, "_bod")) {
			bake_marking(st, defs, hero_looks.mark_body, d.color);
		}
	}
	// A9b: hair. The colour texture is grey strands, slot 96 a root-to-tip gradient; the albedo is
	// the grey times the gradient's colour: root, mid and tip values (our reading).
	const auto *root = mp.vector(MV_HAIR_ROOT), *mid = mp.vector(MV_HAIR_MID), *tip = mp.vector(MV_HAIR_TIP);
	// 10 M12: a hero's hair with grey strands but no root or tip values of its own (the druids'
	// hero_hair, e.g. druF_H01's 1449031) takes the chosen hair colour (hero_hair_color) instead;
	// without it the strands stayed white.
	std::array<float, 4> chosen[3];
	// A townsperson's (npc_hair): "Hair Color Source" 1 takes the person's own colour (60 of the 66 such materials have no root or
	// tip values), 0 and 2 the material's. HYPOTHESIS: so read from who has which.
	const bool persons = person_hair.on && ((has(d.shader, "npc_hair") && named_scalar(mp, "Hair Color Source", 0) == 1) || (has(d.shader, "hero_hair") && !root && !tip));
	if (!d.color.rgba.empty() && (persons || (has(d.shader, "hero_hair") && !root && !tip))) {
		const auto &hair = persons ? person_hair.color : hero_hair_color;
		auto lin = [](uint8_t b) {
			float v = b / 255.f;
			return v <= 0.04045f ? v / 12.92f : std::pow((v + 0.055f) / 1.055f, 2.4f);
		};
		for (int i = 0; i < 3; ++i) chosen[i] = {lin(hair[i][0]), lin(hair[i][1]), lin(hair[i][2]), 1.f};
		root = &chosen[0], mid = &chosen[1], tip = &chosen[2];
	}
	if (!d.color.rgba.empty() && root && tip) {
		auto grad = texture_rgba(st, defs, mp.texture(SLOT_HAIR_GRADIENT));
		auto to_srgb = [](float v) {
			v = std::clamp(v, 0.f, 1.f);
			return v <= 0.0031308f ? v * 12.92f : 1.055f * std::pow(v, 1 / 2.4f) - 0.055f;
		};
		for (uint32_t y = 0; y < d.color.height; ++y)
			for (uint32_t x = 0; x < d.color.width; ++x) {
				float t = grad ? sample(*grad, x, y, d.color.width, d.color.height, 0) / 255.f : 0.5f;
				float c[3];
				for (int k = 0; k < 3; ++k) {
					float lo = (*root)[k], hi = (*tip)[k], md = mid ? (*mid)[k] : (lo + hi) * 0.5f;
					c[k] = t < 0.5f ? lo + (md - lo) * t * 2 : md + (hi - md) * (t - 0.5f) * 2;
				}
				uint8_t *p = &d.color.rgba[(size_t(y) * d.color.width + x) * 4];
				// The grey is treated as linear brightness, doubled so mid-grey keeps the colour.
				float g = std::min(p[0] / 255.f * 2.f, 1.5f);
				for (int k = 0; k < 3; ++k) p[k] = uint8_t(std::lround(to_srgb(c[k] * g) * 255));
			}
	}
	// 10 M10: a hero's hair has no colour of its own: slot 96 is the root-to-tip gradient, slot 19
	// the strands' alpha (red channel). The colour is the chosen hair colour along the gradient.
	if (d.color.rgba.empty() && has(d.shader, "hair") && !root && !tip) {
		auto grad = texture_rgba(st, defs, mp.texture(SLOT_HAIR_GRADIENT)), alpha = texture_rgba(st, defs, mp.texture(SLOT_HAIR_ALPHA));
		// At the larger of the two sizes: the gradient is often 256 wide and the strands' alpha 1024,
		// and the strands taken at the gradient's size broke into specks (barM_H11's dreadlocks).
		const RgbaImage *ref = grad ? &*grad : alpha ? &*alpha : nullptr;
		if (grad && alpha && size_t(alpha->width) * alpha->height > size_t(grad->width) * grad->height) ref = &*alpha;
		if (ref) {
			auto &hc = person_hair.on ? person_hair.color : hero_hair_color;
			d.color.width = ref->width, d.color.height = ref->height;
			d.color.rgba.assign(size_t(ref->width) * ref->height * 4, 255);
			for (uint32_t y = 0; y < ref->height; ++y)
				for (uint32_t x = 0; x < ref->width; ++x) {
					float t = grad ? sample(*grad, x, y, ref->width, ref->height, 0) / 255.f : 0.5f;
					uint8_t *p = &d.color.rgba[(size_t(y) * ref->width + x) * 4];
					for (int k = 0; k < 3; ++k) {
						float c = t < 0.5f ? hc[0][k] + (hc[1][k] - hc[0][k]) * t * 2 : hc[1][k] + (hc[2][k] - hc[1][k]) * (t - 0.5f) * 2;
						p[k] = uint8_t(std::lround(std::clamp(c, 0.f, 255.f)));
					}
					p[3] = alpha ? sample(*alpha, x, y, ref->width, ref->height, 0) : 255;
				}
		}
	}
	// A9p: a sheet laid on the ground (a road, a snow drift) shows as much as its mask in slot 19 says.
	if (lies_softly(d.shader) && !d.color.rgba.empty())
		if (auto mask = texture_rgba(st, defs, mp.texture(SLOT_HAIR_ALPHA))) {
			soft_sheet(d, *mask);
			d.soft_near = soft_distance(named_scalar(mp, "Env Soft Alpha Distance", 0), named_scalar(mp, "Env Soft Alpha Power", 1));
		}
	if (!pbr) return d;
	int32_t normal = mp.texture(SLOT_NORMAL);
	if (normal <= 0 && is_lava(d.shader)) normal = mp.texture(SLOT_LAYER1_NORMAL) > 0 ? mp.texture(SLOT_LAYER1_NORMAL) : mp.texture(SLOT_LAYER2_NORMAL);
	if (normal <= 0 && is_seed(d.shader)) normal = shader_picture(st, defs, mp.shader, SLOT_LAYER1_NORMAL);   // A9ah
	if (auto n = texture_rgba(st, defs, normal)) {
		// A9c: BC5 holds X and Y; Z = sqrt(1 - X^2 - Y^2). Green is not flipped (A2b).
		for (size_t i = 0; i + 3 < n->rgba.size(); i += 4) {
			float x = n->rgba[i] / 127.5f - 1, y = n->rgba[i + 1] / 127.5f - 1;
			float z = std::sqrt(std::max(0.f, 1 - x * x - y * y));
			n->rgba[i + 2] = uint8_t(std::lround((z * 0.5f + 0.5f) * 255)), n->rgba[i + 3] = 255;
		}
		// BC5's own blocks stand for the normal with its Z rebuilt: the engine rebuilds Z from X and
		// Y of a normal map itself. Blocks of another format do not (their third channel is drawn).
		if (n->block_kind == 5) n->rgba_sum = pixel_sum(n->rgba);
		else n->blocks.clear(), n->block_kind = 0;
		d.normal = std::move(*n);
	}
	auto ao = texture_rgba(st, defs, mp.texture(SLOT_AO)), rough = texture_rgba(st, defs, mp.texture(SLOT_ROUGHNESS)),
		 metal = texture_rgba(st, defs, mp.texture(SLOT_METALNESS));
	if (d.even_rough) {   // A9ad: the shader is told not to read the picture: its number alone
		rough.reset();
		d.rough_even = d.rough_scale;
	}
	if (!rough) rough = std::move(zone_rough);
	if (!metal) metal = std::move(zone_metal);
	// Each map alone as the file has it: nothing is lost, and a map that is even is a number. Packed only when one of
	// them has no blocks of its own (a mask of zones gives its roughness, A9o; another format).
	auto alone = [](const std::optional<RgbaImage> &m) { return !m || is_even(*m) || (m->block_kind == 4 && blocks_stand(*m)); };
	if ((rough || metal || ao) && alone(rough) && alone(metal) && alone(ao)) {
		d.apart = true;
		if (rough) is_even(*rough) ? void(d.rough_even = rough->rgba[0] / 255.f) : void(d.rough = std::move(*rough));
		if (metal) is_even(*metal) ? void(d.metal_even = metal->rgba[0] / 255.f) : void(d.metal = std::move(*metal));
		if (ao && !(is_even(*ao) && ao->rgba[0] == 255)) d.ao = std::move(*ao);
	} else if (rough || metal || ao) {
		const RgbaImage *ref = rough ? &*rough : metal ? &*metal : &*ao;
		d.orm.width = ref->width, d.orm.height = ref->height, d.orm.rgba.assign(size_t(ref->width) * ref->height * 4, 255);
		for (uint32_t y = 0; y < ref->height; ++y)
			for (uint32_t x = 0; x < ref->width; ++x) {
				uint8_t *p = &d.orm.rgba[(size_t(y) * ref->width + x) * 4];
				p[0] = ao ? sample(*ao, x, y, ref->width, ref->height, 0) : 255;
				p[1] = rough ? sample(*rough, x, y, ref->width, ref->height, 0) : 204;
				p[2] = metal ? sample(*metal, x, y, ref->width, ref->height, 0) : 0;
			}
	}
	// A painted effect (A9n) keeps slot 86 out: there it is one more noise, not a picture of light. So does a body's shader
	// that lays a "color" over its picture (above) and says nothing of glow: Andariel's hair has "andariel_boss_ink_Noise"
	// there, and shone white.
	const int32_t light = is_seed(d.shader) ? shader_picture(st, defs, mp.shader, SLOT_LAYER1_LIGHT) : mp.texture(SLOT_EMISSIVE) > 0 || !is_lava(d.shader) ? mp.texture(SLOT_EMISSIVE)
		: mp.texture(SLOT_LAYER1_LIGHT) > 0 ? mp.texture(SLOT_LAYER1_LIGHT) : mp.texture(SLOT_LAYER2_COLOR);   // A9ag
	const bool inked = d.shader.rfind("actor_", 0) == 0 && named_vector(mp, "color") &&
		std::none_of(mp.value_names.begin(), mp.value_names.end(), [](auto &kv) { return kv.second.find("missive") != std::string::npos; });
	if (auto e = d.painted || inked ? std::optional<RgbaImage>() : texture_rgba(st, defs, light)) {
		bool any = false;
		for (size_t i = 0; i + 3 < e->rgba.size() && !any; i += 4) any = e->rgba[i] > 8 || e->rgba[i + 1] > 8 || e->rgba[i + 2] > 8;
		// A9i (HYPOTHESIS): a crystal material's grey slot 86 says where the crystal is, not what
		// light it gives: its values speak of the surroundings' reflection ("Env Emissive - Inner",
		// "Env Highlight ...") and of sparkles. Taken as light it drew flat white patches. The
		// crystal keeps its own colour, roughness and metalness; a coloured picture still glows.
		// A9k: a light whose record says 0 is none (the spider hosts' slot 86 is their skin's translucency).
		// A9ab: the light of a glass has the colour the glass lets through.
		const auto let = d.effect ? std::nullopt : color_let_through(mp, map_defaults(st, defs, mp.shader));
		const std::array<float, 3> *through = let ? &*let : nullptr;
		if (!d.effect) {
			auto f = emissive_factor(mp, through);
			if (light_goes_by_day(mp)) {   // A9w
				f = {0, 0, 0};
				for (int h = 0; h < 24; ++h) {
					auto at = emissive_factor(mp.at(h / 24.f), through);
					for (int k = 0; k < 3; ++k) d.by_day.push_back(at[k]), f[k] = std::max(f[k], at[k]);
				}
			}
			any = any && std::max({f[0], f[1], f[2]}) > 0;
			if (!any) d.by_day.clear();
		}
		if (any && !(is_crystal_material(mp) && is_grey(*e))) {
			d.emissive = std::move(*e);
			// The effects' shaders (vfx_) count their light in another measure: left as they were.
			if (!d.effect) {
				d.emissive_factor = d.by_day.empty() ? emissive_factor(mp, through) : std::array<float, 3>{d.by_day[0], d.by_day[1], d.by_day[2]};
				// A9w (HYPOTHESIS): a window's slot 108 says where its panes let the light through (the lead between them does not)
				if (is_glass(d.shader))
					if (auto c = texture_rgba(st, defs, mp.texture(SLOT_GLASS_MASK))) {
						// (the finer of the two gives the picture its size: slot 86 is a few pixels of white)
						if (c->width > d.emissive.width) std::swap(*c, d.emissive);
						color_emissive(d.emissive, *c, 1, 1);
					}
				if (has_emissive_source(mp))
					for (auto &t : mp.textures)
						if (t.slot == SLOT_LAYER1_COLOR && t.texture > 0) {
							if (auto c = texture_rgba(st, defs, t.texture)) color_emissive(d.emissive, *c, t.u_scale, t.v_scale);
							break;
						}
				// A9m: a grey light and its gradient, where the row is named or does not matter.
				if (is_gradient_light(d.shader) && !has_emissive_source(mp) && is_grey(d.emissive))
					if (auto c = texture_rgba(st, defs, mp.texture(SLOT_EMISSIVE_GRADIENT))) {
						float row = named_scalar(mp, "Color Gradient V", -1);
						if (row >= 0 || rows_alike(*c)) gradient_emissive(d.emissive, *c, std::max(row, 0.f));
					}
			}
		}
	}
	if (d.over.material > 0) lay_over(st, defs, still, d);
	return d;
}

std::optional<RgbaImage> material_color(SnoStore &st, const TypeDefs &defs, int32_t material) {
	auto d = draw_material(st, defs, material, false);
	if (d.color.rgba.empty()) return std::nullopt;
	return d.color;
}

// A hero's skin: hero_opaque_skin, or hero_opaque_alphatest_skin (the druids' bodies and heads).
bool is_hero_skin_shader(const std::string &shader) {
	return shader.find("hero_opaque_skin") != std::string::npos || shader.find("hero_opaque_alphatest_skin") != std::string::npos;
}

bool is_shadow_proxy(const DrawMaterial &m) { return m.shader.rfind("shadowProxy", 0) == 0; }

bool is_mark_or_ground(const DrawMaterial &m) {
	return m.bare && (has(m.shader, "highlight_only") || has(m.shader, "_global_vtex_"));
}

bool is_veil(const DrawMaterial &m) {
	return !m.own_color && (has(m.shader, "_Keyhole") || m.shader.rfind("Obscurer", 0) == 0);
}

bool is_invisible(const DrawMaterial &m) {
	const std::string suf = "_Invisible";
	return m.never_drawn || m.paints_nothing || (m.name.size() >= suf.size() && m.name.compare(m.name.size() - suf.size(), suf.size(), suf) == 0) ||
		   is_mark_or_ground(m) || is_veil(m);
}

bool has_mark_or_ground(SnoStore &st, const TypeDefs &defs, const Appearance &a) {
	std::set<int32_t> asked;
	for (auto &part : a.materials)
		for (auto &l : part.looks) {
			if (l.material <= 0 || !asked.insert(l.material).second) continue;
			try {
				auto rec = st.record(l.material);
				if (!rec) continue;
				RecordReader rr(defs);
				rr.sno_name = [&](int32_t id) {
					auto e = st.toc().by_id(id);
					return e ? e->name : std::string();
				};
				auto mp = material_params(rr.read_record(*rec, st.record_format_hash(l.material)));
				DrawMaterial d;
				d.shader = mp.shader_name;
				d.bare = std::none_of(mp.textures.begin(), mp.textures.end(), [](const MaterialTexture &t) { return t.texture > 0; });
				if (is_mark_or_ground(d)) return true;
			} catch (const std::exception &) {
				// (not stored here or unreadable: nothing is made of it)
			}
		}
	return false;
}

bool has_named_glow(SnoStore &st, const TypeDefs &defs, int32_t id) {
	Bytes payload;
	Appearance a = load_appearance(st, defs, id, payload);
	std::set<int32_t> seen;
	for (auto &part : a.materials)
		for (auto &l : part.looks) {
			if (l.material <= 0 || !seen.insert(l.material).second) continue;
			try {
				if (auto rec = st.record(l.material)) {
					RecordReader rr(defs);
					rr.sno_name = [&](int32_t n) {
						auto e = st.toc().by_id(n);
						return e ? e->name : std::string();
					};
					auto mp = material_params(rr.read_record(*rec, st.record_format_hash(l.material)));
					if (mp.texture(SLOT_EMISSIVE) > 0 && named_scalar(mp, "Env Emissive Multiplier", 1) != 1) return true;
				}
			} catch (const std::exception &) {
				// (not stored here or unreadable: nothing is made of it)
			}
		}
	return false;
}

bool has_day_glow(SnoStore &st, const TypeDefs &defs, int32_t id) {
	Bytes payload;
	Appearance a = load_appearance(st, defs, id, payload);
	std::set<int32_t> seen;
	for (auto &part : a.materials)
		for (auto &l : part.looks) {
			if (l.material <= 0 || !seen.insert(l.material).second) continue;
			try {
				if (auto rec = st.record(l.material)) {
					RecordReader rr(defs);
					rr.sno_name = [&](int32_t n) {
						auto e = st.toc().by_id(n);
						return e ? e->name : std::string();
					};
					auto mp = material_params(rr.read_record(*rec, st.record_format_hash(l.material)));
					if (mp.texture(SLOT_EMISSIVE) > 0 && (light_goes_by_day(mp) || (is_glass(mp.shader_name) && mp.texture(SLOT_GLASS_MASK) > 0))) return true;
				}
			} catch (const std::exception &) {
				// (not stored here or unreadable: nothing is made of it)
			}
		}
	return false;
}

bool has_shader_look(SnoStore &st, const TypeDefs &defs, int32_t id) {
	Bytes payload;
	Appearance a = load_appearance(st, defs, id, payload);
	std::set<int32_t> seen;
	for (auto &part : a.materials)
		for (auto &l : part.looks) {
			if (l.over > 0 && l.visible()) return true;   // A7d
			if (l.material <= 0 || !seen.insert(l.material).second) continue;
			try {
				if (auto rec = st.record(l.material)) {
					RecordReader rr(defs);
					rr.sno_name = [&](int32_t n) {
						auto e = st.toc().by_id(n);
						return e ? e->name : std::string();
					};
					auto mp = material_params(rr.read_record(*rec, st.record_format_hash(l.material)));
					if (mp.flags & 8) continue;   // (never drawn, then as now)
					if (paints_by_shader(mp.shader_name) || (has(mp.shader_name, "hollow_monster") && mp.texture(SLOT_COLOR) <= 0)) return true;   // A9ah
					DrawMaterial d;
					d.shader = mp.shader_name, d.own_color = mp.texture(SLOT_COLOR) > 0;
					if (is_deep(mp.shader_name) || mp.shader <= 0) return true;
					if (is_veil(d) || paints_nothing(st, defs, mp.shader)) return true;
					const auto &defaults = map_defaults(st, defs, mp.shader);
					if (defaults.count("Gem_Color") || defaults.count("Liquid Color")) return true;
					if (mp.texture(SLOT_EMISSIVE) > 0)
						if (auto c = color_let_through(mp, defaults); c && *c != std::array<float, 3>{1, 1, 1}) return true;
				}
			} catch (const std::exception &) {
				// (not stored here or unreadable: nothing is made of it)
			}
		}
	return false;
}

bool has_faded_surface(SnoStore &st, const TypeDefs &defs, int32_t id) {
	Bytes payload;
	Appearance a = load_appearance(st, defs, id, payload);
	std::vector<bool> blended(a.materials.size(), false);   // by what a part's material may be, in any look
	std::map<int32_t, bool> known;
	bool any = false;
	for (size_t part = 0; part < a.materials.size(); ++part)
		for (auto &l : a.materials[part].looks) {
			if (l.material <= 0) continue;
			auto k = known.find(l.material);
			if (k == known.end()) {
				bool b = false;
				try {
					if (auto rec = st.record(l.material)) {
						RecordReader rr(defs);
						rr.sno_name = [&](int32_t n) {
							auto e = st.toc().by_id(n);
							return e ? e->name : std::string();
						};
						auto mp = material_params(rr.read_record(*rec, st.record_format_hash(l.material)));
						if (shown_of(mp) >= 0) return true;
						DrawMaterial d;
						shader_draw_mode(mp.shader_name, d);
						b = d.alpha == AlphaMode::Blend || mp.texture(SLOT_SHAPE_MASK) > 0;
					}
				} catch (const std::exception &) {
					// (not stored here or unreadable: nothing is made of it)
				}
				k = known.emplace(l.material, b).first;
			}
			if (k->second) blended[part] = true, any = true;
		}
	if (!any) return false;
	for (size_t lod = 0; lod < a.lod_count(); ++lod)
		for (auto &m : build_meshes(a, payload, lod, 0, nullptr)) {
			auto &subs = a.chunks[size_t(m.chunk)].lods[std::min(lod, a.chunks[size_t(m.chunk)].lods.size() - 1)].sub_objects;
			int32_t part = size_t(m.sub_object) < subs.size() ? subs[size_t(m.sub_object)].material : -1;
			if (part >= 0 && size_t(part) < blended.size() && blended[size_t(part)] && fades_by_vertex(m)) return true;
		}
	return false;
}

bool is_shadow_blocker(const std::string &n) { return n.rfind("ShadowBlocker", 0) == 0 || n.rfind("Ambient_Light_Blocker", 0) == 0; }

bool is_effect_overlay(const DrawMaterial &m) {
	if ((!m.effect && m.shader.rfind("vfx_", 0) != 0) || m.own_color) return false;
	// HYPOTHESIS: a surface drawn opaque ("gbuffer") is a part of the thing, such as a blade; one
	// blended over the picture is a shell, unless its mask and gradient are drawn (A9n).
	if (m.color.rgba.empty()) return true;
	return !m.painted && (m.shaped || !has(m.shader, "gbuff"));
}

// A druid's base model also holds its animal forms (werebear, werewolf), drawn by druid_wereform_*
// shaders, and death shells over the body (druid_*_deathMesh_*), which overlap the skin. The game
// shows them only when the druid shapeshifts or dies, which we do not do yet.
bool is_shape_form(const DrawMaterial &m) {
	return m.shader.find("_wereform_") != std::string::npos || m.shader.find("_deathMesh_") != std::string::npos;
}

bool is_empty_shell(const DrawMaterial &m) {
	const std::string pre = "hero_", suf = "_hollow";
	return m.bare && m.shader.rfind(pre, 0) == 0 && m.shader.size() > suf.size() &&
		   m.shader.compare(m.shader.size() - suf.size(), suf.size(), suf) == 0;
}

Bytes appearance_glb(SnoStore &st, const TypeDefs &defs, int32_t id, size_t lod, size_t look, MeshStats *stats, bool pbr,
					 const std::vector<int32_t> &animations, uint32_t form) {
	Bytes payload;
	Appearance a = load_appearance(st, defs, id, payload);
	auto meshes = build_meshes(a, payload, lod, look, stats);
	if (form)      // A7f
		for (auto &m : meshes) {
			auto &lods = a.chunks[size_t(m.chunk)].lods;
			auto &subs = lods[std::min(lod, lods.size() - 1)].sub_objects;
			int32_t part = size_t(m.sub_object) < subs.size() ? subs[size_t(m.sub_object)].material : -1;
			uint32_t flags = 0;
			if (part >= 0 && size_t(part) < a.materials.size() && look_place(look) < a.materials[size_t(part)].looks.size())
				flags = a.materials[size_t(part)].looks[look_place(look)].flags;
			if (!(flags & form) || (flags & PART_OF_DEATH)) m.visible = false;
		}
	std::map<int32_t, DrawMaterial> draw;
	// A7d: a pair, a material and the one laid over it, gets a number of its own past those of the game.
	std::map<std::pair<int32_t, int32_t>, int32_t> pairs;
	for (auto &m : meshes)
		if (m.material > 0 && m.over > 0) {
			auto at = pairs.emplace(std::make_pair(m.material, m.over), 0x40000000 + int32_t(pairs.size()));
			if (at.second) draw[at.first->second] = draw_material(st, defs, m.material, pbr, m.over);
			m.material = at.first->second;
		}
	for (auto &m : meshes)
		if (m.material > 0 && !draw.count(m.material)) draw[m.material] = draw_material(st, defs, m.material, pbr);
	vat_pieces(st, defs, a, payload, lod, look, meshes, [&](int32_t m) {
		auto d = draw.find(m);
		return d == draw.end() ? std::string() : d->second.shader;
	});
	vat_shapes(st, defs, a, payload, lod, look, meshes, [&](int32_t m) {
		auto d = draw.find(m);
		return d == draw.end() ? std::string() : d->second.shader;
	});
	// A9e: overlays are left out only next to a real model; a model that is all effect stays.
	auto own = st.toc().by_id(id);
	bool blocker = own && is_shadow_blocker(own->name);
	for (auto &m : meshes)
		if (m.visible && (blocker || (m.material > 0 && (is_shadow_proxy(draw[m.material]) || is_invisible(draw[m.material]) ||
																		   (!form && is_shape_form(draw[m.material])) || is_empty_shell(draw[m.material]))))) {
			m.visible = false;
			if (stats) ++stats->effects;
		}
	bool solid = false;
	// An opaque vfx_ part does not make a real model of an effect: a portal keeps its other parts.
	auto ordinary = [](const DrawMaterial &d) { return (!d.effect && d.shader.rfind("vfx_", 0) != 0) || d.own_color; };
	for (auto &m : meshes) solid |= m.visible && (m.material <= 0 || ordinary(draw[m.material]));
	if (solid)
		for (auto &m : meshes)
			if (m.visible && m.material > 0 && is_effect_overlay(draw[m.material])) {
				m.visible = false;
				if (stats) ++stats->effects;
			}
	std::vector<Clip> clips;
	for (int32_t an : animations) {
		try {
			clips.push_back(make_clip(load_animation(st, defs, an), 0, a));
		} catch (const std::exception &) {
			// not stored here or unreadable: left out
		}
	}
	return export_glb(a, meshes, draw, clips, look);
}

}  // namespace sw::game
