// Animations (SNO group 6, AnimationDefinition; docs/08_animations.md): permutations, their
// compressed per-bone curves, sampling, and binding to an appearance's skeleton. By analogy with
// arpg-engine's d3/anim.
#pragma once

#include <array>
#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include "../bytes.h"
#include "../json.h"
#include "appearance.h"

namespace sw::game {

const int32_t ANIMATION_GROUP = 6;

// N2. One decoded curve: key frames (ascending) and values. Rotations are unit quaternions
// (x, y, z, w); translations and scales are (x, y, z, 0).
struct AnimCurve {
	std::vector<uint32_t> frames;
	std::vector<std::array<float, 4>> values;
	bool empty() const { return frames.empty(); }
};

// N2. Decoding of one `ptKeysComp` blob; `keyframes` sets the frame index width. Throws
// FormatError when the blob is too short or a value width is unknown.
AnimCurve decode_rotation_curve(const uint8_t *data, size_t size, int32_t keyframes);
AnimCurve decode_vector_curve(const uint8_t *data, size_t size, int32_t keyframes, bool translation);

struct BonePose {
	std::array<float, 4> q{0, 0, 0, 1};
	std::array<float, 3> t{0, 0, 0}, s{1, 1, 1};
	bool has_rotation = false, has_translation = false, has_scale = false;
};

// M4: the root (whole-actor) movement of a permutation at one moment, in model space.
struct RootMotion {
	std::array<float, 3> offset{0, 0, 0};  // metres from the clip start
	float yaw = 0;                          // radians, counter-clockwise
	float scale = 1;                        // pflRootScale (rare)
};

struct Permutation {
	uint32_t id = 0, flags = 0;  // flag 0x40: rotations slerp (else nlerp)
	float fps = 30;
	int32_t keyframes = 0;       // nKeyframeCount; duration = (keyframes - 1) / fps
	uint32_t weight = 0;
	float blend = 0, blend_out = -1;   // 10 M8: dwBlendTime, flBlendOutOverrideTime: seconds; blend_out < 0: none
	std::array<float, 3> avg_velocity{0, 0, 0};
	std::vector<uint32_t> bone_hashes;  // bind against Bone::hash
	std::vector<AnimCurve> translation, rotation, scale;  // by bone, beside bone_hashes
	bool has_scale = false;
	// 10 M4: root motion per keyframe, from the start of the clip, in model space (+X forward):
	// pwvNonlinearOffset (metres) and pflFacingYaw (radians, counter-clockwise). Empty when the
	// clip plays in place.
	std::vector<std::array<float, 3>> root_offset;
	std::vector<float> facing_yaw;
	std::vector<float> root_scale;   // M4: pflRootScale, one scalar per keyframe (rare)
	// The field of view of a camera rig's clip, one per keyframe: radians, the picture's height
	// (22.9, 32.2, 41.1 degrees: 50, 35, 27 mm lenses over a 16:9 frame of 36 mm). Stored unnamed
	// (unk_7c60205), beside ptDepthOfField.
	std::vector<float> fov;
	float duration() const { return keyframes > 1 && fps > 0 ? float(keyframes - 1) / fps : 0.f; }
	// Every bone's local pose at frame `frame` (fractional), N3.
	std::vector<BonePose> sample(float frame) const;
	// M4: root motion at a fractional frame (linear between keyframes; defaults when empty).
	RootMotion sample_root_motion(float frame) const;
};

struct Animation {
	int32_t id = -1;
	std::string name;
	int32_t appearance = -1;  // snoAppearance
	int32_t playback = 0;     // ePlaybackMode: 0 once, 2 loop
	std::vector<Permutation> permutations;

	// `r` is the record read with RecordReader::external set to the payload (`payload`).
	static Animation from_record(int32_t id, const std::string &name, const json::Value &r, const Bytes &payload);
};

// N4. Which skeleton bone each of a permutation's bones drives (-1: not in the skeleton).
std::vector<int32_t> bind_bones(const Permutation &p, const Appearance &a);

// Only the header fields: the appearance an animation is for, from a record read without its
// payload (cheap; for indexing group 6).
int32_t animation_appearance(const json::Value &r);

// A clip ready to play on an appearance: one permutation sampled at each keyframe, by skeleton
// bone. Bones the clip does not bind keep their bind pose (no track).
struct ClipTrack {
	int32_t bone = -1;              // skeleton index
	std::vector<float> rotation;    // 4 per key (x, y, z, w)
	std::vector<float> translation; // 3 per key
	std::vector<float> scale;       // 3 per key, or empty (no scale curves)
};
struct Clip {
	std::string name;
	float fps = 30;
	bool loop = false;
	float blend = 0, blend_out = -1;   // Permutation's
	std::vector<float> times;  // seconds, one per key
	std::vector<ClipTrack> tracks;
	std::array<float, 3> velocity{0, 0, 0};          // wvAvgVel
	std::vector<std::array<float, 3>> root_offset;   // M4, one per key or empty
	std::vector<float> facing_yaw;                   // M4, one per key or empty
	std::vector<float> root_scale;                   // M4, one per key or empty
	std::vector<float> fov;                          // a camera clip's, one per key or empty
	// M4: root motion at `time` seconds (linear between keys; defaults when empty).
	RootMotion sample_root_motion(float time) const;
};
Clip make_clip(const Animation &anim, size_t permutation, const Appearance &a);

class SnoStore;
class TypeDefs;
// Loads an animation with its payload (NotFoundError when not stored here).
Animation load_animation(SnoStore &store, const TypeDefs &defs, int32_t id);
// N5. Every animation of group 6 by the appearance it names: appearance SNO -> animation SNOs.
// Reads every record of group 6 without its payload (a few seconds); `progress` gets (done, total).
std::map<int32_t, std::vector<int32_t>> animation_index(SnoStore &store, const TypeDefs &defs,
														 const std::function<void(size_t, size_t)> &progress = {});

}  // namespace sw::game
