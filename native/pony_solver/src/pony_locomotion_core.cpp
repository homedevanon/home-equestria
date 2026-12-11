// Native base of pony_locomotion.gd. See pony_locomotion_core.h.
#include "pony_locomotion_core.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/string_name.hpp>

namespace godot {

#define PLC_BIND(cname, pname, vtype) \
	ClassDB::bind_method(D_METHOD("core_set_" #cname, "value"), &PonyLocomotionCore::set_##cname); \
	ClassDB::bind_method(D_METHOD("core_get_" #cname), &PonyLocomotionCore::get_##cname); \
	ADD_PROPERTY(PropertyInfo(Variant::vtype, pname, PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "core_set_" #cname, "core_get_" #cname)

void PonyLocomotionCore::_bind_methods() {
	PLC_BIND(clock_asleep, "_clock_asleep", BOOL);
	PLC_BIND(clock_next, "_clock_next", INT);
	PLC_BIND(clock_coarse, "_clock_coarse", BOOL);
	PLC_BIND(clock_woke, "_clock_woke", BOOL);
	PLC_BIND(clock_gate, "_clock_gate", BOOL);
	PLC_BIND(clock_phase, "_clock_phase", INT);
	PLC_BIND(clock_far_tick, "_clock_far_tick", INT);
	PLC_BIND(clock_far_logic, "_clock_far_logic", INT);
	PLC_BIND(rig_rest_affection, "_rig_rest_affection", BOOL);
	PLC_BIND(far_tick_delta, "_far_tick_delta", FLOAT);
	PLC_BIND(coarse_motion_delta, "_coarse_motion_delta", FLOAT);
	PLC_BIND(offbeat_hold, "_offbeat_hold", FLOAT);
	PLC_BIND(watch_delta, "_watch_delta", FLOAT);
	PLC_BIND(logic_delta, "_logic_delta", FLOAT);
	PLC_BIND(logic_steps, "_logic_steps", INT);
	PLC_BIND(tick, "_tick", INT);
	PLC_BIND(posture_delta, "_posture_delta", FLOAT);
	PLC_BIND(far_tick_divisor, "far_tick_divisor", INT);
	PLC_BIND(hero_divisor, "hero_divisor", INT);
	PLC_BIND(detail_divisor, "detail_divisor", INT);
	PLC_BIND(interaction, "_interaction", STRING);
	PLC_BIND(mixer_hold, "_mixer_hold", FLOAT);
	PLC_BIND(clip_blend, "_clip_blend", FLOAT);
	PLC_BIND(single_step, "single_step", BOOL);
	PLC_BIND(rest_frozen, "_rest_frozen", BOOL);
	PLC_BIND(clip_age, "_clip_age", FLOAT);
	PLC_BIND(clip_blocked, "_clip_blocked", BOOL);
	PLC_BIND(clip_wanted, "_clip_wanted", FLOAT);
	PLC_BIND(command_speed, "_command_speed", FLOAT);
	PLC_BIND(yaw_rate, "_yaw_rate", FLOAT);
	PLC_BIND(nav_motion, "_nav_motion", BOOL);
	PLC_BIND(nav_frame, "_nav_frame", INT);
	PLC_BIND(nav_mode, "_nav_mode", INT);
	PLC_BIND(nav_yaw_rate, "_nav_yaw_rate", FLOAT);
	PLC_BIND(nav_speed, "_nav_speed", FLOAT);
	PLC_BIND(steer_turn_rate, "steer_turn_rate", FLOAT);
	PLC_BIND(nav_executed_speed, "nav_executed_speed", FLOAT);
	PLC_BIND(nav_executed_yaw_rate, "nav_executed_yaw_rate", FLOAT);
	PLC_BIND(backing, "backing", BOOL);
	PLC_BIND(clip_yaw, "_clip_yaw", FLOAT);
	PLC_BIND(face_direction, "_face_direction", VECTOR3);
	PLC_BIND(collision_cooldown, "_collision_cooldown", FLOAT);
	PLC_BIND(face_turn_rate, "face_turn_rate", FLOAT);
	PLC_BIND(clip_floor, "_clip_floor", FLOAT);
	PLC_BIND(clip_floor_at, "_clip_floor_at", VECTOR3);
	PLC_BIND(clip_pitch_target, "_clip_pitch_target", FLOAT);
	PLC_BIND(posture_pivot_settled, "_posture_pivot_settled", BOOL);
	PLC_BIND(clip_pivot_settled, "_clip_pivot_settled", BOOL);
	PLC_BIND(clip_pitch, "_clip_pitch", FLOAT);
	PLC_BIND(clip_from, "_clip_from", TRANSFORM3D);
	PLC_BIND(ground_velocity, "_ground_velocity", VECTOR3);
	PLC_BIND(previous_horizontal_velocity, "_previous_horizontal_velocity", VECTOR3);
	PLC_BIND(clip_refresh, "_clip_refresh", BOOL);
	PLC_BIND(clip_static, "_clip_static", BOOL);
	PLC_BIND(clip_blend_end, "_clip_blend_end", FLOAT);
	PLC_BIND(clip_advance_delta, "_clip_advance_delta", FLOAT);
	PLC_BIND(clip_gait, "_clip_gait", STRING);
	PLC_BIND(clip_pose_deferred, "_clip_pose_deferred", BOOL);
	PLC_BIND(nav_speed_scale, "nav_speed_scale", FLOAT);
	PLC_BIND(nav_gait_speed, "_nav_gait_speed", FLOAT);
	PLC_BIND(nav_refusal, "nav_refusal", INT);
	PLC_BIND(nav_wall_normal, "nav_wall_normal", VECTOR3);
	PLC_BIND(clip_ahead_certified, "_clip_ahead_certified", BOOL);
	PLC_BIND(clip_ahead_skips, "_clip_ahead_skips", INT);
	PLC_BIND(clip_ahead_from, "_clip_ahead_from", VECTOR3);
	PLC_BIND(clip_ahead_dir, "_clip_ahead_dir", VECTOR3);
	PLC_BIND(clip_ahead_reach, "_clip_ahead_reach", FLOAT);
	PLC_BIND(clip_probe_logic, "_clip_probe_logic", INT);
	PLC_BIND(clip_floor_from_ray, "_clip_floor_from_ray", BOOL);
	PLC_BIND(clip_floor_keep, "_clip_floor_keep", INT);
	PLC_BIND(clip_floor_yaw, "_clip_floor_yaw", FLOAT);
	PLC_BIND(clip_gait_hold, "_clip_gait_hold", FLOAT);
	PLC_BIND(clip_enter_phase, "_clip_enter_phase", FLOAT);
	PLC_BIND(sim_tier, "sim_tier", INT);
	PLC_BIND(sim_phase, "sim_phase", INT);
	PLC_BIND(far_logic_divisor, "far_logic_divisor", INT);
	PLC_BIND(motion_paused, "motion_paused", BOOL);
	PLC_BIND(coarse_motion, "coarse_motion", BOOL);
	ClassDB::bind_method(D_METHOD("core_set_clip_native", "value"), &PonyLocomotionCore::set_clip_native);
	ClassDB::bind_method(D_METHOD("core_get_clip_native"), &PonyLocomotionCore::get_clip_native);
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "_clip_native", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "core_set_clip_native", "core_get_clip_native");
}

#undef PLC_BIND

// pony_locomotion.gd: the sim_tier / sim_phase / far_logic_divisor setters' call.
void PonyLocomotionCore::publish_navigator_cadence() {
	static const StringName method("_simcore_publish_navigator_cadence");
	if (has_method(method)) {
		call(method);
	}
}

// pony_locomotion.gd: the motion_paused / coarse_motion setters' call (a subclass may extend it).
void PonyLocomotionCore::clock_wake() {
	static const StringName method("_clock_wake");
	if (has_method(method)) {
		call(method);
	}
}

// `if value == sim_tier: return`, then the write, then the publish (the script setters).
void PonyLocomotionCore::set_sim_tier(int64_t p_value) {
	if (p_value == sim_tier) {
		return;
	}
	sim_tier = p_value;
	publish_navigator_cadence();
}

void PonyLocomotionCore::set_sim_phase(int64_t p_value) {
	if (p_value == sim_phase) {
		return;
	}
	sim_phase = p_value;
	publish_navigator_cadence();
}

void PonyLocomotionCore::set_far_logic_divisor(int64_t p_value) {
	if (p_value == far_logic_divisor) {
		return;
	}
	far_logic_divisor = p_value;
	publish_navigator_cadence();
}

// No equality test: the script setters woke her on every write.
void PonyLocomotionCore::set_motion_paused(bool p_value) {
	motion_paused = p_value;
	clock_wake();
}

void PonyLocomotionCore::set_coarse_motion(bool p_value) {
	coarse_motion = p_value;
	clock_wake();
}

} // namespace godot
