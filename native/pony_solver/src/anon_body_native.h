// Native base of the player's Anon body (player/anon_body.gd), unit player_body, 2026-12-07.
//
// Same form as body_modifiers_native.h: the script keeps its path and extends AnonBodyNative. The
// members the per-tick pass reads and writes live here as properties under the script's old names,
// so get/set by name, `"x" in avatar`, tests and mods keep working. The script keeps its old bodies
// (_script_process_step, _script_cache_interaction_hands and the helpers they call) behind its
// NATIVE_BODY switch.
//
// native_process_step() is the script's _process_step(), with _update_height(),
// _check_grip_calibration(), _tracking_scale(), _step_feet(), _foot_position(), _hand_source() (and
// its _hand_sweep_clear()), _update_fists() and _run_fist() done here. These stay in the script and
// are called by name, each only on its own (rare or desktop-only) path: _calibration_tick() (while
// a height calibration counts down), begin_height_calibration(), _first_chosen_height() (once),
// _apply_desktop_motion(), _apply_couch_targets(), the driver's apply_torso_pose(), _hand_slide()
// (the five collide-and-slides of a hand near a pony) and the motion's weights() (while it runs).
//
// native_cache_interaction_hands() is the FRAME_TRIM path of _cache_interaction_hands(): it copies
// the six bone poses per hand into the script's own _hand_capture arrays (bound once by
// native_bind_interaction_hands() in _ready), so _resolve_interaction_hands() is unchanged.
#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/physics_shape_query_parameters3d.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/classes/skeleton_modifier3d.hpp>
#include <godot_cpp/classes/sphere_shape3d.hpp>
#include <godot_cpp/core/object_id.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cmath>
#include <cstdint>
#include <vector>

namespace godot {

// Plain value property: member, setter and getter.
#define AB_VALUE(T, m, init)                     \
	T m = init;                                  \
                                                 \
public:                                          \
	void _ab_set_##m(T p_value) { m = p_value; } \
	T _ab_get_##m() const { return m; }          \
                                                 \
private:

// Shared (reference) or composite value property: Dictionary, Array, Transform3D.
#define AB_REF(T, m)                                    \
	T m;                                                \
                                                        \
public:                                                 \
	void _ab_set_##m(const T &p_value) { m = p_value; } \
	T _ab_get_##m() const { return m; }                 \
                                                        \
private:

// Node property held by id: a freed node reads back as null.
#define AB_NODE(C, m)                                                                                        \
	ObjectID m##_id;                                                                                         \
                                                                                                             \
public:                                                                                                      \
	void _ab_set_##m(Object *p_value) {                                                                      \
		C *node = Object::cast_to<C>(p_value);                                                               \
		m##_id = node != nullptr ? ObjectID(node->get_instance_id()) : ObjectID();                           \
	}                                                                                                        \
	C *_ab_get_##m() const {                                                                                 \
		return m##_id.is_valid() ? Object::cast_to<C>(ObjectDB::get_instance(uint64_t(m##_id))) : nullptr; \
	}                                                                                                        \
                                                                                                             \
private:

// Ref property.
#define AB_RES(C, m)                                         \
	Ref<C> m;                                                \
                                                             \
public:                                                      \
	void _ab_set_##m(const Ref<C> &p_value) { m = p_value; } \
	Ref<C> _ab_get_##m() const { return m; }                 \
                                                             \
private:

class AnonBodyNative : public Node3D {
	GDCLASS(AnonBodyNative, Node3D)

	// Exported tunables (were @export in the script; same defaults).
	AB_VALUE(Vector3, head_offset, Vector3(0, -0.089, 0.083))
	AB_VALUE(double, desktop_body_forward, 0.05)
	AB_VALUE(double, hip_drop, 0.652)
	AB_VALUE(double, feet_spread, 0.11)
	AB_REF(Transform3D, left_hand_offset)
	AB_REF(Transform3D, right_hand_offset)
	AB_VALUE(double, seated_delay, 0.4)
	AB_VALUE(double, step_distance, 0.32)
	AB_VALUE(double, min_step_interval, 0.2)
	AB_VALUE(double, step_yaw_degrees, 64.0)
	AB_VALUE(double, step_seconds, 0.28)
	AB_VALUE(double, step_height, 0.05)
	AB_VALUE(double, fist_angle, 80.0)
	AB_VALUE(double, rest_curl, 14.0)
	AB_VALUE(double, rest_splay, 4.0)

	// Script variables the per-tick pass reads or writes.
	AB_VALUE(double, standing_eye_height, 0.0)
	AB_VALUE(bool, seated, false)
	AB_VALUE(bool, force_seated, false)
	AB_NODE(Node3D, couch_rest_frame)
	AB_VALUE(double, model_scale, 1.0)
	AB_NODE(Node3D, _camera)
	AB_NODE(Node3D, _left_hand)
	AB_NODE(Node3D, _right_hand)
	AB_VALUE(double, _tall_seconds, 0.0)
	AB_VALUE(double, _tall_height, 0.0)
	AB_VALUE(double, _low_seconds, 0.0)
	AB_NODE(SkeletonModifier3D, _leg_hide)
	AB_NODE(Node3D, _model)
	AB_REF(Vector3, _last_hip)
	AB_VALUE(double, _hip_speed, 0.0)
	AB_REF(Array, _feet)
	AB_RES(RefCounted, wing_flight)
	AB_REF(Dictionary, _hand_override)
	AB_REF(Dictionary, _grip)
	AB_REF(Dictionary, _trigger)
	AB_REF(Dictionary, _grip_input)
	AB_REF(Dictionary, _trigger_input)
	AB_NODE(Skeleton3D, _skeleton)
	AB_REF(Dictionary, _finger_bones)
	AB_REF(Dictionary, _fist_key)
	AB_REF(Dictionary, _fist_first)
	AB_VALUE(double, _glide_travel, 0.0)
	AB_VALUE(double, _body_yaw, 0.0)
	AB_VALUE(bool, _yaw_initialized, false)
	AB_NODE(Node3D, desktop_pose_driver)
	AB_NODE(Node3D, _head_target)
	AB_NODE(Node3D, _hip_target)
	AB_NODE(Node3D, _left_target)
	AB_NODE(Node3D, _right_target)
	AB_NODE(Node3D, _left_foot)
	AB_NODE(Node3D, _right_foot)
	AB_VALUE(double, _step_cooldown, 0.0)
	AB_REF(Dictionary, _head_hand_previous)
	AB_RES(SphereShape3D, _sweep_shape)
	AB_RES(PhysicsShapeQueryParameters3D, _sweep_query)
	AB_REF(Transform3D, _hand_capture_skeleton)
	AB_VALUE(bool, _hand_capture_pending, false)
	AB_VALUE(int64_t, _ik_serial, 0)
	AB_NODE(Node, _ik_node)
	AB_VALUE(bool, _ik_replay, false)
	AB_RES(RefCounted, _motion)
	AB_VALUE(double, _calib_hold, 0.0)
	AB_VALUE(bool, height_calibrated, false)
	AB_VALUE(double, _calibration_remaining, 0.0)
	AB_VALUE(bool, _chosen_height_checked, false)
	// The script's HAND_SWEEP_GUARD, copied in by its _init().
	AB_VALUE(bool, _native_sweep_guard, true)

	// FRAME_TRIM capture: per hand, in the script's _interaction_bones order, its six bone ids and
	// the script's own _hand_capture[side] array (shared, written in place).
	struct HandCapture {
		int32_t ids[6] = { -1, -1, -1, -1, -1, -1 };
		Array poses;
	};
	std::vector<HandCapture> hand_capture;

	void update_height(double p_delta, double p_eye_height);
	void check_grip_calibration(double p_delta);
	double tracking_scale() const;
	void step_feet(double p_delta, const Vector3 &p_hip_flat, const Vector3 &p_spread, double p_yaw_angle);
	Vector3 foot_position(int p_index) const;
	bool hand_source(const Variant &p_side, Node3D *p_controller, Transform3D &r_out);
	bool hand_sweep_clear(const Transform3D &p_previous, const Transform3D &p_resolved);
	double run_fist() const;
	void update_fists(double p_delta);

protected:
	static void _bind_methods();

public:
	AnonBodyNative();

	void native_process_step(double p_delta);
	void native_cache_interaction_hands();
	void native_bind_interaction_hands(const Dictionary &p_bones, const Dictionary &p_capture);
	// The script's _update_fists(), _update_height() and _hand_source() call these when NATIVE_BODY
	// is true, so tests that call those script functions run the shipped native code.
	void native_update_fists(double p_delta);
	void native_update_height(double p_delta, double p_eye_height);
	Variant native_hand_source(const Variant &p_side, Object *p_controller);
};

#undef AB_VALUE
#undef AB_REF
#undef AB_NODE
#undef AB_RES

} // namespace godot
