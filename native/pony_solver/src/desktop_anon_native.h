// Native base of player/desktop_anon.gd (desktop presentation of Anon's body).
// CPU port 2026-12-07, unit desktop_player.
//
// The script keeps its path, its signals and every function; it extends DesktopAnonNative. The
// members the per-frame pose pass reads and writes live here as properties under the names the
// script variables had, so get/set by name, `"x" in node`, tests and mods keep working. Object
// members are stored as Variant so a freed node behaves as it did in GDScript. Dictionaries are
// shared by reference, so `_holds[side] = ...` from a script still changes this node's dictionary.
//
// native_advance_trimmed() is the script's _advance_trimmed() statement for statement (the script
// keeps its body behind NATIVE_FRAME). It calls the avatar (anon_body.gd) by name as before:
// interaction_hand, motion_hand_marker, motion_amount, set_grip, set_trigger, reset_desktop_pose,
// and the player_form.gd statics only while a pony-form driver is in the tree. is_busy() and
// cancel_action() have C++ copies here; the script copies stay for other callers. Signals
// (action_contact, action_finished) are the script's and are emitted by name.
#pragma once

#include <godot_cpp/classes/camera3d.hpp>
#include <godot_cpp/classes/animation.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <type_traits>

namespace godot {

class DesktopAnonNative : public Node3D {
	GDCLASS(DesktopAnonNative, Node3D)

	Variant avatar; // Node3D
	Variant camera; // Camera3D
	Variant player_body; // Node3D
	String active_side = "right";
	Dictionary hands; // _hands
	Dictionary holds; // _holds
	Dictionary rest_hands; // _rest_hands
	String kind; // _kind
	Vector3 target; // _target
	Vector3 normal = Vector3(0, 1, 0); // _normal
	double elapsed = 0.0; // _elapsed
	double duration = .7; // _duration
	bool contact_done = false; // _contact_done
	Vector3 start_eye; // _start_eye
	Vector3 start_forward = Vector3(0, 0, -1); // _start_forward
	int64_t sequence = 0; // _sequence
	double torso_yaw = 0.0; // _torso_yaw
	double torso_forward = 0.0; // _torso_forward
	bool enabled = true; // _enabled
	bool avatar_processing = true; // _avatar_processing
	Dictionary point_forward; // _point_forward
	Dictionary point_tip_local; // _point_tip_local
	Variant from_frame; // _from_frame (null or Transform3D)
	Variant marker_avatar; // _marker_avatar
	bool avatar_has_marker = false; // _avatar_has_marker
	double boop_roll = -Math_PI * .5; // BOOP_ROLL (a var in the script)

	// The script's preloads, read once from its constants (same resources).
	Ref<Animation> punch; // PUNCH
	Ref<Script> form; // FORM (world/life/player_form.gd)
	StringName pony_form_group; // FORM.PONY_FORM_GROUP
	bool constants_read = false;

	void _read_constants();
	void n_cancel_action();

protected:
	static void _bind_methods();

public:
	void native_advance_trimmed(double p_delta);

#define DAN_ACCESSORS(m_type, m_member)                          \
	void _na_set_##m_member(m_type p_value) { m_member = p_value; } \
	std::remove_cv_t<std::remove_reference_t<m_type>> _na_get_##m_member() const { return m_member; }

	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _na_set_avatar(const Variant &p_value) { avatar = p_value; }
	Node3D *_na_get_avatar() const { return Object::cast_to<Node3D>(avatar.get_validated_object()); }
	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _na_set_camera(const Variant &p_value) { camera = p_value; }
	Camera3D *_na_get_camera() const { return Object::cast_to<Camera3D>(camera.get_validated_object()); }
	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _na_set_player_body(const Variant &p_value) { player_body = p_value; }
	Node3D *_na_get_player_body() const { return Object::cast_to<Node3D>(player_body.get_validated_object()); }
	DAN_ACCESSORS(const String &, active_side)
	DAN_ACCESSORS(const Dictionary &, hands)
	DAN_ACCESSORS(const Dictionary &, holds)
	DAN_ACCESSORS(const Dictionary &, rest_hands)
	DAN_ACCESSORS(const String &, kind)
	DAN_ACCESSORS(const Vector3 &, target)
	DAN_ACCESSORS(const Vector3 &, normal)
	DAN_ACCESSORS(double, elapsed)
	DAN_ACCESSORS(double, duration)
	DAN_ACCESSORS(bool, contact_done)
	DAN_ACCESSORS(const Vector3 &, start_eye)
	DAN_ACCESSORS(const Vector3 &, start_forward)
	DAN_ACCESSORS(int64_t, sequence)
	DAN_ACCESSORS(double, torso_yaw)
	DAN_ACCESSORS(double, torso_forward)
	DAN_ACCESSORS(bool, enabled)
	DAN_ACCESSORS(bool, avatar_processing)
	DAN_ACCESSORS(const Dictionary &, point_forward)
	DAN_ACCESSORS(const Dictionary &, point_tip_local)
	DAN_ACCESSORS(const Variant &, from_frame)
	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _na_set_marker_avatar(const Variant &p_value) { marker_avatar = p_value; }
	Node3D *_na_get_marker_avatar() const { return Object::cast_to<Node3D>(marker_avatar.get_validated_object()); }
	DAN_ACCESSORS(bool, avatar_has_marker)
	DAN_ACCESSORS(double, boop_roll)
#undef DAN_ACCESSORS
};

} // namespace godot
