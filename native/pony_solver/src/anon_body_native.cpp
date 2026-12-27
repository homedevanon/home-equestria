// Native base of the player's Anon body; see anon_body_native.h.
//
// Statement for statement the script's maths. GDScript scalars are doubles and Vector3/Basis are
// real_t: every scalar here is a double, cast to real_t only where the script's Variant operators
// cast it. Transcendentals (Basis(axis, angle), the shortest-arc Quaternion, exp, atan2, sin) and
// lerp_angle/angle_difference/smoothstep/move_toward go to the engine, as engine_math.h explains.
#include "anon_body_native.h"

#include "engine_math.h"

#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/classes/xr_camera3d.hpp>
#include <godot_cpp/classes/xr_controller3d.hpp>
#include <godot_cpp/classes/xr_server.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/node_path.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>

using namespace godot;

namespace {

constexpr double MODEL_EYE_HEIGHT = 1.72;
constexpr double SEATED_FRACTION = 0.72;
constexpr double STEP_MAX_SPEED = 1.5;
constexpr double RUN_FIST = 0.9;
constexpr int64_t PONY_HAND_CONTACT_LAYER = 4;

// Built on first use (the engine interface is not ready at library load).
struct Names {
	StringName input_serial = "input_serial", amount = "amount", active = "active", weights = "weights";
	StringName stepped = "stepped", interaction_hands_updated = "interaction_hands_updated";
	StringName animated_steps = "_animated_steps";
	StringName apply_desktop_motion = "_apply_desktop_motion", apply_couch_targets = "_apply_couch_targets";
	StringName apply_torso_pose = "apply_torso_pose", first_chosen_height = "_first_chosen_height";
	StringName calibration_tick = "_calibration_tick", begin_height_calibration = "begin_height_calibration";
	StringName hand_slide = "_hand_slide", interaction_hands = "_interaction_hands";
	StringName grip = "grip", trigger = "trigger";
	// Foot dictionary keys. The script's `foot.duration = ...` adds its key as a StringName.
	StringName planted = "planted", from = "from", to = "to", progress = "progress", yaw = "yaw", duration = "duration";
	// Side keys of the script's {"left": ..., "right": ...} dictionaries (String keys).
	Variant left = String("left"), right = String("right");
	Variant jog = String("jog"), sprint = String("sprint");
	NodePath body_ik = NodePath("BodyIK");
};

const Names &names() {
	static const Names n;
	return n;
}

// REST_FACING := Basis(Vector3.UP, PI)
const Basis &rest_facing() {
	static const Basis b = pony::basis_axis_angle(Vector3(0, 1, 0), Math_PI);
	return b;
}

// GDScript clampf (CLAMP macro).
inline double clampf(double v, double lo, double hi) {
	return v < lo ? lo : (v > hi ? hi : v);
}

inline double as_double(const Variant &v) {
	return double(v);
}

template <typename T>
T *node_of(const ObjectID &id) {
	return id.is_valid() ? Object::cast_to<T>(ObjectDB::get_instance(uint64_t(id))) : nullptr;
}

} // namespace

AnonBodyNative::AnonBodyNative() {
	const Names &n = names();
	left_hand_offset = Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), Vector3(0.0, 0.0, 0.07));
	right_hand_offset = Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(0.0, 0.0, 0.07));
	_last_hip = Vector3(INFINITY, INFINITY, INFINITY);
	_hand_override[n.left] = Variant();
	_hand_override[n.right] = Variant();
	_grip[n.left] = 0.0;
	_grip[n.right] = 0.0;
	_trigger[n.left] = 0.0;
	_trigger[n.right] = 0.0;
	_grip_input[n.left] = Variant();
	_grip_input[n.right] = Variant();
	_trigger_input[n.left] = Variant();
	_trigger_input[n.right] = Variant();
	_finger_bones[n.left] = Array();
	_finger_bones[n.right] = Array();
	_fist_key[n.left] = PackedFloat64Array();
	_fist_key[n.right] = PackedFloat64Array();
	_fist_first[n.left] = Quaternion();
	_fist_first[n.right] = Quaternion();
}

// _tracking_scale()
double AnonBodyNative::tracking_scale() const {
	if (Object::cast_to<XRCamera3D>(_ab_get__camera()) != nullptr) {
		return pony::maxf(XRServer::get_singleton()->get_world_scale(), .001);
	}
	return 1.0;
}

// _check_grip_calibration()
void AnonBodyNative::check_grip_calibration(double p_delta) {
	XRController3D *left = Object::cast_to<XRController3D>(_ab_get__left_hand());
	XRController3D *right = Object::cast_to<XRController3D>(_ab_get__right_hand());
	if (left == nullptr || right == nullptr) {
		return;
	}
	const Names &n = names();
	const bool both = left->get_float(n.grip) > 0.9 && right->get_float(n.grip) > 0.9;
	if (!both) {
		_calib_hold = 0.0;
		return;
	}
	if (_calib_hold < 0.0) {
		return; // already fired this squeeze
	}
	_calib_hold += p_delta;
	if (_calib_hold >= 2.0) {
		_calib_hold = -1.0;
		call(n.begin_height_calibration);
	}
}

// _update_height()
void AnonBodyNative::update_height(double p_delta, double p_eye_height) {
	check_grip_calibration(p_delta);
	if (_calibration_remaining > 0.0) {
		call(names().calibration_tick, p_delta, p_eye_height);
	}
	if (p_eye_height > 1.0 && std::abs(p_eye_height - _tall_height) < 0.04) {
		_tall_seconds += p_delta;
	} else {
		_tall_seconds = 0.0;
		_tall_height = p_eye_height;
	}
	if (!height_calibrated && _tall_seconds >= 1.0 && _tall_height > standing_eye_height) {
		standing_eye_height = _tall_height;
	}
	double wanted = 1.0;
	if (standing_eye_height > 0.0) {
		wanted = height_calibrated ? standing_eye_height / MODEL_EYE_HEIGHT : clampf(standing_eye_height / MODEL_EYE_HEIGHT, 0.75, 1.3);
	} else {
		XRServer *xr = XRServer::get_singleton();
		wanted = xr->get_world_scale() > 0.0 ? xr->get_world_scale() : 1.0;
	}
	if (standing_eye_height > 0.0) {
		wanted *= tracking_scale();
	}
	if (std::abs(wanted - model_scale) > 0.0005) {
		model_scale = pony::lerpf(model_scale, wanted, 1.0 - pony::engine_exp(-p_delta / 0.3));
		Node3D *model = _ab_get__model();
		if (model != nullptr) {
			model->set_scale(Vector3(1, 1, 1) * model_scale);
		}
	}
}

// _step_feet()
void AnonBodyNative::step_feet(double p_delta, const Vector3 &p_hip_flat, const Vector3 &p_spread, double p_yaw_angle) {
	const Names &n = names();
	if (_feet.size() < 2) {
		return; // the script errors out of the pass here
	}
	const Vector3 ideals[2] = { p_hip_flat - p_spread, p_hip_flat + p_spread };
	_step_cooldown = pony::maxf(_step_cooldown - p_delta, 0.0);
	bool any_stepping = false;
	for (int i = 0; i < 2; i++) {
		Dictionary foot = _feet[i];
		const Vector3 planted = foot[n.planted];
		if (!planted.is_finite() || double(planted.distance_to(ideals[i])) > 1.5) {
			// First frame, teleport, or a room-scale jump: just stand there.
			foot[n.planted] = ideals[i];
			foot[n.progress] = 1.0;
			foot[n.yaw] = p_yaw_angle;
		}
		if (as_double(foot[n.progress]) < 1.0) {
			any_stepping = true;
		}
	}
	if (_hip_speed > STEP_MAX_SPEED) {
		// Glide: feet under the hips, strides still reported for the footsteps.
		_glide_travel += _hip_speed * p_delta;
		if (_glide_travel >= 1.1 * model_scale) {
			_glide_travel = 0.0;
			// Animated desktop soles report the final lock after both targets
			// have been placed. Seated and room-scale XR keep inferred steps.
			if (_ab_get_desktop_pose_driver() == nullptr || !bool(get(n.animated_steps))) {
				emit_signal(n.stepped, p_hip_flat);
			}
		}
		for (int i = 0; i < 2; i++) {
			Dictionary foot = _feet[i];
			foot[n.planted] = Vector3(foot[n.planted]).lerp(ideals[i], 1.0 - pony::engine_exp(-p_delta / 0.08));
			foot[n.progress] = 1.0;
			foot[n.yaw] = UtilityFunctions::lerp_angle(as_double(foot[n.yaw]), p_yaw_angle, 1.0 - pony::engine_exp(-p_delta / 0.1));
		}
		return;
	}
	for (int i = 0; i < 2; i++) {
		Dictionary foot = _feet[i];
		if (as_double(foot[n.progress]) < 1.0) {
			const double progress = pony::minf(1.0, as_double(foot[n.progress]) + p_delta / as_double(foot.get(n.duration, step_seconds)));
			foot[n.progress] = progress;
			foot[n.yaw] = UtilityFunctions::lerp_angle(as_double(foot[n.yaw]), p_yaw_angle, progress);
			if (progress >= 1.0) {
				foot[n.planted] = foot[n.to];
				_step_cooldown = min_step_interval;
				if (_ab_get_desktop_pose_driver() == nullptr || !bool(get(n.animated_steps))) {
					emit_signal(n.stepped, foot[n.to]);
				}
			}
			continue;
		}
		if (any_stepping) {
			continue;
		}
		const double drift = Vector3(foot[n.planted]).distance_to(ideals[i]);
		const double twist = std::abs(UtilityFunctions::angle_difference(as_double(foot[n.yaw]), p_yaw_angle));
		// The foot further from its spot steps first.
		Dictionary other = _feet[1 - i];
		const double other_drift = Vector3(other[n.planted]).distance_to(ideals[1 - i]);
		if (_step_cooldown > 0.0) {
			continue;
		}
		if ((drift > step_distance || twist > pony::deg_to_rad(step_yaw_degrees)) && drift >= other_drift) {
			foot[n.from] = foot[n.planted];
			const Vector3 travel = (ideals[i] - Vector3(foot[n.planted])).limit_length(1.0);
			foot[n.to] = _hip_speed > 0.05 ? ideals[i] + travel.normalized() * pony::minf(0.35, _hip_speed * 0.4) : ideals[i];
			foot[n.progress] = 0.0;
			foot[n.duration] = pony::lerpf(step_seconds, step_seconds * 0.6, clampf(_hip_speed / STEP_MAX_SPEED, 0.0, 1.0));
			any_stepping = true;
		}
	}
}

// _foot_position()
Vector3 AnonBodyNative::foot_position(int p_index) const {
	const Names &n = names();
	const Dictionary foot = _feet[p_index];
	const double progress = as_double(foot[n.progress]);
	if (progress >= 1.0) {
		return foot[n.planted];
	}
	const double t = UtilityFunctions::smoothstep(0.0, 1.0, progress);
	const double lift = UtilityFunctions::sin(Math_PI * progress) * step_height * model_scale;
	return Vector3(foot[n.from]).lerp(foot[n.to], t) + Vector3(0, 1, 0) * lift;
}

// _hand_sweep_clear()
bool AnonBodyNative::hand_sweep_clear(const Transform3D &p_previous, const Transform3D &p_resolved) {
	if (_sweep_shape.is_null() || _sweep_query.is_null()) {
		return false; // the script errors out here; run the slides instead
	}
	PhysicsDirectSpaceState3D *space = get_world_3d()->get_direct_space_state();
	const double reach = pony::maxf(.035 * double(p_previous.basis.get_column(0).length()) + .12 * double(p_previous.basis.get_column(2).length()),
			.035 * double(p_resolved.basis.get_column(0).length()) + .12 * double(p_resolved.basis.get_column(2).length()));
	_sweep_shape->set_radius(double(p_previous.origin.distance_to(p_resolved.origin)) * .5 + reach + .05);
	_sweep_query->set_shape(_sweep_shape);
	_sweep_query->set_collision_mask(PONY_HAND_CONTACT_LAYER);
	_sweep_query->set_transform(Transform3D(Basis(), (p_previous.origin + p_resolved.origin) * .5));
	return space->intersect_shape(_sweep_query, 1).is_empty();
}

// _hand_source(): false where the script returns null.
bool AnonBodyNative::hand_source(const Variant &p_side, Node3D *p_controller, Transform3D &r_out) {
	if (p_controller == nullptr) {
		return false;
	}
	Transform3D resolved = p_controller->get_global_transform();
	const Variant override_value = _hand_override.get(p_side, Variant());
	if (override_value.get_type() == Variant::TRANSFORM3D) {
		resolved = override_value;
	}
	if (!resolved.is_finite() || !is_inside_tree()) {
		r_out = resolved;
		return true;
	}
	const Transform3D previous = _head_hand_previous.get(p_side, resolved);
	if (_native_sweep_guard && hand_sweep_clear(previous, resolved)) {
		_head_hand_previous[p_side] = resolved;
		r_out = resolved;
		return true;
	}
	resolved = call(names().hand_slide, previous, resolved);
	_head_hand_previous[p_side] = resolved;
	r_out = resolved;
	return true;
}

// _run_fist()
double AnonBodyNative::run_fist() const {
	if (_motion.is_null()) {
		return 0.0;
	}
	const Names &n = names();
	const double amount = as_double(_motion->get(n.amount));
	if (amount <= 0.0) {
		return 0.0;
	}
	const Dictionary weights = _motion->call(n.weights);
	return RUN_FIST * amount * clampf(as_double(weights.get(n.jog, 0.0)) + as_double(weights.get(n.sprint, 0.0)), 0.0, 1.0);
}

// _update_fists()
void AnonBodyNative::update_fists(double p_delta) {
	Skeleton3D *skeleton = _ab_get__skeleton();
	if (skeleton == nullptr) {
		return;
	}
	const Names &n = names();
	const double run = run_fist();
	for (int s = 0; s < 2; s++) {
		const Variant &side = s == 0 ? n.left : n.right;
		Node3D *source = s == 0 ? _ab_get__left_hand() : _ab_get__right_hand();
		double grip_target = 0.0;
		double trigger_target = 0.0;
		const Variant grip_input = _grip_input[side];
		if (grip_input.get_type() != Variant::NIL) {
			grip_target = clampf(as_double(grip_input), 0.0, 1.0);
			trigger_target = grip_target;
		} else if (XRController3D *c = Object::cast_to<XRController3D>(source)) {
			grip_target = clampf(c->get_float(n.grip), 0.0, 1.0);
			trigger_target = clampf(c->get_float(n.trigger), 0.0, 1.0);
		}
		const Variant trigger_input = _trigger_input[side];
		if (trigger_input.get_type() != Variant::NIL) {
			trigger_target = clampf(as_double(trigger_input), 0.0, 1.0);
		}
		// Desktop running: fists, unless an action drives the index.
		if (trigger_input.get_type() == Variant::NIL) {
			grip_target = pony::maxf(grip_target, run);
			trigger_target = pony::maxf(trigger_target, run);
		}
		_grip[side] = UtilityFunctions::move_toward(as_double(_grip[side]), grip_target, p_delta / 0.08);
		_trigger[side] = UtilityFunctions::move_toward(as_double(_trigger[side]), trigger_target, p_delta / 0.08);
		const double grip = as_double(_grip[side]);
		const double trigger = as_double(_trigger[side]);
		// Settled hand: skip while the curl inputs are unchanged and the first finger still holds
		// the rotation written last time.
		const Array fingers = _finger_bones[side];
		const double key[5] = { grip, trigger, rest_curl, fist_angle, rest_splay };
		if (fingers.is_empty()) {
			continue;
		}
		const int32_t first_bone = int32_t(int64_t(Array(fingers[0])[0]));
		bool same_key = false;
		const Variant old_key = _fist_key[side];
		if (old_key.get_type() == Variant::PACKED_FLOAT64_ARRAY) {
			const PackedFloat64Array old = old_key;
			if (old.size() == 5) {
				const double *p = old.ptr();
				same_key = true;
				for (int k = 0; k < 5; k++) {
					if (p[k] != key[k]) {
						same_key = false;
						break;
					}
				}
			}
		}
		if (same_key && skeleton->get_bone_pose_rotation(first_bone) == Quaternion(_fist_first[side])) {
			continue;
		}
		PackedFloat64Array new_key;
		new_key.resize(5);
		for (int k = 0; k < 5; k++) {
			new_key.set(k, key[k]);
		}
		_fist_key[side] = new_key;
		for (int64_t e = 0; e < fingers.size(); e++) {
			const Array entry = fingers[e];
			const int32_t bone = int32_t(int64_t(entry[0]));
			// One set of fitted keys in anon_fingers.gd, shared with the
			// script fallback. Pulling just the trigger flexes only the index.
			if (entry.size() != 5) continue;
			const double amount = bool(entry[3]) ? trigger : grip;
			const double t = clampf(amount * fist_angle / 80., 0., 1.);
			constexpr double wrap_at = .55;
			const Vector3 wrap = entry[2];
			Vector3 angles;
			if (t >= wrap_at) {
				angles = wrap.lerp(Vector3(entry[4]), real_t((t - wrap_at) / (1. - wrap_at)));
			} else {
				const double flex = clampf(rest_curl / 14., 0., 1.5);
				const Vector3 relaxed = Vector3(entry[1]) * Vector3(flex, clampf(rest_splay / 4., 0., 1.7), flex);
				angles = relaxed.lerp(wrap, real_t(t / wrap_at));
			}
			const Basis pose = skeleton->get_bone_rest(bone).basis * Basis::from_euler(angles * real_t(Math_PI / 180.));
			skeleton->set_bone_pose_rotation(bone, pose.get_rotation_quaternion());
		}
		_fist_first[side] = skeleton->get_bone_pose_rotation(first_bone);
	}
}

// _process_step()
void AnonBodyNative::native_process_step(double p_delta) {
	const Names &n = names();
	// Every pass may move the IK targets or the animated base pose (valve_body_ik.gd replays).
	_ik_serial += 1;
	Skeleton3D *skeleton = _ab_get__skeleton();
	Node *ik = _ab_get__ik_node();
	if (ik == nullptr && skeleton != nullptr) {
		ik = skeleton->get_node_or_null(n.body_ik);
		_ab_set__ik_node(ik);
	}
	if (ik != nullptr) {
		ik->set(n.input_serial, _ik_replay ? _ik_serial : int64_t(-1));
	}
	Node3D *camera = _ab_get__camera();
	if (camera == nullptr) {
		return;
	}
	// A non-finite headset pose must not reach the IK targets.
	const Transform3D body = get_global_transform();
	if (!camera->get_global_transform().is_finite() || !body.is_finite()) {
		return;
	}
	const double floor_y = body.origin.y;
	const double eye_height = double(camera->get_global_position().y) - floor_y;
	if (_ab_get_desktop_pose_driver() != nullptr) {
		// Desktop height is a configured body measurement.
		if (standing_eye_height <= 0.0 && eye_height > 1.0) {
			standing_eye_height = eye_height;
			height_calibrated = true;
		}
		update_height(p_delta, eye_height);
	} else if (_ab_get_couch_rest_frame() == nullptr) {
		if (!_chosen_height_checked) {
			call(n.first_chosen_height);
		}
		update_height(p_delta, eye_height / tracking_scale());
	}
	const double scale = model_scale;
	Vector3 offset = head_offset;
	if (_ab_get_desktop_pose_driver() != nullptr) {
		offset.z -= desktop_body_forward;
	}
	const Transform3D head = camera->get_global_transform().translated_local(offset * scale);
	// A missing target: the script errors out of the pass at the same line.
	Node3D *head_target = _ab_get__head_target();
	if (head_target == nullptr) {
		return;
	}
	head_target->set_global_transform(Transform3D(head.basis * rest_facing(), head.origin));

	// Head-right stays defined when looking straight up/down.
	const Vector3 head_x = head.basis.get_column(0);
	const Vector3 right_flat(head_x.x, 0, head_x.z);
	if (right_flat.length_squared() > .16) {
		const double wanted_yaw = pony::engine_atan2(-right_flat.z, right_flat.x);
		if (!_yaw_initialized) {
			_body_yaw = wanted_yaw;
			_yaw_initialized = true;
		} else {
			_body_yaw = UtilityFunctions::lerp_angle(_body_yaw, wanted_yaw, 1.0 - pony::engine_exp(-p_delta / .12));
		}
	}
	const double yaw_angle = _body_yaw;
	const Basis facing = pony::basis_axis_angle(Vector3(0, 1, 0), yaw_angle);
	const Vector3 fwd = -facing.get_column(2);
	const Basis yaw = facing * rest_facing();
	// The spine cannot shorten: a low head slides the hips back by the spare length.
	const double spine = hip_drop * scale;
	const double hip_h = pony::maxf(double(head.origin.y) - spine, floor_y + 0.25 * scale);
	const double drop = double(head.origin.y) - hip_h;
	const double back = std::sqrt(pony::maxf(0.0, spine * spine - drop * drop));
	Vector3 hip = Vector3(head.origin.x, hip_h, head.origin.z) - fwd * (0.04 * scale + back);
	// At floor height head tilt estimates the recline, fading out well before standing.
	const double recline = 1.0 - UtilityFunctions::smoothstep(.45 * scale, .85 * scale, eye_height);
	const Vector3 head_up = head.basis.get_column(1).normalized();
	const Vector3 tilted_hip = head.origin - head_up * spine - fwd * .04 * scale;
	hip = hip.lerp(tilted_hip, recline);
	const Vector3 spine_up = (head.origin - hip).normalized();
	const Basis tilt = Basis(pony::shortest_arc(Vector3(0, 1, 0), spine_up));
	Node3D *hip_target = _ab_get__hip_target();
	if (hip_target == nullptr) {
		return;
	}
	hip_target->set_global_transform(Transform3D(tilt * yaw, hip));

	// Sitting: head well below standing for a moment. Legs shrink away.
	const bool low = standing_eye_height > 0.0 && eye_height < standing_eye_height * tracking_scale() * SEATED_FRACTION;
	_low_seconds = low ? _low_seconds + p_delta : 0.0;
	seated = force_seated || _low_seconds >= seated_delay;
	SkeletonModifier3D *leg_hide = _ab_get__leg_hide();
	if (leg_hide != nullptr) {
		// Animated desktop legs sit and crouch properly, so they stay visible (anon_motion.gd).
		const bool animated_legs = _motion.is_valid() && as_double(_motion->get(n.amount)) > .5;
		const double target = seated && _ab_get_couch_rest_frame() == nullptr && !animated_legs ? 1.0 : 0.0;
		leg_hide->set_influence(UtilityFunctions::move_toward(leg_hide->get_influence(), target, p_delta / 0.25));
	}

	// Feet: ideal spots under the hips, reached by alternating steps.
	const Vector3 hip_flat(head.origin.x, floor_y, head.origin.z);
	if (_last_hip.is_finite()) {
		_hip_speed = pony::lerpf(_hip_speed, double(hip_flat.distance_to(_last_hip)) / pony::maxf(p_delta, 0.0001), 0.3);
	}
	_last_hip = hip_flat;
	const Vector3 right_dir = facing.get_column(0);
	if (wing_flight.is_valid() && bool(wing_flight->get(n.active))) {
		// Relaxed airborne legs: no invented planted steps or footstep sounds.
		for (int i = 0; i < 2 && i < _feet.size(); i++) {
			Dictionary foot = _feet[i];
			foot[n.planted] = hip_flat + right_dir * (i == 0 ? -1.0 : 1.0) * feet_spread * scale - fwd * 0.08 * scale + Vector3(0, 1, 0) * 0.09 * scale;
			foot[n.progress] = 1.0;
			foot[n.yaw] = yaw_angle;
		}
	} else {
		step_feet(p_delta, hip_flat, right_dir * feet_spread * scale, yaw_angle);
	}
	Node3D *left_foot = _ab_get__left_foot();
	Node3D *right_foot = _ab_get__right_foot();
	if (_feet.size() < 2 || left_foot == nullptr || right_foot == nullptr) {
		return;
	}
	left_foot->set_global_transform(Transform3D(pony::basis_axis_angle(Vector3(0, 1, 0), as_double(Dictionary(_feet[0])[n.yaw])) * rest_facing(), foot_position(0)));
	right_foot->set_global_transform(Transform3D(pony::basis_axis_angle(Vector3(0, 1, 0), as_double(Dictionary(_feet[1])[n.yaw])) * rest_facing(), foot_position(1)));

	if (_ab_get_desktop_pose_driver() != nullptr) {
		call(n.apply_desktop_motion, p_delta, hip_flat, yaw_angle, scale);
	}
	if (_ab_get_couch_rest_frame() != nullptr) {
		call(n.apply_couch_targets, head, scale);
	}
	if (Node3D *driver = _ab_get_desktop_pose_driver()) {
		driver->call(n.apply_torso_pose, _ab_get__hip_target(), facing);
	}

	Transform3D left_source;
	Transform3D right_source;
	const bool has_left = hand_source(n.left, _ab_get__left_hand(), left_source);
	const bool has_right = hand_source(n.right, _ab_get__right_hand(), right_source);
	if (has_left && left_source.is_finite()) {
		if (Node3D *target = _ab_get__left_target()) {
			target->set_global_transform(left_source * left_hand_offset);
		}
	}
	if (has_right && right_source.is_finite()) {
		if (Node3D *target = _ab_get__right_target()) {
			target->set_global_transform(right_source * right_hand_offset);
		}
	}
	update_fists(p_delta);
}

void AnonBodyNative::native_update_fists(double p_delta) {
	update_fists(p_delta);
}

void AnonBodyNative::native_update_height(double p_delta, double p_eye_height) {
	update_height(p_delta, p_eye_height);
}

Variant AnonBodyNative::native_hand_source(const Variant &p_side, Object *p_controller) {
	Transform3D out;
	if (!hand_source(p_side, Object::cast_to<Node3D>(p_controller), out)) {
		return Variant();
	}
	return out;
}

void AnonBodyNative::native_bind_interaction_hands(const Dictionary &p_bones, const Dictionary &p_capture) {
	hand_capture.clear();
	const Array sides = p_bones.keys();
	for (int64_t s = 0; s < sides.size(); s++) {
		const Array ids = p_bones[sides[s]];
		const Variant poses = p_capture.get(sides[s], Variant());
		if (ids.size() != 6 || poses.get_type() != Variant::ARRAY) {
			continue;
		}
		HandCapture capture;
		for (int k = 0; k < 6; k++) {
			capture.ids[k] = int32_t(int64_t(ids[k]));
		}
		capture.poses = poses;
		hand_capture.push_back(capture);
	}
}

// _cache_interaction_hands(), FRAME_TRIM path.
void AnonBodyNative::native_cache_interaction_hands() {
	const Names &n = names();
	// Read after skinning modifiers, before Godot restores the pre-IK pose. Skeleton updates
	// already queued at scene removal can still emit this signal.
	Skeleton3D *skeleton = _ab_get__skeleton();
	if (!is_inside_tree() || skeleton == nullptr || !skeleton->is_inside_tree()) {
		Dictionary hands = get(n.interaction_hands);
		hands.clear();
		_hand_capture_pending = false;
		return;
	}
	_hand_capture_skeleton = skeleton->get_global_transform();
	for (HandCapture &capture : hand_capture) {
		for (int k = 0; k < 6; k++) {
			capture.poses[k] = skeleton->get_bone_global_pose(capture.ids[k]);
		}
	}
	_hand_capture_pending = true;
	emit_signal(n.interaction_hands_updated);
}

#define AB_BIND(m, vtype, usage)                                                         \
	ClassDB::bind_method(D_METHOD("_ab_set_" #m, "value"), &AnonBodyNative::_ab_set_##m); \
	ClassDB::bind_method(D_METHOD("_ab_get_" #m), &AnonBodyNative::_ab_get_##m);          \
	ADD_PROPERTY(PropertyInfo(vtype, #m, PROPERTY_HINT_NONE, "", usage), "_ab_set_" #m, "_ab_get_" #m);

#define AB_BIND_OBJECT(m, cls)                                                           \
	ClassDB::bind_method(D_METHOD("_ab_set_" #m, "value"), &AnonBodyNative::_ab_set_##m); \
	ClassDB::bind_method(D_METHOD("_ab_get_" #m), &AnonBodyNative::_ab_get_##m);          \
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, #m, PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE, cls), "_ab_set_" #m, "_ab_get_" #m);

#define AB_BIND_NODE(m, cls)                                                             \
	ClassDB::bind_method(D_METHOD("_ab_set_" #m, "value"), &AnonBodyNative::_ab_set_##m); \
	ClassDB::bind_method(D_METHOD("_ab_get_" #m), &AnonBodyNative::_ab_get_##m);          \
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, #m, PROPERTY_HINT_NODE_TYPE, cls, PROPERTY_USAGE_NONE, cls), "_ab_set_" #m, "_ab_get_" #m);

void AnonBodyNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("native_process_step", "delta"), &AnonBodyNative::native_process_step);
	ClassDB::bind_method(D_METHOD("native_cache_interaction_hands"), &AnonBodyNative::native_cache_interaction_hands);
	ClassDB::bind_method(D_METHOD("native_bind_interaction_hands", "bones", "capture"), &AnonBodyNative::native_bind_interaction_hands);
	ClassDB::bind_method(D_METHOD("native_update_fists", "delta"), &AnonBodyNative::native_update_fists);
	ClassDB::bind_method(D_METHOD("native_update_height", "delta", "eye_height"), &AnonBodyNative::native_update_height);
	ClassDB::bind_method(D_METHOD("native_hand_source", "side", "controller"), &AnonBodyNative::native_hand_source);

	// Were @export.
	AB_BIND(head_offset, Variant::VECTOR3, PROPERTY_USAGE_DEFAULT)
	AB_BIND(desktop_body_forward, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(hip_drop, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(feet_spread, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(left_hand_offset, Variant::TRANSFORM3D, PROPERTY_USAGE_DEFAULT)
	AB_BIND(right_hand_offset, Variant::TRANSFORM3D, PROPERTY_USAGE_DEFAULT)
	AB_BIND(seated_delay, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(step_distance, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(min_step_interval, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(step_yaw_degrees, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(step_seconds, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(step_height, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(fist_angle, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(rest_curl, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)
	AB_BIND(rest_splay, Variant::FLOAT, PROPERTY_USAGE_DEFAULT)

	// Were plain script variables: not stored, not copied by duplicate().
	AB_BIND(standing_eye_height, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(seated, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND(force_seated, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND_NODE(couch_rest_frame, "Node3D")
	AB_BIND(model_scale, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND_NODE(_camera, "Node3D")
	AB_BIND_NODE(_left_hand, "Node3D")
	AB_BIND_NODE(_right_hand, "Node3D")
	AB_BIND(_tall_seconds, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_tall_height, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_low_seconds, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND_NODE(_leg_hide, "SkeletonModifier3D")
	AB_BIND_NODE(_model, "Node3D")
	AB_BIND(_last_hip, Variant::VECTOR3, PROPERTY_USAGE_NONE)
	AB_BIND(_hip_speed, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_feet, Variant::ARRAY, PROPERTY_USAGE_NONE)
	AB_BIND_OBJECT(wing_flight, "RefCounted")
	AB_BIND(_hand_override, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_grip, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_trigger, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_grip_input, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_trigger_input, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND_NODE(_skeleton, "Skeleton3D")
	AB_BIND(_finger_bones, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_fist_key, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_fist_first, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND(_glide_travel, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_body_yaw, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_yaw_initialized, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND_NODE(desktop_pose_driver, "Node3D")
	AB_BIND_NODE(_head_target, "Node3D")
	AB_BIND_NODE(_hip_target, "Node3D")
	AB_BIND_NODE(_left_target, "Node3D")
	AB_BIND_NODE(_right_target, "Node3D")
	AB_BIND_NODE(_left_foot, "Node3D")
	AB_BIND_NODE(_right_foot, "Node3D")
	AB_BIND(_step_cooldown, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_head_hand_previous, Variant::DICTIONARY, PROPERTY_USAGE_NONE)
	AB_BIND_OBJECT(_sweep_shape, "SphereShape3D")
	AB_BIND_OBJECT(_sweep_query, "PhysicsShapeQueryParameters3D")
	AB_BIND(_hand_capture_skeleton, Variant::TRANSFORM3D, PROPERTY_USAGE_NONE)
	AB_BIND(_hand_capture_pending, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND(_ik_serial, Variant::INT, PROPERTY_USAGE_NONE)
	AB_BIND_NODE(_ik_node, "Node")
	AB_BIND(_ik_replay, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND_OBJECT(_motion, "RefCounted")
	AB_BIND(_calib_hold, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(height_calibrated, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND(_calibration_remaining, Variant::FLOAT, PROPERTY_USAGE_NONE)
	AB_BIND(_chosen_height_checked, Variant::BOOL, PROPERTY_USAGE_NONE)
	AB_BIND(_native_sweep_guard, Variant::BOOL, PROPERTY_USAGE_NONE)

}

#undef AB_BIND
#undef AB_BIND_OBJECT
#undef AB_BIND_NODE
