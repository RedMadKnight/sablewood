// The per-bone work of a frame that a script did bone by bone: an add-on's skeleton taking the pose
// of the model's (viewer/pose_follower.gd) and the cloth's particles (viewer/cloth_modifier.gd, which
// says what the simulation is and keeps the same in script for a library without this class).
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <vector>

class SwPose : public godot::RefCounted {
	GDCLASS(SwPose, godot::RefCounted)

public:
	// pairs: source bone, target bone, ...: each target bone takes the source bone's local pose.
	void follow(godot::Skeleton3D *from, godot::Skeleton3D *to, const godot::PackedInt32Array &pairs) const;

	// The arrays of a mesh's surface in the pose of `bones` (by the number the surface has for a bone: its pose with its
	// bind), without bones of their own: the still ones of a crowd (viewer/crowds.gd).
	godot::Array skinned_arrays(const godot::Array &surface, const godot::Array &bones) const;

	// The bones (of the Skeleton3D, -1: none) the piece's particles and capsules name: four drivers
	// for each particle, a follower for each, one for each capsule.
	bool cloth_setup(const godot::Dictionary &cloth, const godot::PackedInt32Array &drivers, const godot::PackedInt32Array &followers,
			const godot::PackedInt32Array &capsule_bones);
	// A step of `dt` s. `extra`: more capsules, 7 numbers each (one end, the other, the radius; skeleton
	// space). `fresh`: the particles begin at their skinned places. Returns how many times one was pushed out.
	int cloth_step(godot::Skeleton3D *skeleton, double dt, const godot::Vector3 &gravity, double drag, int iterations, double stiffness,
			double tracking, const godot::PackedFloat32Array &extra, bool fresh);
	// By the record's own terms (docs/07 A10d, cloth_modifier.gd terms()) from now on; an empty one: as without.
	bool cloth_tune(const godot::Dictionary &terms, const godot::PackedInt32Array &plane_bones);
	// The air about it in the next steps: how it moves (m/s, skeleton space) and how fast it lifts a cloth that stands across it.
	void cloth_air(const godot::Vector3 &wind, double lift) { wind_ = wind, lift_ = lift; }
	godot::PackedVector3Array cloth_particles() const;
	int cloth_capsules() const { return int(caps_.size()); }
	// All pieces' milliseconds since it was last asked: the places taken from the bones, the solving, the bones set.
	godot::PackedFloat64Array cloth_times() const;

protected:
	static void _bind_methods();

private:
	struct Capsule {
		godot::Vector3 a, b;
		double r1 = 0, r2 = 0, rub = 0;
	};
	struct Plane {
		int bone = -1;
		godot::Transform3D at;
		double rub = 0;
		godot::Vector3 p, n, went;
	};
	struct CapsuleOnBone {
		int bone = -1;
		godot::Transform3D at;
		double height = 0, r1 = 0, r2 = 0, rub = 0;
	};
	const godot::Transform3D &pose(godot::Skeleton3D *s, int bone);
	godot::Vector3 skinned(godot::Skeleton3D *s, size_t v);
	void place_followers(godot::Skeleton3D *s);
	void lifts(double dt);
	void rub(size_t v, godot::Vector3 &p, const godot::Vector3 &n, const godot::Vector3 &went, double most) const;

	// the record's terms (cloth_tune)
	bool tuned_ = false, shapes_ = true;
	double share_[4] = {1, 1, 1, 1}, attach_ = 1, stretch_ = 1e9, bone_tracking_ = 0, ratio_ = 0, skin_share_ = 0, rubs_ = 1, lift_ = 0;
	std::vector<double> hertz_, skin_far_, anim_;      // by particle
	std::vector<int> kinds_, triangles_;
	std::vector<Plane> planes_;
	std::vector<Capsule> caps_were_;
	std::vector<godot::Vector3> skin_, skin_was_, out_, lifted_, normal_;
	godot::Vector3 wind_;

	std::vector<godot::Vector3> bind_, pos_, prev_;
	std::vector<double> inv_mass_, weights_, lengths_, tether_;
	std::vector<int> drivers_, followers_, tangent_, constraints_, roots_;
	std::vector<CapsuleOnBone> on_bones_;
	std::vector<Capsule> caps_;
	std::vector<godot::Transform3D> poses_, rest_inv_;   // by bone; a pose is asked once a step
	std::vector<char> posed_, rested_;
	godot::Transform3D last_;
	double last_dt_ = 1.0 / 60.0;
	// each follower's bone's parent and whether that is a follower too; `plain_`: no follower hangs under one by way
	// of another bone, so that every parent's place is known without asking the engine
	std::vector<int> parent_of_;
	std::vector<char> follows_;
	std::vector<godot::Transform3D> placed_;
	bool plain_ = false;
	static double times_[3];
};
