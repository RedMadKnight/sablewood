#include "animation.h"

#include "record.h"
#include "sno_store.h"
#include "types.h"

#include <cmath>
#include <cstring>
#include <map>

#include <algorithm>

namespace sw::game {

using json::Value;

namespace {

int64_t num(const Value &o, const char *k, int64_t def = 0) {
	auto v = o.find(k);
	return v ? v->as_int(def) : def;
}
float flt(const Value &o, const char *k, float def = 0) {
	auto v = o.find(k);
	return v && v->kind == Value::Kind::Number ? float(v->num) : def;
}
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

// The bytes of a `ptKeysComp`: inline as numbers when read from the payload, else a range.
Bytes blob_of(const Value *v, const Bytes &payload) {
	Bytes out;
	if (!v) return out;
	if (v->is_array()) {
		out.reserve(v->items.size());
		for (auto &b : v->items) out.push_back(uint8_t(b.as_int()));
	} else if (v->is_object()) {
		size_t off = size_t(num(*v, "external_offset")), size = size_t(num(*v, "external_size"));
		if (off + size > payload.size()) throw FormatError("animation curve past the payload");
		out.assign(payload.begin() + off, payload.begin() + off + size);
	}
	return out;
}

struct Reader {
	const uint8_t *d;
	size_t n;
	void need(size_t at, size_t w) const {
		if (at + w > n) throw FormatError("animation curve: blob too short");
	}
	uint32_t index(size_t at, uint32_t w) const {
		need(at, w);
		uint32_t v = 0;
		std::memcpy(&v, d + at, w);
		return v;
	}
	template <typename T>
	T get(size_t at) const {
		need(at, sizeof(T));
		T v;
		std::memcpy(&v, d + at, sizeof(T));
		return v;
	}
};

// N2: the width of a frame index.
uint32_t index_width(int32_t keyframes) { return keyframes < 256 ? 1 : keyframes < 65536 ? 2 : 4; }

}  // namespace

AnimCurve decode_rotation_curve(const uint8_t *data, size_t size, int32_t keyframes) {
	AnimCurve c;
	if (!size) return c;
	Reader r{data, size};
	uint32_t w = index_width(keyframes), n = r.index(0, w);
	for (uint32_t i = 0; i < n; ++i) c.frames.push_back(r.index(w + size_t(w) * i, w));
	size_t keys = (size_t(w) * (n + 1) + 1) & ~size_t(1);
	for (uint32_t i = 0; i < n; ++i) {
		std::array<float, 4> q;
		for (int k = 0; k < 4; ++k) q[k] = float(r.get<int16_t>(keys + 8 * size_t(i) + 2 * k)) / 32767.f;
		float l = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
		if (l > 0)
			for (auto &x : q) x /= l;
		c.values.push_back(q);
	}
	return c;
}

AnimCurve decode_vector_curve(const uint8_t *data, size_t size, int32_t keyframes, bool translation) {
	AnimCurve c;
	if (!size) return c;
	Reader r{data, size};
	uint32_t w = index_width(keyframes), n = r.index(0, w), elem = r.get<uint8_t>(w);
	if (elem != 1 && elem != 2 && elem != 4) throw FormatError("animation curve: value width " + std::to_string(elem));
	float base[3] = {0, 0, 0};
	size_t frames = 2 * size_t(w);
	if (translation && n > 1) {
		size_t at = (w + 4) & ~size_t(3);
		for (int k = 0; k < 3; ++k) base[k] = r.get<float>(at + 4 * k);
		frames = at + 12;
	}
	for (uint32_t i = 0; i < n; ++i) c.frames.push_back(r.index(frames + size_t(w) * i, w));
	size_t values = frames + size_t(w) * n;
	values = (values + elem - 1) / elem * elem;
	auto value = [&](size_t at) -> float {
		switch (elem) {
			case 1: return float(r.get<uint8_t>(at)) / 127.f - 1.f;
			case 2: return float(r.get<uint16_t>(at)) / 32767.f - 1.f;
			default: return r.get<float>(at);
		}
	};
	for (uint32_t i = 0; i < n; ++i) {
		size_t at = values + 3 * size_t(elem) * i;
		c.values.push_back({value(at) + base[0], value(at + elem) + base[1], value(at + 2 * elem) + base[2], 0});
	}
	return c;
}

namespace {

// The keys around `frame`: i0 <= i1, and the blend weight from i0 to i1.
void bracket(const AnimCurve &c, float frame, size_t &i0, size_t &i1, float &a) {
	size_t n = c.frames.size();
	i0 = i1 = 0, a = 0;
	if (n < 2) return;
	if (frame <= float(c.frames[0])) return;
	if (frame >= float(c.frames[n - 1])) {
		i0 = i1 = n - 1;
		return;
	}
	size_t j = 1;
	while (j < n - 1 && float(c.frames[j]) < frame) ++j;
	i0 = j - 1, i1 = j;
	float span = float(c.frames[i1]) - float(c.frames[i0]);
	a = span > 0 ? (frame - float(c.frames[i0])) / span : 0;
}

std::array<float, 4> quat_blend(std::array<float, 4> q0, std::array<float, 4> q1, float t, bool slerp) {
	float dot = q0[0] * q1[0] + q0[1] * q1[1] + q0[2] * q1[2] + q0[3] * q1[3];
	if (dot < 0) {
		for (auto &x : q1) x = -x;
		dot = -dot;
	}
	std::array<float, 4> r;
	if (slerp && dot < 0.95f) {
		float th = std::acos(std::min(dot, 1.f)), s = std::sin(th);
		float wa = std::sin((1 - t) * th) / s, wb = std::sin(t * th) / s;
		for (int k = 0; k < 4; ++k) r[k] = q0[k] * wa + q1[k] * wb;
	} else {
		for (int k = 0; k < 4; ++k) r[k] = q0[k] + (q1[k] - q0[k]) * t;
	}
	float l = std::sqrt(r[0] * r[0] + r[1] * r[1] + r[2] * r[2] + r[3] * r[3]);
	if (l < 1e-6f) return {0, 0, 0, 1};
	for (auto &x : r) x /= l;
	return r;
}

}  // namespace

std::vector<BonePose> Permutation::sample(float frame) const {
	std::vector<BonePose> out(bone_hashes.size());
	const bool slerp = flags & 0x40;
	for (size_t b = 0; b < out.size(); ++b) {
		BonePose &p = out[b];
		size_t i0, i1;
		float a;
		if (b < rotation.size() && !rotation[b].empty()) {
			bracket(rotation[b], frame, i0, i1, a);
			p.q = quat_blend(rotation[b].values[i0], rotation[b].values[i1], a, slerp), p.has_rotation = true;
		}
		if (b < translation.size() && !translation[b].empty()) {
			bracket(translation[b], frame, i0, i1, a);
			for (int k = 0; k < 3; ++k) p.t[k] = translation[b].values[i0][k] + (translation[b].values[i1][k] - translation[b].values[i0][k]) * a;
			p.has_translation = true;
		}
		if (b < scale.size() && !scale[b].empty()) {
			bracket(scale[b], frame, i0, i1, a);
			for (int k = 0; k < 3; ++k) {
				float v = scale[b].values[i0][k] + (scale[b].values[i1][k] - scale[b].values[i0][k]) * a;
				p.s[k] = std::min(std::max(v, 0.01f), 100.f);
			}
			p.has_scale = true;
		}
	}
	return out;
}

RootMotion Permutation::sample_root_motion(float frame) const {
	RootMotion m;
	auto sample1 = [&](const std::vector<float> &v, float def) -> float {
		if (v.empty()) return def;
		if (v.size() == 1) return v[0];
		float n = float(v.size() - 1);
		float f = std::min(std::max(frame, 0.f), n);
		size_t i0 = size_t(f), i1 = std::min(i0 + 1, v.size() - 1);
		float a = f - float(i0);
		return v[i0] + (v[i1] - v[i0]) * a;
	};
	auto sample3 = [&](const std::vector<std::array<float, 3>> &v, std::array<float, 3> def) -> std::array<float, 3> {
		if (v.empty()) return def;
		if (v.size() == 1) return v[0];
		float n = float(v.size() - 1);
		float f = std::min(std::max(frame, 0.f), n);
		size_t i0 = size_t(f), i1 = std::min(i0 + 1, v.size() - 1);
		float a = f - float(i0);
		std::array<float, 3> r;
		for (int k = 0; k < 3; ++k) r[k] = v[i0][k] + (v[i1][k] - v[i0][k]) * a;
		return r;
	};
	m.offset = sample3(root_offset, {0, 0, 0});
	m.yaw = sample1(facing_yaw, 0.f);
	m.scale = sample1(root_scale, 1.f);
	return m;
}

Animation Animation::from_record(int32_t id, const std::string &name, const Value &r, const Bytes &payload) {
	auto type = r.find("__type");
	if (!type || type->as_string() != "AnimationDefinition") throw FormatError("SNO " + std::to_string(id) + " is not an AnimationDefinition");
	Animation a;
	a.id = id, a.name = name;
	a.appearance = sno_of(r.find("snoAppearance"));
	a.playback = int32_t(num(r, "ePlaybackMode"));
	for (auto &pv : arr(r, "ptPermutations").items) {
		Permutation p;
		p.id = uint32_t(num(pv, "uID")), p.flags = uint32_t(num(pv, "dwFlags"));
		p.fps = flt(pv, "flFrameRate", 30.f), p.keyframes = int32_t(num(pv, "nKeyframeCount")), p.weight = uint32_t(num(pv, "dwWeight"));
		p.blend = flt(pv, "dwBlendTime", 0.f), p.blend_out = flt(pv, "flBlendOutOverrideTime", -1.f);
		auto &vel = arr(pv, "wvAvgVel");
		for (size_t k = 0; k < 3 && k < vel.items.size(); ++k) p.avg_velocity[k] = float(vel.items[k].num);
		auto &pd = arr(pv, "ptPayloadData");
		if (!pd.items.empty()) {
			const Value &d = pd.items[0];
			for (auto &b : arr(d, "ptBoneNames").items) p.bone_hashes.push_back(uint32_t(num(b, "szName")));
			auto curves = [&](const char *key, std::vector<AnimCurve> &out, int kind) {
				for (auto &c : arr(d, key).items) {
					Bytes blob = blob_of(c.find("ptKeysComp"), payload);
					out.push_back(kind == 0 ? decode_rotation_curve(blob.data(), blob.size(), p.keyframes)
											: decode_vector_curve(blob.data(), blob.size(), p.keyframes, kind == 1));
				}
			};
			// M4: root motion arrays (inline in the payload data)
			for (auto &o : arr(d, "pwvNonlinearOffset").items)
				if (o.is_array() && o.items.size() >= 3)
					p.root_offset.push_back({float(o.items[0].num), float(o.items[1].num), float(o.items[2].num)});
			for (auto &y : arr(d, "pflFacingYaw").items) p.facing_yaw.push_back(float(y.num));
			for (auto &s : arr(d, "pflRootScale").items) p.root_scale.push_back(float(s.num));
			for (auto &v : arr(d, "unk_7c60205").items) p.fov.push_back(float(v.num));
			curves("ptRotationCurves", p.rotation, 0);
			curves("ptTranslationCurves", p.translation, 1);
			curves("ptScaleCurves", p.scale, 2);
			p.has_scale = !p.scale.empty();
		}
		a.permutations.push_back(std::move(p));
	}
	return a;
}

std::vector<int32_t> bind_bones(const Permutation &p, const Appearance &a) {
	std::map<uint32_t, int32_t> by_hash;
	for (size_t i = 0; i < a.bones.size(); ++i) by_hash.emplace(a.bones[i].hash, int32_t(i));
	std::vector<int32_t> out;
	for (uint32_t h : p.bone_hashes) {
		auto it = by_hash.find(h);
		out.push_back(it == by_hash.end() ? -1 : it->second);
	}
	return out;
}

int32_t animation_appearance(const Value &r) { return sno_of(r.find("snoAppearance")); }

Clip make_clip(const Animation &anim, size_t permutation, const Appearance &a) {
	Clip c;
	c.name = anim.name;
	c.loop = anim.playback == 2;
	if (permutation >= anim.permutations.size()) return c;
	const Permutation &p = anim.permutations[permutation];
	c.fps = p.fps > 0 ? p.fps : 30;
	c.blend = p.blend, c.blend_out = p.blend_out;
	auto bind = bind_bones(p, a);
	int32_t frames = std::max(p.keyframes, 1);
	for (int32_t f = 0; f < frames; ++f) c.times.push_back(float(f) / c.fps);
	std::vector<std::vector<BonePose>> poses;
	for (int32_t f = 0; f < frames; ++f) poses.push_back(p.sample(float(f)));
	for (size_t b = 0; b < bind.size(); ++b) {
		if (bind[b] < 0) continue;
		ClipTrack t;
		t.bone = bind[b];
		for (auto &pose : poses) {
			const BonePose &bp = pose[b];
			t.rotation.insert(t.rotation.end(), bp.q.begin(), bp.q.end());
			t.translation.insert(t.translation.end(), bp.t.begin(), bp.t.end());
			if (p.has_scale) t.scale.insert(t.scale.end(), bp.s.begin(), bp.s.end());
		}
		c.tracks.push_back(std::move(t));
	}
	c.velocity = p.avg_velocity;
	if (p.root_offset.size() == c.times.size()) c.root_offset = p.root_offset;
	if (p.facing_yaw.size() == c.times.size()) c.facing_yaw = p.facing_yaw;
	if (p.root_scale.size() == c.times.size()) c.root_scale = p.root_scale;
	if (p.fov.size() == c.times.size()) c.fov = p.fov;
	return c;
}

RootMotion Clip::sample_root_motion(float time) const {
	RootMotion m;
	if (times.empty()) return m;
	auto bracket = [&](size_t count) -> std::pair<size_t, float> {
		if (count < 2) return {0, 0};
		if (time <= times[0]) return {0, 0};
		if (time >= times[count - 1]) return {count - 1, 0};
		size_t j = 1;
		while (j < count - 1 && times[j] < time) ++j;
		float a = (time - times[j - 1]) / std::max(times[j] - times[j - 1], 1e-6f);
		return {j - 1, a};
	};
	auto sample1 = [&](const std::vector<float> &v, float def) -> float {
		if (v.empty()) return def;
		if (v.size() == 1) return v[0];
		auto [i, a] = bracket(v.size());
		return v[i] + (v[std::min(i + 1, v.size() - 1)] - v[i]) * a;
	};
	auto sample3 = [&](const std::vector<std::array<float, 3>> &v, std::array<float, 3> def) -> std::array<float, 3> {
		if (v.empty()) return def;
		if (v.size() == 1) return v[0];
		auto [i, a] = bracket(v.size());
		size_t j = std::min(i + 1, v.size() - 1);
		std::array<float, 3> r;
		for (int k = 0; k < 3; ++k) r[k] = v[i][k] + (v[j][k] - v[i][k]) * a;
		return r;
	};
	m.offset = sample3(root_offset, {0, 0, 0});
	m.yaw = sample1(facing_yaw, 0.f);
	m.scale = sample1(root_scale, 1.f);
	return m;
}

Animation load_animation(SnoStore &st, const TypeDefs &defs, int32_t id) {
	auto rec = st.record(id);
	if (!rec) throw NotFoundError("no record for SNO " + std::to_string(id));
	auto pl = st.try_read(Part::Payload, id);
	if (!pl) throw NotFoundError("no payload for SNO " + std::to_string(id));
	RecordReader rr(defs);
	rr.external = &*pl;
	auto e = st.toc().by_id(id);
	return Animation::from_record(id, e ? e->name : std::string(), rr.read_record(*rec, st.record_format_hash(id)), *pl);
}

std::map<int32_t, std::vector<int32_t>> animation_index(SnoStore &st, const TypeDefs &defs, const std::function<void(size_t, size_t)> &progress) {
	std::vector<int32_t> ids;
	for (auto &e : st.toc().entries())
		if (e.group == ANIMATION_GROUP) ids.push_back(e.id);
	std::map<int32_t, std::vector<int32_t>> out;
	RecordReader rr(defs);
	for (size_t i = 0; i < ids.size(); ++i) {
		if (progress && i % 500 == 0) progress(i, ids.size());
		try {
			auto rec = st.record(ids[i]);
			if (!rec) continue;
			int32_t app = animation_appearance(rr.read_record(*rec, st.record_format_hash(ids[i])));
			if (app > 0) out[app].push_back(ids[i]);
		} catch (const std::exception &) {
			// encrypted or unreadable: left out
		}
	}
	if (progress) progress(ids.size(), ids.size());
	return out;
}

}  // namespace sw::game
