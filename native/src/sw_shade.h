// Which things' shadows cannot fall into the picture (viewer/unseen_shadows.gd says what for and when): a caster's
// box is moved down the sun's way to the lowest thing the picture may show, and where all of that way lies beside
// the picture the card is not given the caster. Worked out for each frame, from the places the things were put down
// at: to ask each of some thousands where it stands took milliseconds. A share of them is asked in every look, all
// within ROUND looks (some more after many have gone), and one that has moved casts its shadow for good.
#pragma once

#include <godot_cpp/classes/geometry_instance3d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/aabb.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <unordered_map>
#include <vector>

class SwShade : public godot::RefCounted {
	GDCLASS(SwShade, godot::RefCounted)

public:
	// A thing with its box in its own space. `casts`: its shadow may be left out; else it only counts as what may be seen.
	void add(godot::GeometryInstance3D *thing, const godot::AABB &box, bool casts);
	// The thing's shadow is its own affair from now on.
	void leave(godot::GeometryInstance3D *thing);
	// For the picture inside `planes` (they look outwards) and light going along `light`: how many shadows are left out.
	// `margin` m: how far beside the picture a shadow still counts. `least`: light going down by less than this (the
	// sine of its height) leaves out none.
	int look(const godot::Array &planes, const godot::Vector3 &light, double margin, double least);
	// Every shadow as its thing says.
	void restore();
	bool is_left_out(godot::GeometryInstance3D *thing) const;
	int count() const { return int(things_.size()); }
	double floor() const { return floor_; }   // the lowest thing the last look found in the picture

protected:
	static void _bind_methods();

private:
	struct Thing {
		uint64_t id = 0;
		godot::AABB box;             // its own space
		godot::Vector3 at, half;     // the world's: the middle and half the sides
		bool casts = false, placed = false, out = false;
	};
	static constexpr int ROUND = 30;
	bool place(Thing &t);
	void forget(size_t i);
	static void tell(Thing &t, bool out);

	std::vector<Thing> things_;
	std::unordered_map<uint64_t, size_t> where_;
	size_t next_ = 0;      // whom to ask first in the next look
	double floor_ = 0;
	int left_ = 0;
};
