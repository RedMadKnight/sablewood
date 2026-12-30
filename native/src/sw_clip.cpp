#include "sw_clip.h"

#include <algorithm>
#include <cmath>
#include <utility>
#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

using namespace godot;

namespace {
// OURS: a key is left out where the line between the ones round it passes this near to it in each number (0.1 mm, a hundredth
// of a degree), and a line spans no more than LONGEST keys. Of 120 clips read an eighth of the keys' memory was left.
constexpr float NEAR = 1e-4f;
constexpr int64_t LONGEST = 32;

bool still(const float *r, int64_t keys, int width, float near) {
	for (int64_t i = width; i < keys * width; ++i)
		if (!(std::fabs(r[i] - r[i % width]) <= near)) return false;
	return true;
}

// The keys that are kept: the first and the last, and those between that no line passes by.
std::vector<int64_t> kept(const float *r, int64_t keys, int width) {
	std::vector<int64_t> out;
	if (keys <= 0) return out;
	out.push_back(0);
	if (still(r, keys, width, 0.0f)) return out;
	int64_t last = 0;
	while (last < keys - 1) {
		int64_t good = last + 1;
		for (int64_t to = last + 2; to < std::min(keys, last + LONGEST); ++to) {
			bool fine = true;
			for (int64_t m = last + 1; fine && m < to; ++m) {
				const float s = float(m - last) / float(to - last);
				for (int i = 0; i < width; ++i) {
					const float x = r[last * width + i], y = r[to * width + i];
					if (!(std::fabs(x + (y - x) * s - r[m * width + i]) <= NEAR)) {
						fine = false;
						break;
					}
				}
			}
			if (!fine) break;
			good = to;
		}
		out.push_back(last = good);
	}
	return out;
}

// The keys of a track as the engine's resource files hold them: time, transition, then the value's `width` numbers.
void lay(const Ref<Animation> &anim, int track, const PackedFloat32Array &values, int64_t keys, int width, double fps, const PackedFloat32Array *times = nullptr) {
	const float *r = values.ptr();
	std::vector<int64_t> which;
	if (times)
		for (int64_t k = 0; k < keys; ++k) which.push_back(k);
	else
		which = kept(r, keys, width);
	PackedFloat32Array out;
	out.resize(int64_t(which.size()) * (2 + width));
	float *w = out.ptrw();
	for (const int64_t k : which) {
		*w++ = times ? times->ptr()[k] : float(double(k) / fps);
		*w++ = 1.0f;
		for (int i = 0; i < width; ++i) *w++ = r[k * width + i];
	}
	anim->set("tracks/" + String::num_int64(track) + "/keys", out);
}
}  // namespace

Array SwClip::animation(const Dictionary &clip, const NodePath &skeleton, const Dictionary &bones, const Dictionary &shapes) {
	const double fps = clip["fps"];
	const int64_t keys = clip["keys"];
	Ref<Animation> anim;
	anim.instantiate();
	anim->set("length", std::max(double(clip["length"]), 1.0 / fps));   // (set_length takes a float)
	anim->set_loop_mode(bool(clip["loop"]) ? Animation::LOOP_LINEAR : Animation::LOOP_NONE);
	const String under = String(skeleton) + ":";
	int64_t bound = 0;
	const Array tracks = clip["tracks"];
	for (int64_t i = 0; i < tracks.size(); ++i) {
		const Dictionary t = tracks[i];
		if (t.has("shape")) {
			const String name = t["shape"];
			const Array paths = shapes.get(name, Array());
			const PackedFloat32Array times = t["times"], weights = t["weights"];
			for (int64_t p = 0; p < paths.size(); ++p) {
				const int b = anim->add_track(Animation::TYPE_BLEND_SHAPE);
				anim->track_set_path(b, NodePath(String(paths[p]) + ":" + name));
				lay(anim, b, weights, std::min(times.size(), weights.size()), 1, fps, &times);
				++bound;
			}
			continue;
		}
		const String bone = t["bone"];
		if (!bones.has(bone)) continue;
		++bound;
		const NodePath path(under + bone);
		const PackedFloat32Array rot = t["rotation"], pos = t["translation"], scl = t["scale"];
		const int r = anim->add_track(Animation::TYPE_ROTATION_3D);
		anim->track_set_path(r, path);
		const int p = anim->add_track(Animation::TYPE_POSITION_3D);
		anim->track_set_path(p, path);
		lay(anim, r, rot, std::min(keys, rot.size() / 4), 4, fps);
		lay(anim, p, pos, std::min(keys, pos.size() / 3), 3, fps);
		if (scl.size() == keys * 3 || (scl.size() == 3 && keys > 0)) {   // (3: still, compact)
			const int s = anim->add_track(Animation::TYPE_SCALE_3D);
			anim->track_set_path(s, path);
			lay(anim, s, scl, std::min(keys, scl.size() / 3), 3, fps);
		}
	}
	Array out;
	out.push_back(anim);
	out.push_back(bound);
	return out;
}

// The clip with the numbers of a bone that keeps its place (or turn, or size) all through said once.
Dictionary SwClip::compact(const Dictionary &clip) {
	const int64_t keys = clip.get("keys", 0);
	if (keys < 2 || !clip.has("tracks")) return clip;
	Dictionary out = clip.duplicate();
	const Array tracks = clip["tracks"];
	Array now;
	for (int64_t i = 0; i < tracks.size(); ++i) {
		Dictionary t = tracks[i];
		if (!t.has("shape")) {
			t = t.duplicate();
			const std::pair<const char *, int> parts[] = {{"rotation", 4}, {"translation", 3}, {"scale", 3}};
			for (const auto &[name, width] : parts) {
				const PackedFloat32Array v = t.get(name, PackedFloat32Array());
				if (v.size() == keys * width && still(v.ptr(), keys, width, 0.0f)) t[name] = v.slice(0, width);
			}
		}
		now.push_back(t);
	}
	out["tracks"] = now;
	return out;
}

void SwClip::_bind_methods() {
	ClassDB::bind_static_method("SwClip", D_METHOD("compact", "clip"), &SwClip::compact);
	ClassDB::bind_static_method("SwClip", D_METHOD("animation", "clip", "skeleton", "bones", "shapes"), &SwClip::animation);
}
