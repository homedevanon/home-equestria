// Native base of world/characters/locomotion/pony_locomotion.gd (locomotion_core port 2026-12-07).
//
// The crowd batch (pony_crowd_batch_native.cpp) and the clip step (pony_clip_step_native.cpp) read and
// write about 75 pony members a step. Before, each was a script variable and each read or write was
// one Object::get/set by name (a Variant crossing). The members those two touch on every step now live
// here as C++ fields, exposed as properties under the SAME names, so scripts, mods, tools and get/set
// by name keep working. The batch and the clip step read the fields directly.
//
// Only members the native side touches every step moved. Members that scripts read far more often
// than the native side (actual_speed, body_scale, state, phase, _held, _blend, _desired), every object
// member and the packed arrays (clip_head_from/to) stay script variables: a script read of a native
// property costs about as much as a native read of a script variable.
//
// Setters keep the script setters' side effects: sim_tier, sim_phase and far_logic_divisor call
// _simcore_publish_navigator_cadence() when the value changes; motion_paused and coarse_motion call
// _clock_wake() on every write. Property usage is NONE: like script variables they are not stored in
// scenes and not shown in the inspector.
#pragma once

#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cmath>
#include <cstdint>

namespace godot {

// A plain field with its bound accessors (core_set_<name> / core_get_<name>: no clash with script
// methods such as pony_locomotion.gd set_sim_tier()).
#define PLC_FIELD(type, name, init) \
public: \
	type name = init; \
	void set_##name(type p_value) { name = p_value; } \
	type get_##name() const { return name; }

class PonyLocomotionCore : public CharacterBody3D {
	GDCLASS(PonyLocomotionCore, CharacterBody3D)

	void publish_navigator_cadence();
	void clock_wake();

protected:
	static void _bind_methods();

public:
	// --- Crowd batch (fast_body, clock_after_step). ---
	PLC_FIELD(bool, clock_asleep, false) // _clock_asleep
	PLC_FIELD(int64_t, clock_next, 0) // _clock_next
	PLC_FIELD(bool, clock_coarse, false) // _clock_coarse
	PLC_FIELD(bool, clock_woke, false) // _clock_woke
	PLC_FIELD(bool, clock_gate, false) // _clock_gate
	PLC_FIELD(int64_t, clock_phase, 0) // _clock_phase
	PLC_FIELD(int64_t, clock_far_tick, 0) // _clock_far_tick
	PLC_FIELD(int64_t, clock_far_logic, 0) // _clock_far_logic
	PLC_FIELD(bool, rig_rest_affection, false) // _rig_rest_affection
	PLC_FIELD(double, far_tick_delta, 0.0) // _far_tick_delta
	PLC_FIELD(double, coarse_motion_delta, 0.0) // _coarse_motion_delta
	PLC_FIELD(double, offbeat_hold, 0.0) // _offbeat_hold
	PLC_FIELD(double, watch_delta, 0.0) // _watch_delta
	PLC_FIELD(double, logic_delta, 0.0) // _logic_delta
	PLC_FIELD(int64_t, logic_steps, 0) // _logic_steps
	PLC_FIELD(int64_t, tick, 0) // _tick
	PLC_FIELD(double, posture_delta, 0.0) // _posture_delta
	PLC_FIELD(int64_t, far_tick_divisor, 1)
	PLC_FIELD(int64_t, hero_divisor, 1)
	PLC_FIELD(int64_t, detail_divisor, 1)
	PLC_FIELD(String, interaction, String()) // _interaction
	PLC_FIELD(double, mixer_hold, 0.0) // _mixer_hold
	PLC_FIELD(double, clip_blend, 1.0) // _clip_blend
	PLC_FIELD(bool, single_step, false)
	PLC_FIELD(bool, rest_frozen, false) // _rest_frozen
	// --- Clip step: step(). ---
	PLC_FIELD(double, clip_age, 0.0) // _clip_age
	PLC_FIELD(bool, clip_blocked, false) // _clip_blocked
	PLC_FIELD(double, clip_wanted, 0.0) // _clip_wanted
	PLC_FIELD(double, command_speed, 0.0) // _command_speed
	PLC_FIELD(double, yaw_rate, 0.0) // _yaw_rate
	PLC_FIELD(bool, nav_motion, false) // _nav_motion
	PLC_FIELD(int64_t, nav_frame, -1) // _nav_frame
	PLC_FIELD(int64_t, nav_mode, 0) // _nav_mode (NAV_MODE_STOP)
	PLC_FIELD(double, nav_yaw_rate, 0.0) // _nav_yaw_rate
	PLC_FIELD(double, nav_speed, 0.0) // _nav_speed
	PLC_FIELD(double, steer_turn_rate, 1.8)
	PLC_FIELD(double, nav_executed_speed, 0.0)
	PLC_FIELD(double, nav_executed_yaw_rate, 0.0)
	PLC_FIELD(bool, backing, false)
	PLC_FIELD(double, clip_yaw, 0.0) // _clip_yaw
	PLC_FIELD(Vector3, face_direction, Vector3()) // _face_direction
	PLC_FIELD(double, collision_cooldown, 0.0) // _collision_cooldown
	PLC_FIELD(double, face_turn_rate, 0.45)
	PLC_FIELD(double, clip_floor, NAN) // _clip_floor
	PLC_FIELD(Vector3, clip_floor_at, Vector3()) // _clip_floor_at
	PLC_FIELD(double, clip_pitch_target, 0.0) // _clip_pitch_target
	PLC_FIELD(bool, posture_pivot_settled, false) // _posture_pivot_settled
	PLC_FIELD(bool, clip_pivot_settled, false) // _clip_pivot_settled
	PLC_FIELD(double, clip_pitch, 0.0) // _clip_pitch
	PLC_FIELD(Transform3D, clip_from, Transform3D()) // _clip_from
	PLC_FIELD(Vector3, ground_velocity, Vector3()) // _ground_velocity
	PLC_FIELD(Vector3, previous_horizontal_velocity, Vector3()) // _previous_horizontal_velocity
	PLC_FIELD(bool, clip_refresh, false) // _clip_refresh
	PLC_FIELD(bool, clip_static, false) // _clip_static
	PLC_FIELD(double, clip_blend_end, 0.0) // _clip_blend_end
	PLC_FIELD(double, clip_advance_delta, 0.0) // _clip_advance_delta
	PLC_FIELD(String, clip_gait, String()) // _clip_gait
	PLC_FIELD(bool, clip_pose_deferred, false) // _clip_pose_deferred
	// --- Clip step: logic(). ---
	PLC_FIELD(double, nav_speed_scale, 1.0)
	PLC_FIELD(double, nav_gait_speed, 0.0) // _nav_gait_speed
	PLC_FIELD(int64_t, nav_refusal, 0) // NAV_REFUSAL_NONE
	PLC_FIELD(Vector3, nav_wall_normal, Vector3())
	PLC_FIELD(bool, clip_ahead_certified, false) // _clip_ahead_certified
	PLC_FIELD(int64_t, clip_ahead_skips, 0) // _clip_ahead_skips
	PLC_FIELD(Vector3, clip_ahead_from, Vector3()) // _clip_ahead_from
	PLC_FIELD(Vector3, clip_ahead_dir, Vector3()) // _clip_ahead_dir
	PLC_FIELD(double, clip_ahead_reach, 0.0) // _clip_ahead_reach
	PLC_FIELD(int64_t, clip_probe_logic, 0) // _clip_probe_logic
	PLC_FIELD(bool, clip_floor_from_ray, false) // _clip_floor_from_ray
	PLC_FIELD(int64_t, clip_floor_keep, 0) // _clip_floor_keep
	PLC_FIELD(double, clip_floor_yaw, 0.0) // _clip_floor_yaw
	PLC_FIELD(double, clip_gait_hold, 0.0) // _clip_gait_hold
	PLC_FIELD(double, clip_enter_phase, 0.0) // _clip_enter_phase

public:
	// Members with script setters (same side effects, same order).
	int64_t sim_tier = 0; // SimTier.HERO
	int64_t sim_phase = 0;
	int64_t far_logic_divisor = 3; // LOGIC_DIVISOR
	bool motion_paused = false;
	bool coarse_motion = false;
	// _clip_native: this pony's PonyClipStepNative (held like the script variable held it).
	Variant clip_native;

	void set_sim_tier(int64_t p_value);
	int64_t get_sim_tier() const { return sim_tier; }
	void set_sim_phase(int64_t p_value);
	int64_t get_sim_phase() const { return sim_phase; }
	void set_far_logic_divisor(int64_t p_value);
	int64_t get_far_logic_divisor() const { return far_logic_divisor; }
	void set_motion_paused(bool p_value);
	bool get_motion_paused() const { return motion_paused; }
	void set_coarse_motion(bool p_value);
	bool get_coarse_motion() const { return coarse_motion; }
	void set_clip_native(const Variant &p_value) { clip_native = p_value; }
	// Typed getter: scripts infer `_clip_native` as Object, as the script variable was declared.
	Object *get_clip_native() const { return clip_native.get_validated_object(); }
};

#undef PLC_FIELD

// A pony as the crowd batch and the clip step see her: her fields read directly when she is a
// PonyLocomotionCore and the caller's core_fields switch is on, else by name (Object::get/set, the
// path before this port: a pony script that still declares these members as its own variables, a
// stale compat pack, or `--core-fields=off`). Both paths read and write the same values.
struct PonyFields {
	template <typename T>
	struct Same {
		typedef T type;
	};

	Object *object = nullptr;
	PonyLocomotionCore *core = nullptr;

	PonyFields() {}
	PonyFields(Object *p_object, bool p_core_fields) :
			object(p_object), core(p_core_fields ? Object::cast_to<PonyLocomotionCore>(p_object) : nullptr) {}

	template <typename T>
	T get(T PonyLocomotionCore::*p_field, const StringName &p_name) const {
		if (core != nullptr) {
			return core->*p_field;
		}
		return static_cast<T>(object->get(p_name));
	}
	template <typename T>
	void set(T PonyLocomotionCore::*p_field, const StringName &p_name, const typename Same<T>::type &p_value) const {
		if (core != nullptr) {
			core->*p_field = p_value;
		} else {
			object->set(p_name, p_value);
		}
	}
	template <typename T>
	void add(T PonyLocomotionCore::*p_field, const StringName &p_name, const typename Same<T>::type &p_value) const {
		if (core != nullptr) {
			core->*p_field = core->*p_field + p_value;
		} else {
			object->set(p_name, static_cast<T>(object->get(p_name)) + p_value);
		}
	}
};

// Field access by the field's own name; `names()` must hold a StringName of the same name.
#define CORE_GET(f, field) (f).get(&PonyLocomotionCore::field, names().field)
#define CORE_SET(f, field, value) (f).set(&PonyLocomotionCore::field, names().field, value)
#define CORE_ADD(f, field, value) (f).add(&PonyLocomotionCore::field, names().field, value)

} // namespace godot
