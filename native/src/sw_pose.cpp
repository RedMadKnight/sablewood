#include "sw_pose.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/quaternion.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>

using namespace godot;

double SwPose::times_[3] = {0, 0, 0};
static double now_ms() { return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count(); }

void SwPose::follow(Skeleton3D *from, Skeleton3D *to, const PackedInt32Array &pairs) const {
	if (!from || !to) return;
	const int32_t *p = pairs.ptr();
	for (int64_t i = 0; i + 1 < pairs.size(); i += 2) {
		to->set_bone_pose_position(p[i + 1], from->get_bone_pose_position(p[i]));
		to->set_bone_pose_rotation(p[i + 1], from->get_bone_pose_rotation(p[i]));
		to->set_bone_pose_scale(p[i + 1], from->get_bone_pose_scale(p[i]));
	}
}

Array SwPose::skinned_arrays(const Array &surface, const Array &bones) const {
	enum { VERTEX = 0, NORMAL = 1, TANGENT = 2, BONES = 10, WEIGHTS = 11 };   // Mesh::ArrayType
	Array out = surface.duplicate();
	if (surface.size() <= WEIGHTS) return out;
	PackedVector3Array v = surface[VERTEX], n = surface[NORMAL];
	const PackedInt32Array ids = surface[BONES];
	PackedFloat32Array t = surface[TANGENT];
	const PackedFloat32Array ws = surface[WEIGHTS];
	const int64_t count = v.size(), per = count ? ws.size() / count : 0;
	out[BONES] = Variant(), out[WEIGHTS] = Variant();
	if (!per || ids.size() < count * per) return out;
	std::vector<Transform3D> at;
	for (int64_t i = 0; i < bones.size(); ++i) at.push_back(bones[i]);
	Vector3 *pv = v.ptrw(), *pn = n.size() == count ? n.ptrw() : nullptr;
	float *pt = t.size() == count * 4 ? t.ptrw() : nullptr;
	const int32_t *pi = ids.ptr();
	const float *pw = ws.ptr();
	for (int64_t i = 0; i < count; ++i) {
		Transform3D m{Basis{Vector3(), Vector3(), Vector3()}, Vector3()};
		float all = 0;
		for (int64_t k = i * per; k < (i + 1) * per; ++k) {
			if (pw[k] <= 0 || pi[k] < 0 || size_t(pi[k]) >= at.size()) continue;
			const Transform3D &b = at[size_t(pi[k])];
			for (int r = 0; r < 3; ++r) m.basis.rows[r] += b.basis.rows[r] * pw[k];
			m.origin += b.origin * pw[k];
			all += pw[k];
		}
		if (all <= 0) continue;
		pv[i] = (m.basis.xform(pv[i]) + m.origin) / all;
		if (pn) pn[i] = m.basis.xform(pn[i]).normalized();
		if (pt) {
			const Vector3 d = m.basis.xform(Vector3(pt[i * 4], pt[i * 4 + 1], pt[i * 4 + 2])).normalized();
			pt[i * 4] = d.x, pt[i * 4 + 1] = d.y, pt[i * 4 + 2] = d.z;
		}
	}
	out[VERTEX] = v;
	if (pn) out[NORMAL] = n;
	if (pt) out[TANGENT] = t;
	return out;
}

bool SwPose::cloth_setup(const Dictionary &cloth, const PackedInt32Array &drivers, const PackedInt32Array &followers, const PackedInt32Array &capsule_bones) {
	auto ints = [&](const char *k) {
		PackedInt32Array a = cloth.get(k, PackedInt32Array());
		return std::vector<int>(a.ptr(), a.ptr() + a.size());
	};
	auto numbers = [&](const char *k) {
		PackedFloat32Array a = cloth.get(k, PackedFloat32Array());
		return std::vector<double>(a.ptr(), a.ptr() + a.size());
	};
	PackedVector3Array b = cloth.get("bind", PackedVector3Array());
	const size_t n = size_t(int64_t(cloth.get("vertices", 0)));
	bind_.assign(b.ptr(), b.ptr() + b.size());
	inv_mass_ = numbers("inv_mass"), weights_ = numbers("weights"), lengths_ = numbers("lengths"), tether_ = numbers("tether");
	constraints_ = ints("constraints"), tangent_ = ints("tangent"), roots_ = ints("roots");
	drivers_.assign(drivers.ptr(), drivers.ptr() + drivers.size());
	followers_.assign(followers.ptr(), followers.ptr() + followers.size());
	pos_.clear(), prev_.clear(), parent_of_.clear();
	// a record whose parts do not fit each other is left to the script
	if (!n || bind_.size() != n || inv_mass_.size() != n || weights_.size() != n * 4 || drivers_.size() != n * 4 || constraints_.size() < lengths_.size() * 2 ||
			followers_.size() > n || tangent_.size() < followers_.size() || roots_.size() > n || tether_.size() < roots_.size())
		return false;
	for (int v : constraints_)
		if (v < 0 || size_t(v) >= n) return false;
	for (int v : roots_)
		if (v >= int(n)) return false;
	for (int v : tangent_)
		if (v >= int(n)) return false;
	on_bones_.clear();
	Array caps = cloth.get("capsules", Array());
	if (caps.size() != capsule_bones.size()) return false;
	for (int64_t i = 0; i < caps.size(); ++i) {
		Dictionary c = caps[i];
		CapsuleOnBone o;
		o.bone = capsule_bones[i];
		if (o.bone < 0) continue;
		o.at = Transform3D(Basis(Quaternion(c["rotation"])), Vector3(c["position"]));
		o.height = c["height"], o.r1 = c["radius1"], o.r2 = c["radius2"], o.rub = c.get("friction", 0.0);
		on_bones_.push_back(o);
	}
	return true;
}

bool SwPose::cloth_tune(const Dictionary &t, const PackedInt32Array &plane_bones) {
	tuned_ = false;
	const size_t n = bind_.size();
	auto by_particle = [&](const char *k) {
		PackedFloat32Array a = t.get(k, PackedFloat32Array());
		return std::vector<double>(a.ptr(), a.ptr() + a.size());
	};
	auto whole = [&](const char *k) {
		PackedInt32Array a = t.get(k, PackedInt32Array());
		return std::vector<int>(a.ptr(), a.ptr() + a.size());
	};
	hertz_ = by_particle("hertz"), skin_far_ = by_particle("skin_far"), anim_ = by_particle("anim");
	kinds_ = whole("kinds"), triangles_ = whole("triangles");
	Array planes = t.get("planes", Array());
	if (!n || hertz_.size() != n || skin_far_.size() != n || anim_.size() != n || kinds_.size() != lengths_.size() || triangles_.size() % 3 || planes.size() != plane_bones.size()) return false;
	for (int v : triangles_)
		if (v < 0 || size_t(v) >= n) return false;
	for (int k : kinds_)
		if (k < 0 || k > 3) return false;
	planes_.clear();
	for (int64_t i = 0; i < planes.size(); ++i) {
		Dictionary c = planes[i];
		Plane p;
		p.bone = plane_bones[i];
		if (p.bone < 0) continue;
		p.at = Transform3D(Basis(Quaternion(c["rotation"])), Vector3(c["position"]));
		p.rub = c.get("friction", 0.0);
		planes_.push_back(p);
	}
	share_[0] = t.get("warp", 1.0), share_[1] = t.get("weft", 1.0), share_[2] = t.get("shear", 1.0), share_[3] = t.get("bend", 1.0);
	stretch_ = t.get("stretch", 1e9);
	attach_ = t.get("attach", 1.0), bone_tracking_ = t.get("bone_tracking", 0.0), ratio_ = t.get("ratio", 0.0);
	skin_share_ = t.get("skin_share", 0.0), rubs_ = t.get("friction", 1.0), shapes_ = t.get("shapes", true);
	// (terms may be given anew while it moves: how the bones and capsules went in the last step stays known)
	if (skin_was_.size() != n) skin_was_.clear();
	return tuned_ = true;
}

// What the air passing it gives each particle in a second: across the air's way, towards the side the cloth's face leans to.
void SwPose::lifts(double dt) {
	lifted_.assign(pos_.size(), Vector3());
	if (lift_ <= 0 || triangles_.empty()) return;
	normal_.assign(pos_.size(), Vector3());
	for (size_t i = 0; i + 2 < triangles_.size(); i += 3) {
		const size_t a = size_t(triangles_[i]), b = size_t(triangles_[i + 1]), c = size_t(triangles_[i + 2]);
		const Vector3 f = (pos_[b] - pos_[a]).cross(pos_[c] - pos_[a]);
		normal_[a] += f, normal_[b] += f, normal_[c] += f;
	}
	for (size_t v = 0; v < pos_.size(); ++v) {
		if (inv_mass_[v] <= 0) continue;
		const double m = normal_[v].length();
		const Vector3 air = wind_ - (pos_[v] - prev_[v]) / real_t(dt);
		const double fast = air.length();
		if (m < 1e-12 || fast < 1e-6) continue;
		const Vector3 n = normal_[v] / real_t(m), u = air / real_t(fast);
		const real_t across = n.dot(u);
		lifted_[v] = (n - u * across) * real_t(across * fast * lift_);
	}
}

// What rubs on it (moved by `went` in this step) holds back the part of its way along the face, as far as it was pressed.
void SwPose::rub(size_t v, Vector3 &p, const Vector3 &n, const Vector3 &went, double most) const {
	if (most <= 0) return;
	const Vector3 way = p - prev_[v] - went;
	const Vector3 along = way - n * way.dot(n);
	const double len = along.length();
	if (len > 1e-9) p -= along * real_t(std::min(most / len, 1.0));
}

const Transform3D &SwPose::pose(Skeleton3D *s, int bone) {
	if (!posed_[size_t(bone)]) poses_[size_t(bone)] = s->get_bone_global_pose(bone), posed_[size_t(bone)] = 1;
	return poses_[size_t(bone)];
}

Vector3 SwPose::skinned(Skeleton3D *s, size_t v) {
	Vector3 out;
	double total = 0;
	for (size_t k = v * 4; k < v * 4 + 4; ++k) {
		const double w = weights_[k];
		const int b = drivers_[k];
		if (w <= 0 || b < 0) continue;
		if (!rested_[size_t(b)]) rest_inv_[size_t(b)] = s->get_bone_global_rest(b).affine_inverse(), rested_[size_t(b)] = 1;
		out += pose(s, b).xform(rest_inv_[size_t(b)].xform(bind_[v])) * real_t(w);
		total += w;
	}
	return total > 0 ? out / real_t(total) : bind_[v];
}

int SwPose::cloth_step(Skeleton3D *s, double dt, const Vector3 &gravity, double drag, int iterations, double stiffness, double tracking,
		const PackedFloat32Array &extra, bool fresh) {
	if (!s || bind_.empty()) return 0;
	dt = std::max(dt, 1e-3);
	const double t0 = now_ms();
	const size_t n = bind_.size(), bones = size_t(s->get_bone_count());
	for (int b : drivers_)
		if (b >= int(bones)) return 0;
	if (rested_.size() != bones) rested_.assign(bones, 0), rest_inv_.resize(bones), poses_.resize(bones);
	posed_.assign(bones, 0);
	const Transform3D xf = s->get_global_transform();
	if (fresh || pos_.size() != n) {
		pos_.resize(n);
		for (size_t v = 0; v < n; ++v) pos_[v] = skinned(s, v);
		prev_ = pos_;
		last_ = xf, last_dt_ = dt;
		caps_were_.clear(), skin_was_.clear();
	}
	if (tracking < 1.0 && !xf.is_equal_approx(last_)) {
		const Transform3D carry = xf.affine_inverse() * last_;
		for (size_t v = 0; v < n; ++v)
			if (inv_mass_[v] > 0) {
				pos_[v] = carry.xform(pos_[v]).lerp(pos_[v], real_t(tracking));
				prev_[v] = carry.xform(prev_[v]).lerp(prev_[v], real_t(tracking));
			}
	}
	last_ = xf;

	caps_.clear();
	for (auto &o : on_bones_) {
		if (o.bone >= int(bones) || (tuned_ && !shapes_)) continue;
		const Transform3D at = pose(s, o.bone) * o.at;
		const Vector3 half = at.basis.get_column(0).normalized() * real_t(o.height * 0.5);
		caps_.push_back({at.origin - half, at.origin + half, o.r1, o.r2, o.rub});
	}
	const float *e = extra.ptr();
	for (int64_t i = 0; i + 6 < extra.size(); i += 7)
		caps_.push_back({Vector3(e[i], e[i + 1], e[i + 2]), Vector3(e[i + 3], e[i + 4], e[i + 5]), e[i + 6], e[i + 6], 0.1});
	if (tuned_) {
		if (caps_were_.size() != caps_.size()) caps_were_ = caps_;
		for (auto &p : planes_) {
			if (p.bone >= int(bones)) continue;
			const Transform3D at = pose(s, p.bone) * p.at;
			p.went = skin_was_.empty() ? Vector3() : at.origin - p.p;
			p.p = at.origin, p.n = at.basis.get_column(2).normalized();
		}
		skin_.resize(n);
		for (size_t v = 0; v < n; ++v) skin_[v] = skinned(s, v);
		if (skin_was_.size() != n) skin_was_ = skin_;
		lifts(last_dt_);
	}

	// the way a particle went in the last step, made as long as this one: frames are not of one length
	const double keep = std::pow(1.0 - drag, dt) * std::clamp(dt / last_dt_, 0.2, 5.0), fell = std::min(dt, 1.0 / 20.0);
	last_dt_ = dt;
	const Vector3 fall = gravity * real_t(fell * fell);
	for (size_t v = 0; v < n && tuned_; ++v) {
		if (inv_mass_[v] <= 0) {
			prev_[v] = pos_[v], pos_[v] = skin_[v];
			continue;
		}
		// the bones' share of their way is its own; to the animation's place a spring of that many swings a second draws it
		const Vector3 went = skin_[v] - skin_was_[v], carried = went * real_t(bone_tracking_);
		const Vector3 p = pos_[v] + carried;
		const double w = hertz_[v] * 6.283185307179586 * fell, held = 2.0 * ratio_ * w, drawn = w * w;
		const Vector3 d = (pos_[v] - prev_[v]) * real_t(keep) + fall + lifted_[v] * real_t(fell * fell);
		pos_[v] = p + (d + (skin_[v] - p) * real_t(drawn) + (went - carried) * real_t(held)) / real_t(1.0 + held + drawn);
		prev_[v] = p;
	}
	for (size_t v = 0; v < n && !tuned_; ++v) {
		const Vector3 p = pos_[v];
		pos_[v] = inv_mass_[v] <= 0 ? skinned(s, v) : p + (p - prev_[v]) * real_t(keep) + fall;
		prev_[v] = p;
	}
	const double t1 = now_ms();
	int hits = 0;
	// the record's shares are of a step of a sixtieth of a second (HYPOTHESIS), here spread over ours
	const double turns = tuned_ ? dt * 60.0 / iterations : 1.0;
	auto of_turn = [&](double k) { return k >= 1.0 ? 1.0 : 1.0 - std::pow(1.0 - std::max(k, 0.0), turns); };
	double firm[4] = {stiffness, stiffness, stiffness, stiffness}, tied = 1.0, to_skin = 0.0;
	if (tuned_) {
		for (int k = 0; k < 4; ++k) firm[k] = of_turn(share_[k]);
		tied = of_turn(attach_), to_skin = of_turn(skin_share_);
	}
	for (int it = 0; it < iterations; ++it) {
		for (size_t c = 0; c < lengths_.size(); ++c) {
			const size_t a = size_t(constraints_[c * 2]), b = size_t(constraints_[c * 2 + 1]);
			const double wa = inv_mass_[a], wb = inv_mass_[b];
			if (wa + wb <= 0) continue;
			const Vector3 d = pos_[b] - pos_[a];
			const double len = d.length();
			if (len < 1e-6) continue;
			double off = (len - lengths_[c]) * firm[tuned_ ? kinds_[c] : 0];
			// (a thread longer than it may become is mended at once down to that)
			if (tuned_ && kinds_[c] < 2) off += std::max(len - lengths_[c] * stretch_, 0.0) * (1.0 - firm[kinds_[c]]);
			const Vector3 corr = d * real_t(off / (len * (wa + wb)));
			pos_[a] += corr * real_t(wa);
			pos_[b] -= corr * real_t(wb);
		}
		for (size_t v = 0; v < roots_.size(); ++v) {
			const int r = roots_[v];
			if (r < 0 || inv_mass_[v] <= 0) continue;
			const Vector3 d = pos_[v] - pos_[size_t(r)];
			const double len = d.length();
			if (len > tether_[v] && len > 1e-6) pos_[v] = pos_[size_t(r)] + d * real_t(1.0 - (1.0 - tether_[v] / len) * tied);
		}
		if (to_skin > 0)
			for (size_t v = 0; v < n; ++v) {
				const Vector3 d = pos_[v] - skin_[v];
				const double len = d.length();
				if (inv_mass_[v] > 0 && len > skin_far_[v] && len > 1e-6) pos_[v] -= d * real_t((1.0 - skin_far_[v] / len) * to_skin);
			}
		for (size_t v = 0; v < n; ++v) {
			if (inv_mass_[v] <= 0) continue;
			Vector3 p = pos_[v];
			for (size_t ci = 0; ci < caps_.size(); ++ci) {
				const Capsule &cap = caps_[ci];
				const Vector3 ab = cap.b - cap.a;
				const double t = std::clamp(double((p - cap.a).dot(ab)) / std::max(double(ab.length_squared()), 1e-8), 0.0, 1.0);
				const Vector3 q = cap.a + ab * real_t(t);
				const double r = cap.r1 + (cap.r2 - cap.r1) * t;
				const Vector3 d = p - q;
				const double len = d.length();
				if (len < r) {
					++hits;
					const Vector3 out = len > 1e-6 ? d / real_t(len) : Vector3(0, 1, 0);
					p = q + out * real_t(r);
					if (tuned_) rub(v, p, out, (cap.a - caps_were_[ci].a).lerp(cap.b - caps_were_[ci].b, real_t(t)), cap.rub * rubs_ * (r - len));
				}
			}
			for (auto &pl : planes_) {
				const double under = tuned_ ? double((p - pl.p).dot(pl.n)) : 0.0;
				if (under >= 0) continue;
				++hits;
				p -= pl.n * real_t(under);
				rub(v, p, pl.n, pl.went, -pl.rub * rubs_ * under);
			}
			pos_[v] = p;
		}
	}

	const double t2 = now_ms();
	out_ = pos_;
	if (tuned_) {
		for (size_t v = 0; v < n; ++v)
			if (anim_[v] > 0) out_[v] = pos_[v].lerp(skin_[v], real_t(std::min(anim_[v], 1.0)));
		caps_were_ = caps_, skin_was_ = skin_;
	}
	place_followers(s);
	const double t3 = now_ms();
	times_[0] += t1 - t0, times_[1] += t2 - t1, times_[2] += t3 - t2;
	return hits;
}

void SwPose::place_followers(Skeleton3D *s) {
	const int bones = s->get_bone_count();
	if (parent_of_.size() != followers_.size()) {
		follows_.assign(size_t(bones), 0), placed_.assign(size_t(bones), Transform3D());
		parent_of_.assign(followers_.size(), -1);
		plain_ = true;
		for (int b : followers_)
			if (b >= 0 && b < bones) plain_ = plain_ && !follows_[size_t(b)], follows_[size_t(b)] = 1;
		for (size_t v = 0; v < followers_.size(); ++v) {
			const int b = followers_[v];
			if (b < 0 || b >= bones) continue;
			const int p = parent_of_[v] = s->get_bone_parent(b);
			if (p >= 0 && !follows_[size_t(p)])
				for (int up = s->get_bone_parent(p); up >= 0; up = s->get_bone_parent(up))
					if (follows_[size_t(up)]) plain_ = false;
		}
	}
	for (size_t v = 0; v < followers_.size(); ++v) {
		const int b = followers_[v];
		if (b < 0 || b >= bones) continue;
		Basis basis = s->get_bone_global_rest(b).basis;
		if (tangent_[v] >= 0) {
			const size_t t = size_t(tangent_[v]);
			const Vector3 was = bind_[t] - bind_[v], now = out_[t] - out_[v];
			if (was.length() > 1e-6 && now.length() > 1e-6) basis = Basis(Quaternion(was.normalized(), now.normalized())) * basis;
		}
		placed_[size_t(b)] = Transform3D(basis, out_[v]);
		if (!plain_) s->set_bone_global_pose(b, placed_[size_t(b)]);
	}
	if (!plain_) return;
	for (size_t v = 0; v < followers_.size(); ++v) {   // (a parent that follows nothing is moved by none of these)
		const int b = followers_[v];
		if (b < 0 || b >= bones) continue;
		const int p = parent_of_[v];
		const Transform3D &at = placed_[size_t(b)];
		s->set_bone_pose(b, p < 0 ? at : (follows_[size_t(p)] ? placed_[size_t(p)] : pose(s, p)).affine_inverse() * at);
	}
}

PackedFloat64Array SwPose::cloth_times() const {
	PackedFloat64Array out;
	for (double &t : times_) out.push_back(t), t = 0;
	return out;
}

PackedVector3Array SwPose::cloth_particles() const {
	PackedVector3Array out;
	for (auto &p : pos_) out.push_back(p);
	return out;
}

void SwPose::_bind_methods() {
	ClassDB::bind_method(D_METHOD("follow", "from", "to", "pairs"), &SwPose::follow);
	ClassDB::bind_method(D_METHOD("skinned_arrays", "surface", "bones"), &SwPose::skinned_arrays);
	ClassDB::bind_method(D_METHOD("cloth_setup", "cloth", "drivers", "followers", "capsule_bones"), &SwPose::cloth_setup);
	ClassDB::bind_method(D_METHOD("cloth_step", "skeleton", "dt", "gravity", "drag", "iterations", "stiffness", "tracking", "extra", "fresh"), &SwPose::cloth_step);
	ClassDB::bind_method(D_METHOD("cloth_tune", "terms", "plane_bones"), &SwPose::cloth_tune);
	ClassDB::bind_method(D_METHOD("cloth_air", "wind", "lift"), &SwPose::cloth_air);
	ClassDB::bind_method(D_METHOD("cloth_particles"), &SwPose::cloth_particles);
	ClassDB::bind_method(D_METHOD("cloth_capsules"), &SwPose::cloth_capsules);
	ClassDB::bind_method(D_METHOD("cloth_times"), &SwPose::cloth_times);
}
