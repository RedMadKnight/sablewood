#include "sw_clip.h"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

using namespace godot;

namespace {
// The keys of a track as the engine's resource files hold them: time, transition, then the value's `width` numbers.
void lay(const Ref<Animation> &anim, int track, const PackedFloat32Array &values, int64_t keys, int width, double fps, const PackedFloat32Array *times = nullptr) {
	PackedFloat32Array out;
	out.resize(keys * (2 + width));
	float *w = out.ptrw();
	const float *r = values.ptr();
	for (int64_t k = 0; k < keys; ++k) {
		*w++ = times ? times->ptr()[k] : float(double(k) / fps);
		*w++ = 1.0f;
		for (int i = 0; i < width; ++i) *w++ = *r++;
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
		if (scl.size() == keys * 3) {
			const int s = anim->add_track(Animation::TYPE_SCALE_3D);
			anim->track_set_path(s, path);
			lay(anim, s, scl, keys, 3, fps);
		}
	}
	Array out;
	out.push_back(anim);
	out.push_back(bound);
	return out;
}

void SwClip::_bind_methods() {
	ClassDB::bind_static_method("SwClip", D_METHOD("animation", "clip", "skeleton", "bones", "shapes"), &SwClip::animation);
}
