// Native base of player/anon_motion.gd (desktop Anon body animation), unit player_motion,
// 2026-12-07.
//
// Form 1 (see body_modifiers_native.h): the script keeps its path and its old bodies as the
// rollback (_script_update, _script_sample, _script_contact). The per-tick state the script and
// anon_body.gd read by name lives here as properties under the old names: amount, feet_amount,
// leg_yaw, seated, globals, _phase, _air, _land, _was_airborne, _crouch.
//
// native_bind() takes the bone and clip tables the script built in _init (same order: BONES, then
// the library's animation list), and the clip weights and clock times then live here as plain
// arrays. native_update() is anon_motion.gd update() + _sample() statement for statement, with the
// same engine calls (Animation.*_track_interpolate, Quaternion.slerp, exp, Skeleton3D pose writes)
// in the same order. native_contact() / native_weights() are contact() / weights() on that state.
// `globals` hands out a copy (a TypedArray built from the native transforms); global_at(i) reads one.
#pragma once

#include <godot_cpp/classes/animation.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/core/object_id.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class AnonMotionNative : public RefCounted {
	GDCLASS(AnonMotionNative, RefCounted)

	struct Clip {
		String name;
		Ref<Animation> animation;
		std::vector<int32_t> tracks;
		int32_t hips = -1;
		std::vector<uint8_t> contact;
		double contact_fps = 30.0;
		double speed = 1.0;
		double strike = 0.0;
		double length = 1.0; // animation.length (float), read once at bind
		bool loops = false; // animation.loop_mode != LOOP_NONE
		bool gait = false; // name in GAITS
		double time_rate = 1.0; // IDLE_RATE for idle / crouch_idle
		double weight = 0.0; // _weights[name]
		double time = 0.0; // _times[name]
	};

	// Script-visible state (same names as the old script variables).
	double amount = 0.0;
	double feet_amount = 0.0;
	double leg_yaw = 0.0;
	double seated = 0.0;
	std::vector<Transform3D> globals;
	double phase = 0.0;
	double air = 0.0;
	double land = -1.0;
	bool was_airborne = false;
	double crouch = 0.0;

	// Tables from native_bind().
	bool bound = false;
	ObjectID skeleton;
	std::vector<int32_t> ids;
	std::vector<int32_t> parent;
	std::vector<Vector3> rest_origin;
	std::vector<Quaternion> rest_rotation;
	std::vector<Clip> clips;
	// Clip index by name (-1: no such clip). GAITS order: walk, jog, sprint, crouch_walk.
	int i_idle = -1, i_walk = -1, i_jog = -1, i_sprint = -1, i_crouch_idle = -1, i_crouch_walk = -1;
	int i_sit_idle = -1, i_jump_loop = -1, i_jump_land = -1;
	// Scratch (kept to avoid per-tick allocation).
	std::vector<double> wanted;
	std::vector<Quaternion> rotations;

	double clip_time(const Clip &c) const;
	void sample();

protected:
	static void _bind_methods();

public:
	bool native_bind(Skeleton3D *p_skeleton, const PackedInt32Array &p_ids, const PackedInt32Array &p_parent,
			const PackedVector3Array &p_rest_origin, const Array &p_rest_rotation, const Dictionary &p_clips);
	void native_update(double p_delta, const Dictionary &p_state);
	double native_contact(int64_t p_foot) const;
	Dictionary native_weights() const;
	Transform3D global_at(int64_t p_index) const;

	void set_amount(double p_value) { amount = p_value; }
	double get_amount() const { return amount; }
	void set_feet_amount(double p_value) { feet_amount = p_value; }
	double get_feet_amount() const { return feet_amount; }
	void set_leg_yaw(double p_value) { leg_yaw = p_value; }
	double get_leg_yaw() const { return leg_yaw; }
	void set_seated(double p_value) { seated = p_value; }
	double get_seated() const { return seated; }
	void set_globals(const TypedArray<Transform3D> &p_value);
	TypedArray<Transform3D> get_globals() const;
	void set_phase(double p_value) { phase = p_value; }
	double get_phase() const { return phase; }
	void set_air(double p_value) { air = p_value; }
	double get_air() const { return air; }
	void set_land(double p_value) { land = p_value; }
	double get_land() const { return land; }
	void set_was_airborne(bool p_value) { was_airborne = p_value; }
	bool get_was_airborne() const { return was_airborne; }
	void set_crouch(double p_value) { crouch = p_value; }
	double get_crouch() const { return crouch; }
};

} // namespace godot
