#include "sw_shade.h"

#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/plane.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

void SwShade::add(GeometryInstance3D *thing, const AABB &box, bool casts) {
	if (!thing) return;
	leave(thing);
	Thing t;
	t.id = thing->get_instance_id();
	t.box = box;
	t.casts = casts;
	where_[t.id] = things_.size();
	things_.push_back(t);
}

void SwShade::leave(GeometryInstance3D *thing) {
	if (!thing) return;
	auto it = where_.find(thing->get_instance_id());
	if (it == where_.end()) return;
	const size_t i = it->second;
	if (things_[i].out) tell(things_[i], false);
	forget(i);
}

void SwShade::forget(size_t i) {
	where_.erase(things_[i].id);
	if (i + 1 != things_.size()) {
		things_[i] = things_.back();
		where_[things_[i].id] = i;
	}
	things_.pop_back();
}

// Where the thing stands now, and whether it has moved since it was looked at; false once it is gone.
bool SwShade::place(Thing &t) {
	auto *n = Object::cast_to<GeometryInstance3D>(ObjectDB::get_instance(t.id));
	if (!n) return false;
	if (!n->is_inside_tree()) {
		t.placed = false;
		return true;
	}
	const AABB w = n->get_global_transform().xform(t.box);
	const Vector3 half = w.size * 0.5, at = w.position + half;
	if (t.placed && !(at.is_equal_approx(t.at) && half.is_equal_approx(t.half))) {
		t.casts = false;
		if (t.out) tell(t, false);
	}
	t.half = half;
	t.at = at;
	t.placed = true;
	return true;
}

void SwShade::tell(Thing &t, bool out) {
	t.out = out;
	auto *n = Object::cast_to<GeometryInstance3D>(ObjectDB::get_instance(t.id));
	if (!n) return;
	RenderingServer::get_singleton()->instance_geometry_set_cast_shadows_setting(n->get_instance(),
			out ? RenderingServer::SHADOW_CASTING_SETTING_OFF : RenderingServer::ShadowCastingSetting(int(n->get_cast_shadows_setting())));
}

int SwShade::look(const Array &planes, const Vector3 &light, double margin, double least) {
	std::vector<Plane> sides;
	for (int64_t i = 0; i < planes.size(); ++i) sides.push_back(planes[i]);
	// how near a box comes to the inside of a plane, below 0: a part of it is inside
	auto over = [](const Plane &p, const Thing &t) {
		return double(p.normal.dot(t.at) - p.d) - (std::abs(p.normal.x) * t.half.x + std::abs(p.normal.y) * t.half.y + std::abs(p.normal.z) * t.half.z);
	};
	for (size_t n = things_.size() / ROUND + 1; n && !things_.empty(); --n) {
		if (next_ >= things_.size()) next_ = 0;
		if (place(things_[next_])) ++next_;
		else forget(next_);
	}
	// the lowest of what the picture may show
	double low = INFINITY;
	for (size_t i = 0; i < things_.size();) {
		if (!things_[i].placed && !place(things_[i])) {
			forget(i);
			continue;
		}
		const Thing &t = things_[i++];
		if (!t.placed) continue;
		bool in = true;
		for (const Plane &p : sides)
			if (over(p, t) > margin) {
				in = false;
				break;
			}
		if (in) low = std::min(low, double(t.at.y - t.half.y));
	}
	const bool any = !sides.empty() && std::isfinite(low) && -light.y >= std::max(least, 0.01);
	floor_ = std::isfinite(low) ? low : 0;
	left_ = 0;
	for (Thing &t : things_) {
		if (!t.casts) continue;
		bool out = false;
		if (any && t.placed) {
			const double way = std::max(0.0, double(t.at.y + t.half.y) - (low - margin)) / -light.y;
			for (const Plane &p : sides)
				if (over(p, t) + std::min(0.0, double(p.normal.dot(light)) * way) > margin) {
					out = true;
					break;
				}
		}
		if (out != t.out) tell(t, out);
		left_ += out;
	}
	return left_;
}

void SwShade::restore() {
	for (Thing &t : things_)
		if (t.out) tell(t, false);
	left_ = 0;
}

bool SwShade::is_left_out(GeometryInstance3D *thing) const {
	auto it = thing ? where_.find(thing->get_instance_id()) : where_.end();
	return it != where_.end() && things_[it->second].out;
}

void SwShade::_bind_methods() {
	ClassDB::bind_method(D_METHOD("add", "thing", "box", "casts"), &SwShade::add);
	ClassDB::bind_method(D_METHOD("leave", "thing"), &SwShade::leave);
	ClassDB::bind_method(D_METHOD("look", "planes", "light", "margin", "least"), &SwShade::look);
	ClassDB::bind_method(D_METHOD("restore"), &SwShade::restore);
	ClassDB::bind_method(D_METHOD("is_left_out", "thing"), &SwShade::is_left_out);
	ClassDB::bind_method(D_METHOD("count"), &SwShade::count);
	ClassDB::bind_method(D_METHOD("floor"), &SwShade::floor);
}
