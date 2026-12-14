// Native bases of the hybrid mare's 20 Hz face helpers (CPU port 2026-12-07, unit pony_face):
//
// - HybridAttentionNative   <- world/characters/hybrid_mare/hybrid_attention.gd
// - HybridExpressionsNative <- world/characters/hybrid_mare/hybrid_expressions.gd
//
// (pony_idle_twitches.gd stays script: its beat is one member read and two timers.)
//
// Each script now extends its native class. The state the hot path reads and writes lives here as
// properties under the script's old variable names, so the scripts, tests, probes and mods still
// read and write them by name. The hot path itself (`_native_advance`) is the script's advance()
// in C++, statement for statement: the same double scalars, single-precision vectors, the same
// order of operations and the engine's own functions for everything transcendental. Rare branches
// (a new idle look, a gaze mood change, the end of a spoken line, a brow ink write) call the
// script's own methods by name, so they stay where they were. Each script keeps its old body as
// `_script_advance` behind its switch constant (NATIVE_ADVANCE).
//
// `native_quiet()` (only reads) tells hybrid_mare.gd (HIDDEN_FACE_SKIP) that nothing is in flight,
// so a hidden pony can skip the helper's beat: her timers wait, and nothing she shows changes.
#pragma once

#include <godot_cpp/classes/mesh_instance3d.hpp>
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/skeleton_modifier3d.hpp>
#include <godot_cpp/core/object_id.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>

namespace godot {

// A plain field bound as a property: pf_get_<member>() / pf_set_<member>() (prefixed so they never
// clash with the scripts' own set_*/get_* functions, e.g. hybrid_expressions.gd set_preview()).
#define PF_FIELD(m_type, m_member, m_default) \
	m_type m_member = m_default; \
	m_type pf_get_##m_member() const { return m_member; } \
	void pf_set_##m_member(m_type p_value) { m_member = p_value; }

// ---------------------------------------------------------------------------------------------
class HybridAttentionNative : public RefCounted {
	GDCLASS(HybridAttentionNative, RefCounted)

public:
	// Defaults set in the constructor where the script used deg_to_rad().
	PF_FIELD(double, notice_distance, 5.0)
	PF_FIELD(double, close_distance, 1.8)
	PF_FIELD(double, field_of_view, 0.0)
	PF_FIELD(Vector2, pitch_limits, Vector2())
	PF_FIELD(double, yaw_limit, 0.0)
	PF_FIELD(bool, engaged, false)
	PF_FIELD(double, interest, 0.0)
	PF_FIELD(double, min_distance, 0.05)
	PF_FIELD(bool, head_hold, false)
	PF_FIELD(Vector3, eye_target, Vector3())
	PF_FIELD(Vector3, last_angles, Vector3())
	PF_FIELD(int64_t, idle_looks, 0)
	Ref<RandomNumberGenerator> rng;
	PF_FIELD(double, session, 0.0) // _session
	PF_FIELD(double, idle_wait, 2.0) // _idle_wait
	PF_FIELD(Vector3, idle_angles, Vector3()) // _idle_angles
	PF_FIELD(double, idle_time, 0.0) // _idle_time
	PF_FIELD(double, idle_duration, 0.0) // _idle_duration
	PF_FIELD(double, yaw, 0.0) // _yaw
	PF_FIELD(bool, holding, false) // _holding
	PF_FIELD(Vector3, held_angles, Vector3()) // _held_angles

protected:
	static void _bind_methods();

public:
	HybridAttentionNative();

	Ref<RandomNumberGenerator> pf_get_rng() const { return rng; }
	void pf_set_rng(const Ref<RandomNumberGenerator> &p_value) { rng = p_value; }

	// hybrid_attention.gd _script_advance(delta, mare, target, resting, conversation).
	void _native_advance(double p_delta, Object *p_mare, const Variant &p_target, bool p_resting, bool p_conversation);
	// Nothing in flight: not engaged, no interest, no session, no head hold or idle look, the default
	// min_distance.
	bool native_quiet() const;
};

// ---------------------------------------------------------------------------------------------
class HybridExpressionsNative : public RefCounted {
	GDCLASS(HybridExpressionsNative, RefCounted)

public:
	PF_FIELD(String, dialogue_face, String())
	PF_FIELD(double, brace_weight, 0.0)
	PF_FIELD(double, line_mix, 0.0) // _line_mix
	PF_FIELD(double, line_release, -1.0) // _line_release
	TypedArray<MeshInstance3D> brow_visuals;
	PF_FIELD(double, brow_amount, 0.0)
	PF_FIELD(double, brow_written, -1.0) // _brow_written
	ObjectID show_head;
	PF_FIELD(double, eye_accent_age, 0.0) // _eye_accent_age (INF, set in the constructor)
	PF_FIELD(double, eye_accent_wait, 0.0) // _eye_accent_wait
	ObjectID mouth;
	ObjectID eyes;
	Ref<RandomNumberGenerator> rng;
	PF_FIELD(int64_t, preview, -1)
	PF_FIELD(double, rest_smile, 1.0)
	PF_FIELD(double, interest_smile, 0.5)
	PF_FIELD(double, interest_lids, 0.22)
	PF_FIELD(bool, idle_lids_enabled, true)
	PF_FIELD(double, smile_weight, 0.0)
	PF_FIELD(double, lid_weight, 0.0)
	PF_FIELD(double, rest, 0.0) // _rest
	PF_FIELD(double, wait, 4.0) // _wait
	PF_FIELD(double, time, -1.0) // _time
	PF_FIELD(double, hold, 3.0) // _hold
	PF_FIELD(double, smile, 0.65) // _smile
	PF_FIELD(double, lids, 0.0) // _lids
	PF_FIELD(double, cancel_time, -1.0) // _cancel_time
	PF_FIELD(double, cancel_smile, 0.0) // _cancel_smile
	PF_FIELD(double, cancel_lids, 0.0) // _cancel_lids
	PF_FIELD(double, boop_time, -1.0) // _boop_time
	PF_FIELD(double, kiss_time, -1.0) // _kiss_time
	PF_FIELD(double, boop_shut_rise, 0.1)
	PF_FIELD(double, boop_shut_hold, 1.1)
	PF_FIELD(double, boop_shut_release, 0.35)
	PF_FIELD(double, boop_smile_length, 2.8)
	PF_FIELD(Dictionary, touches, Dictionary()) // _touches
	PF_FIELD(Vector2, touch_weights, Vector2()) // _touch_weights
	PF_FIELD(double, fluster_amount, 0.0)
	PF_FIELD(double, fluster_left, 0.0) // _fluster_left
	PF_FIELD(bool, fluster_peeks, true) // _fluster_peeks
	PF_FIELD(double, fluster_step, 0.0) // _fluster_step
	PF_FIELD(double, fluster_lids, 0.0) // _fluster_lids
	PF_FIELD(double, fluster_goal, 1.0) // _fluster_goal
	PF_FIELD(double, stare_lids, 0.5)
	PF_FIELD(double, stare_goal, 0.0) // _stare_goal
	PF_FIELD(double, stare_mix, 0.0) // _stare_mix
	PF_FIELD(String, gaze_mood, String("-")) // _gaze_mood

private:
	void update_gaze_mood(Object *p_eyes);
	Vector2 fluster(double p_delta, Object *p_eyes);
	Vector2 boop(double p_delta);
	double kiss(double p_delta);
	Vector2 episode(double p_delta, bool p_resting);
	double amount() const;
	void apply_brow_ink(Object *p_eyes);
	void apply(double p_smile, double p_lids, Object *p_eyes, Object *p_mouth);

protected:
	static void _bind_methods();

public:
	HybridExpressionsNative();

	TypedArray<MeshInstance3D> pf_get_brow_visuals() const { return brow_visuals; }
	void pf_set_brow_visuals(const TypedArray<MeshInstance3D> &p_value) { brow_visuals = p_value; }
	Node *pf_get_show_head() const;
	void pf_set_show_head(Node *p_value);
	SkeletonModifier3D *pf_get_mouth() const;
	void pf_set_mouth(Node *p_value);
	SkeletonModifier3D *pf_get_eyes() const;
	void pf_set_eyes(Node *p_value);
	Ref<RandomNumberGenerator> pf_get_rng() const { return rng; }
	void pf_set_rng(const Ref<RandomNumberGenerator> &p_value) { rng = p_value; }

	// hybrid_expressions.gd advance() on the default face (no line face, no line mix). False,
	// having changed nothing, when the script must run _script_advance() (a line face is up or
	// fading, or her eyes are not the native eye motion).
	bool _native_advance(double p_delta, bool p_resting, double p_interest, bool p_speaking);
	// Default face at rest: no line face, touch, boop, kiss, fluster, stare, smile episode or easing in
	// flight.
	bool native_quiet() const;
};

#undef PF_FIELD

} // namespace godot
