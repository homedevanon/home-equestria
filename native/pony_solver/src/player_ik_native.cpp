// Native solve of the player's full-body IK; see player_ik_native.h.
// Statement-for-statement port of player/valve_body_ik.gd _script_modification_step() and the
// functions it calls. GDScript scalars are doubles and vectors are real_t; the scalar maths below
// stays in double and is narrowed where the script hands it to a vector, as the script does.
// GDScript Basis.x/.y/.z are columns (get_column), Basis(x, y, z) sets columns.
#include "player_ik_native.h"
#include "engine_math.h"

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cmath>
#include <limits>

// GDScript rounds every operation on its own. Keep clang (Android NDK) from fusing a*b+c into FMA.
#if defined(__clang__)
#pragma clang fp contract(off)
#endif

using namespace godot;

namespace {

// Transcendental maths goes to the engine, as GDScript does (see engine_math.h): the extension's
// own C runtime rounds differently on Windows. godot-cpp's Vector3.slerp/rotated and Basis.slerp
// call sin/cos/acos inside the extension, so they go to the engine builtins too.
Vector3 engine_vector_slerp(const Vector3 &p_from, const Vector3 &p_to, double p_weight) {
	static const GDExtensionPtrBuiltInMethod method = pony::builtin(GDEXTENSION_VARIANT_TYPE_VECTOR3, "slerp", 1682608829);
	const GDExtensionConstTypePtr args[2] = { &p_to, &p_weight };
	Vector3 result;
	method(const_cast<Vector3 *>(&p_from), args, &result, 2);
	return result;
}
Vector3 engine_vector_rotated(const Vector3 &p_from, const Vector3 &p_axis, double p_angle) {
	static const GDExtensionPtrBuiltInMethod method = pony::builtin(GDEXTENSION_VARIANT_TYPE_VECTOR3, "rotated", 1682608829);
	const GDExtensionConstTypePtr args[2] = { &p_axis, &p_angle };
	Vector3 result;
	method(const_cast<Vector3 *>(&p_from), args, &result, 2);
	return result;
}
Basis engine_basis_slerp(const Basis &p_from, const Basis &p_to, double p_weight) {
	static const GDExtensionPtrBuiltInMethod method = pony::builtin(GDEXTENSION_VARIANT_TYPE_BASIS, "slerp", 3118673011);
	const GDExtensionConstTypePtr args[2] = { &p_to, &p_weight };
	Basis result;
	method(const_cast<Basis *>(&p_from), args, &result, 2);
	return result;
}
inline double engine_acos(double x) {
	return UtilityFunctions::acos(x);
}
inline double engine_sin(double x) {
	return UtilityFunctions::sin(x);
}

// GDScript utility functions on doubles (core/typedefs.h MAX/MIN/CLAMP/SIGN).
inline double gd_maxf(double a, double b) {
	return a > b ? a : b;
}
inline double gd_minf(double a, double b) {
	return a < b ? a : b;
}
inline double gd_clampf(double x, double lo, double hi) {
	return x < lo ? lo : (x > hi ? hi : x);
}
inline double gd_signf(double x) {
	return x > 0.0 ? 1.0 : (x < 0.0 ? -1.0 : 0.0);
}
inline double gd_absf(double x) {
	return std::fabs(x);
}

const double GD_PI = 3.1415926535897932384626433833;
const double GD_INF = std::numeric_limits<double>::infinity();

const Variant &key_left() {
	static const Variant k = String("left");
	return k;
}
const Variant &key_right() {
	static const Variant k = String("right");
	return k;
}

// _stretched(): scale a bone basis along its own (local) axis only. The products run in double,
// as in GDScript, and narrow when they become a Vector3. The matrix is symmetric, so rows and
// columns agree.
Basis stretched(const Basis &p_basis, const Vector3 &p_axis, double p_s) {
	const double k = p_s - 1.0;
	const double x = p_axis.x, y = p_axis.y, z = p_axis.z;
	const Basis stretch(
			Vector3(real_t(1.0 + k * x * x), real_t(k * x * y), real_t(k * x * z)),
			Vector3(real_t(k * y * x), real_t(1.0 + k * y * y), real_t(k * y * z)),
			Vector3(real_t(k * z * x), real_t(k * z * y), real_t(1.0 + k * z * z)));
	return p_basis * stretch;
}

} // namespace

const Vector3 *PlayerIKNative::BoneVectors::find(int64_t p_key) const {
	for (size_t i = 0; i < keys.size(); i++) {
		if (keys[i] == p_key) {
			return &values[i];
		}
	}
	return nullptr;
}

void PlayerIKNative::BoneVectors::put(int64_t p_key, const Vector3 &p_value) {
	for (size_t i = 0; i < keys.size(); i++) {
		if (keys[i] == p_key) {
			values[i] = p_value;
			return;
		}
	}
	keys.push_back(p_key);
	values.push_back(p_value);
}

void PlayerIKNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("bind_rig", "pelvis", "head", "spine_chain", "spine_weights", "parents",
								 "rest_offsets", "rest_axes", "rest_lengths", "rest_bases", "limbs"),
			&PlayerIKNative::bind_rig);
	ClassDB::bind_method(D_METHOD("step", "skeleton", "head_target", "hip_target", "input_serial", "head_orient",
								 "max_arm_stretch", "leg_stretch", "knee_hints", "process_delta"),
			&PlayerIKNative::step);
	ClassDB::bind_method(D_METHOD("is_bound"), &PlayerIKNative::is_bound);
}

void PlayerIKNative::bind_rig(int64_t p_pelvis, int64_t p_head, const PackedInt32Array &p_spine_chain,
		const PackedFloat64Array &p_spine_weights, const PackedInt32Array &p_parents,
		const PackedVector3Array &p_rest_offsets, const PackedVector3Array &p_rest_axes,
		const PackedFloat64Array &p_rest_lengths, const Array &p_rest_bases, const Array &p_limbs) {
	bound = false;
	pelvis = int32_t(p_pelvis);
	head = int32_t(p_head);
	spine_chain.assign(p_spine_chain.ptr(), p_spine_chain.ptr() + p_spine_chain.size());
	spine_weights.assign(p_spine_weights.ptr(), p_spine_weights.ptr() + p_spine_weights.size());
	parents.assign(p_parents.ptr(), p_parents.ptr() + p_parents.size());
	rest_offsets.assign(p_rest_offsets.ptr(), p_rest_offsets.ptr() + p_rest_offsets.size());
	rest_axes.assign(p_rest_axes.ptr(), p_rest_axes.ptr() + p_rest_axes.size());
	rest_lengths.assign(p_rest_lengths.ptr(), p_rest_lengths.ptr() + p_rest_lengths.size());
	rest_bases.clear();
	for (int64_t i = 0; i < p_rest_bases.size(); i++) {
		rest_bases.push_back(Basis(p_rest_bases[i]));
	}
	limbs.clear();
	for (int64_t i = 0; i < p_limbs.size(); i++) {
		const Array entry = p_limbs[i];
		if (entry.size() < 5) {
			return;
		}
		Limb limb;
		limb.upper = int32_t(int64_t(entry[0]));
		limb.lower = int32_t(int64_t(entry[1]));
		limb.leaf = int32_t(int64_t(entry[2]));
		const Variant target = entry[3];
		if (target.get_type() == Variant::OBJECT) {
			Object *obj = target;
			if (obj != nullptr) {
				limb.target = ObjectID(obj->get_instance_id());
			}
		}
		limb.pole = entry[4];
		limbs.push_back(limb);
	}
	const size_t count = parents.size();
	if (pelvis < 0 || head < 0 || size_t(pelvis) >= count || size_t(head) >= count || rest_offsets.size() != count ||
			rest_axes.size() != count || rest_lengths.size() != count || rest_bases.size() != count ||
			spine_weights.size() != spine_chain.size() || limbs.size() != 4) {
		return;
	}
	bound = true;
}

Node3D *PlayerIKNative::limb_target(const Limb &p_limb) {
	if (!p_limb.target.is_valid()) {
		return nullptr;
	}
	return Object::cast_to<Node3D>(ObjectDB::get_instance(uint64_t(p_limb.target)));
}

// GDScript packed-array read: a negative index counts from the end.
double PlayerIKNative::rest_length_at(int64_t p_index) const {
	const int64_t n = int64_t(rest_lengths.size());
	if (p_index < 0) {
		p_index += n;
	}
	if (p_index < 0 || p_index >= n) {
		return 0.0;
	}
	return rest_lengths[size_t(p_index)];
}

void PlayerIKNative::write_global(Skeleton3D *p_skel, int32_t p_bone, const Transform3D &p_pose) {
	const int32_t parent = parents[size_t(p_bone)];
	Transform3D parent_g;
	if (parent != -1) {
		parent_g = p_skel->get_bone_global_pose(parent);
	}
	const Transform3D local = (parent_g.affine_inverse() * p_pose).orthonormalized();
	if (!local.is_finite()) {
		return; // keep the bone where it was rather than poison the chain
	}
	p_skel->set_bone_pose(p_bone, local);
	if (input_serial >= 0) {
		// FRAME_TRIM is false in the script: every write is recorded.
		solved_bones.push_back(p_bone);
		solved_poses.push_back(local);
	}
}

bool PlayerIKNative::step(Skeleton3D *p_skel, Node3D *p_head_target, Node3D *p_hip_target, int64_t p_input_serial,
		double p_head_orient, double p_max_arm_stretch, bool p_leg_stretch, const Dictionary &p_knee_hints,
		double p_process_delta) {
	ERR_FAIL_COND_V(!bound || p_skel == nullptr || p_head_target == nullptr || p_hip_target == nullptr, false);
	input_serial = p_input_serial;
	max_arm_stretch = p_max_arm_stretch;

	const Transform3D skel_global = p_skel->get_global_transform();
	if (p_input_serial >= 0 && p_input_serial == solved_serial && skel_global == solved_skeleton &&
			p_head_orient == solved_orient && p_max_arm_stretch == solved_stretch) {
		skipped_delta += p_process_delta;
		for (size_t i = 0; i < solved_bones.size(); i++) {
			p_skel->set_bone_pose(solved_bones[i], solved_poses[i]);
		}
		return true;
	}
	solved_serial = p_input_serial;
	if (p_input_serial >= 0) {
		solved_skeleton = skel_global;
		solved_orient = p_head_orient;
		solved_stretch = p_max_arm_stretch;
		solved_bones.clear();
		solved_poses.clear();
	}

	const Transform3D to_skel = skel_global.affine_inverse();
	const Transform3D head_t = (to_skel * p_head_target->get_global_transform()).orthonormalized();
	const Transform3D hip_t = (to_skel * p_hip_target->get_global_transform()).orthonormalized();
	if (!to_skel.is_finite() || !head_t.is_finite() || !hip_t.is_finite()) {
		return false;
	}
	const double delta = p_process_delta + skipped_delta;
	skipped_delta = 0.0;
	const double leg_pole_blend = 1.0 - pony::engine_exp(-delta / .08);

	// --- pelvis.
	const Transform3D pelvis_pose(hip_t.basis * rest_bases[size_t(pelvis)], hip_t.origin);
	write_global(p_skel, pelvis, pelvis_pose);

	// --- spine: one weighted aim pass, root to tip (the head entry is skipped, as in the script).
	const int64_t n = int64_t(spine_chain.size());
	const int64_t passes = n - 1 > 0 ? n - 1 : 0;
	for (int64_t ci = 0; ci < passes; ci++) {
		const int32_t bone_id = spine_chain[size_t(ci)];
		const Transform3D parent_g = p_skel->get_bone_global_pose(parents[size_t(bone_id)]);
		const Transform3D cur = parent_g * p_skel->get_bone_pose(bone_id);
		const Vector3 tip = p_skel->get_bone_global_pose(head).origin;
		const Vector3 to_tip = tip - cur.origin;
		const Vector3 to_target = head_t.origin - cur.origin;
		if (double(to_tip.length()) < 0.001 || double(to_target.length()) < 0.001) {
			continue;
		}
		const Quaternion full = pony::shortest_arc(to_tip.normalized(), to_target.normalized());
		const Quaternion partial = pony::slerp(Quaternion(), full, double(spine_weights[size_t(ci)]));
		const Basis new_basis = Basis(partial) * cur.basis;
		write_global(p_skel, bone_id, Transform3D(new_basis, cur.origin));
	}

	// Head bone takes the target orientation (rest-relative).
	Transform3D head_g = p_skel->get_bone_global_pose(head);
	const Basis head_basis = head_t.basis * rest_bases[size_t(head)];
	head_g.basis = engine_basis_slerp(head_g.basis, head_basis, double(p_head_orient)).orthonormalized();
	write_global(p_skel, head, head_g);
	Transform3D pelvis_g = p_skel->get_bone_global_pose(pelvis);
	Vector3 head_shift = head_t.origin - p_skel->get_bone_global_pose(head).origin;
	if (!p_leg_stretch) {
		head_shift = reachable_shift(p_skel, to_skel, head_shift);
	}
	pelvis_g.origin += head_shift;
	write_global(p_skel, pelvis, pelvis_g);

	// --- limbs: analytic two-bone IK.
	for (size_t li = 0; li < limbs.size(); li++) {
		const Limb &limb = limbs[li];
		const int32_t upper = limb.upper;
		const int32_t lower = limb.lower;
		const int32_t leaf = limb.leaf;
		Node3D *target = limb_target(limb);
		if (upper == -1 || lower == -1 || leaf == -1 || target == nullptr) {
			continue;
		}
		if (!target->is_inside_tree()) {
			continue;
		}
		const Transform3D target_t = (to_skel * target->get_global_transform()).orthonormalized();
		if (!target_t.is_finite()) {
			continue;
		}
		const bool is_arm = gd_absf(double(limb.pole.x)) > 0.5;
		Vector3 pole_dir = hip_t.basis.xform(limb.pole).normalized();
		if (is_arm) {
			const Vector3 shoulder = p_skel->get_bone_global_pose(upper).origin;
			Vector3 support;
			if (!p_knee_hints.is_empty()) {
				static const Variant left_elbow = String("left_elbow");
				static const Variant right_elbow = String("right_elbow");
				const Variant value = p_knee_hints.get(upper == limbs[0].upper ? left_elbow : right_elbow, Variant());
				if (value.get_type() == Variant::VECTOR3) {
					const Vector3 pos = value;
					if (pos.is_finite()) {
						support = to_skel.xform(pos) - shoulder;
					}
				}
			}
			pole_dir = arm_pole(upper, shoulder, target_t, hip_t.basis, gd_signf(double(limb.pole.x)), delta, support);
		} else {
			const Variant hint = p_knee_hints.get(upper == limbs[2].upper ? key_left() : key_right(), Variant());
			if (hint.get_type() == Variant::VECTOR3) {
				const Vector3 hint_v = hint;
				if (hint_v.is_finite()) {
					const Vector3 knee = to_skel.xform(hint_v) - p_skel->get_bone_global_pose(upper).origin;
					if (double(knee.length_squared()) > .000001) {
						pole_dir = knee.normalized();
					}
				}
			}
			const Vector3 *previous = poles.find(upper);
			if (previous != nullptr) {
				pole_dir = engine_vector_slerp(*previous, pole_dir, leg_pole_blend);
			}
			poles.put(upper, pole_dir);
		}
		if (is_arm) {
			solve_tracked_arm(p_skel, upper, lower, leaf, target_t, pole_dir);
		} else {
			solve_two_bone(p_skel, upper, lower, leaf, target_t, pole_dir, 1.0, p_leg_stretch ? p_max_arm_stretch : 1.0);
		}
	}
	stretch_demand = 0.0;
	return false;
}

Vector3 PlayerIKNative::reachable_shift(Skeleton3D *p_skel, const Transform3D &p_to_skel, const Vector3 &p_shift) const {
	if (leg_slack(p_skel, p_to_skel, p_shift) >= 0.0) {
		return p_shift;
	}
	double low = 0.0;
	double high = 1.0;
	if (leg_slack(p_skel, p_to_skel, Vector3()) < 0.0) {
		return Vector3(0.0, real_t(gd_minf(double(p_shift.y), 0.0)), 0.0);
	}
	for (int i = 0; i < 6; i++) {
		const double mid = (low + high) * .5;
		if (leg_slack(p_skel, p_to_skel, p_shift * real_t(mid)) >= 0.0) {
			low = mid;
		} else {
			high = mid;
		}
	}
	return p_shift * real_t(low);
}

double PlayerIKNative::leg_slack(Skeleton3D *p_skel, const Transform3D &p_to_skel, const Vector3 &p_shift) const {
	double slack = GD_INF;
	for (size_t li = 2; li <= 3; li++) {
		if (li >= limbs.size()) {
			continue;
		}
		const Limb &limb = limbs[li];
		Node3D *target = limb_target(limb);
		if (limb.upper == -1 || limb.leaf == -1 || target == nullptr || !target->is_inside_tree()) {
			continue;
		}
		const Vector3 hip = p_skel->get_bone_global_pose(limb.upper).origin + p_shift;
		const Vector3 foot = p_to_skel.xform(target->get_global_position());
		const double length = rest_length_at(limb.lower) + rest_length_at(limb.leaf) - .002;
		slack = gd_minf(slack, length - double(hip.distance_to(foot)));
	}
	return slack != GD_INF ? slack : 0.0;
}

void PlayerIKNative::solve_tracked_arm(Skeleton3D *p_skel, int32_t p_upper, int32_t p_lower, int32_t p_leaf,
		const Transform3D &p_target, const Vector3 &p_pole_dir) {
	Transform3D upper_g = p_skel->get_bone_global_pose(p_upper);
	Vector3 a = upper_g.origin;
	double u = rest_lengths[size_t(p_lower)];
	double l = rest_lengths[size_t(p_leaf)];
	const Vector3 axis = p_target.origin - a;
	double distance = axis.length();
	const Vector3 direction = distance > .00001 ? axis / real_t(distance) : p_pole_dir.normalized();
	const double excess = gd_maxf(0, distance - (u + l) * .98);
	double shoulder_shift = gd_minf(.08, excess * .6);
	shoulder_shift = gd_maxf(shoulder_shift, distance - (u + l) * max_arm_stretch + .002);
	a += direction * real_t(shoulder_shift);
	distance = p_target.origin.distance_to(a);
	const double minimum = gd_absf(u - l) + .002;
	if (distance < minimum) {
		a -= direction * real_t(minimum - distance);
		distance = minimum;
	}
	const double stretch = gd_maxf(1.0, (distance + .002) / (u + l));
	u *= stretch;
	l *= stretch;
	const double cosine = gd_clampf((u * u + distance * distance - l * l) / (2 * u * distance), -1, 1);
	Vector3 side = p_pole_dir - direction * p_pole_dir.dot(direction);
	if (double(side.length_squared()) < .00001) {
		side = direction.cross(gd_absf(double(direction.y)) < .9 ? Vector3(0, 1, 0) : Vector3(1, 0, 0));
	}
	side = side.normalized();
	const Vector3 elbow = a + direction * real_t(u * cosine) + side * real_t(u * std::sqrt(gd_maxf(0, 1 - cosine * cosine)));
	const Vector3 upper_axis = upper_g.basis.xform(rest_offsets[size_t(p_lower)]).normalized();
	upper_g = Transform3D(Basis(pony::shortest_arc(upper_axis, (elbow - a).normalized())) * upper_g.basis.orthonormalized(), a);
	write_global(p_skel, p_upper, upper_g);
	Transform3D lower_g = p_skel->get_bone_global_pose(p_lower);
	const Vector3 lower_axis = lower_g.basis.xform(rest_offsets[size_t(p_leaf)]).normalized();
	lower_g = Transform3D(Basis(pony::shortest_arc(lower_axis, (p_target.origin - elbow).normalized())) * lower_g.basis.orthonormalized(), elbow);
	write_global(p_skel, p_lower, lower_g);
	write_global(p_skel, p_leaf, Transform3D(p_target.basis * rest_bases[size_t(p_leaf)], p_target.origin));
}

Vector3 PlayerIKNative::arm_pole(int64_t p_key, const Vector3 &p_shoulder, const Transform3D &p_target,
		const Basis &p_hip_basis, double p_outward_sign, double p_delta, const Vector3 &p_support) {
	Vector3 axis = p_target.origin - p_shoulder;
	if (double(axis.length_squared()) < 0.000001) {
		const Vector3 *old = arm_axes.find(p_key);
		axis = old != nullptr ? *old : p_hip_basis.get_column(2);
	}
	axis = axis.normalized();
	const Vector3 down = -p_hip_basis.get_column(1);
	const Vector3 outward = p_hip_basis.get_column(0) * real_t(p_outward_sign);
	const Vector3 back = -p_hip_basis.get_column(2);
	const Vector3 preferred = double(p_support.length_squared()) > 0.000001 ? p_support.normalized() : down + outward * real_t(0.30) + back * real_t(0.18) + p_target.basis.get_column(1) * real_t(0.08);
	Vector3 desired = preferred - axis * preferred.dot(axis);
	const Vector3 *stored = poles.find(p_key);
	Vector3 previous = stored != nullptr ? *stored : Vector3();
	if (double(previous.length_squared()) > 0.0) {
		const Vector3 *stored_axis = arm_axes.find(p_key);
		const Vector3 old_axis = stored_axis != nullptr ? *stored_axis : axis;
		const Quaternion transport = double(old_axis.dot(axis)) > -0.9999 ? pony::shortest_arc(old_axis, axis)
																		   : pony::axis_angle(previous, GD_PI);
		previous = transport.xform(previous);
		previous = (previous - axis * previous.dot(axis)).normalized();
	}
	if (double(desired.length_squared()) < 0.0001) {
		desired = previous;
	}
	if (double(desired.length_squared()) < 0.0001) {
		desired = outward - axis * outward.dot(axis);
	}
	if (double(desired.length_squared()) < 0.0001) {
		desired = back - axis * back.dot(axis);
	}
	desired = desired.normalized();
	if (double(previous.length_squared()) > 0.0) {
		const double angle = pony::engine_atan2(double(axis.dot(previous.cross(desired))), double(previous.dot(desired)));
		const double dt = gd_clampf(p_delta, 0.0, 0.1);
		const double step_angle = gd_clampf(angle * (1.0 - pony::engine_exp(-dt / 0.10)), -GD_PI * dt, GD_PI * dt);
		desired = engine_vector_rotated(previous, axis, step_angle).normalized();
	}
	arm_axes.put(p_key, axis);
	poles.put(p_key, desired);
	return desired;
}

void PlayerIKNative::solve_two_bone(Skeleton3D *p_skel, int32_t p_upper, int32_t p_lower, int32_t p_leaf,
		const Transform3D &p_target, const Vector3 &p_pole_dir, double p_base_scale, double p_stretch_limit) {
	const Transform3D root_g = p_skel->get_bone_global_pose(parents[size_t(p_upper)]);
	const Transform3D upper_g = root_g * p_skel->get_bone_pose(p_upper);
	const Vector3 a = upper_g.origin;
	const double rest_upper = rest_lengths[size_t(p_lower)];
	const double rest_lower = rest_lengths[size_t(p_leaf)];

	const Vector3 to_target = p_target.origin - a;
	const double target_distance = to_target.length();
	double stretch = p_base_scale;
	const double reach = (rest_upper + rest_lower) * p_base_scale;
	if (target_distance > reach - 0.001) {
		const double limit = p_stretch_limit < 0.0 ? max_arm_stretch : p_stretch_limit;
		stretch = gd_clampf(target_distance / (rest_upper + rest_lower), p_base_scale, gd_maxf(p_base_scale, limit));
		if (p_base_scale < limit) {
			stretch_demand = gd_maxf(stretch_demand, stretch);
		}
	}
	const double len_upper = rest_upper * stretch;
	const double len_lower = rest_lower * stretch;
	const double d = gd_clampf(target_distance, 0.01, len_upper + len_lower - 0.001);
	const Vector3 dir = to_target.normalized();

	const double cos_a = gd_clampf(
			(len_upper * len_upper + d * d - len_lower * len_lower) / (2.0 * len_upper * d),
			-1.0, 1.0);
	const double bend_angle = engine_acos(cos_a);
	Vector3 side = (p_pole_dir - dir * p_pole_dir.dot(dir));
	if (double(side.length()) < 0.001) {
		const Vector3 up(0, 1, 0);
		side = up - dir * up.dot(dir);
	}
	side = side.normalized();
	const Vector3 elbow = a + (dir * real_t(pony::engine_cos(bend_angle)) + side * real_t(engine_sin(bend_angle))) * real_t(len_upper);
	const Vector3 wrist = p_target.origin;

	const Vector3 upper_axis = upper_g.basis.xform(rest_offsets[size_t(p_lower)]).normalized();
	const Quaternion q1 = pony::shortest_arc(upper_axis, (elbow - a).normalized());
	Transform3D upper_new(Basis(q1) * upper_g.basis, a);
	if (stretch != 1.0) {
		upper_new.basis = stretched(upper_new.basis, rest_axes[size_t(p_lower)], stretch);
	}
	write_global(p_skel, p_upper, upper_new);

	const Transform3D lower_g = p_skel->get_bone_global_pose(p_lower);
	const Vector3 lower_axis = lower_g.basis.xform(rest_offsets[size_t(p_leaf)]).normalized();
	const Quaternion q2 = pony::shortest_arc(lower_axis, (wrist - lower_g.origin).normalized());
	Transform3D lower_new(Basis(q2) * lower_g.basis.orthonormalized(), lower_g.origin);
	if (stretch != 1.0) {
		lower_new.basis = stretched(lower_new.basis, rest_axes[size_t(p_leaf)], stretch);
	}
	write_global(p_skel, p_lower, lower_new);

	Transform3D leaf_g = p_skel->get_bone_global_pose(p_leaf);
	leaf_g.basis = p_target.basis * rest_bases[size_t(p_leaf)];
	write_global(p_skel, p_leaf, leaf_g);
}
