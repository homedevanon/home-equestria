// Native base of player/desktop_player.gd (desktop and seated-VR rig, AnonPony follower).
// CPU port 2026-12-07, unit desktop_player.
//
// The script keeps its path, its _physics_process callback (mods extend the script and call
// super(delta)) and its old tick body as _script_physics_process() behind NATIVE_TICK. Its hot
// per-tick state lives here as properties with the names the script variables had, so get/set by
// name (mods, tools, other scripts) keep working. Object members are stored as Variant so a
// freed seat or form driver behaves as it did in GDScript (`== null` is the engine's operator, under
// which a freed object equals null; is_instance_valid() is false).
//
// The scene roots that carry the script (player/desktop_player.tscn, player/seated_player.tscn) must
// be type DesktopPlayerNative: a script with a native base cannot be set on a plain CharacterBody3D.
//
// native_physics_process() mirrors the script motor. It calls back into the same
// helper scripts (wing_flight, knockdown, swimming, _ground_step, companion_pace,
// pony_body_contact.gd, the form driver) in the same order. The tick-only helpers of the script
// (_apply_look, typing, _walking, _sprint_held, _auto_run, _drive, _fly, _pony_step,
// _desktop_velocity, _update_crouch, _update_bob, _set_eye_y) have C++ copies here. Jump
// buffering, headroom and stair transitions stay on the script across tick changes.
#pragma once

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/camera3d.hpp>
#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <type_traits>

namespace godot {

class DesktopPlayerNative : public CharacterBody3D {
	GDCLASS(DesktopPlayerNative, CharacterBody3D)

	// Exported tuning (were @export in the script).
	double walk_speed = 5.5;
	double sprint_speed = 8.0;
	double crouch_speed = 1.3;
	double stroll_speed = 1.8;
	double fly_speed = 30.0;
	double jump_velocity = 5.0;
	bool bob_enabled = true;
	double bob_frequency = 1.9;
	double bob_amplitude = 0.055;
	double bob_sprint_scale = 1.5;

	// Per-tick state.
	bool walk_toggled = false;
	bool walk_key_down = false;
	double walk_key_since = 0.0;
	bool sprint_toggle = false;
	bool sprint_toggled = false;
	bool sprint_key_down = false;
	bool sprinting = false;
	bool auto_running = false;
	bool auto_key_down = false;
	bool headset_view = false;
	bool view_hold = false;
	Variant form_driver;
	bool flying = false;
	double fly_multiplier = 1.0;
	bool noclip = false;
	bool wing_sandals_equipped = false;
	double wing_air_time = 0.0;
	bool controls_locked = false;
	Vector3 drunk_drift;
	double space_hold = 0.0;
	bool slept_hold = false;
	bool crouching = false;
	double pitch = 0.0;
	double gravity = 9.8;
	double stand_eye = 1.7;
	double eye_height = 1.7;
	double stand_capsule_height = 1.8;
	double bob_phase = 0.0;
	double bob_offset = 0.0;
	Variant seat;
	double seated_eye = 0.0;
	Variant couch_rest;
	bool rest_held = false;
	bool q_held = false;
	Vector2 look_pending;
	bool typing_now = false;

	Ref<Script> body_contact; // res://player/pony_body_contact.gd, loaded on first use (the script's preload)

	// desktop_player.gd constants, read from the script on the first native tick, so an edit to the
	// script's const (or a subclass that shadows it) also changes the native path.
	bool constants_read = false;
	bool legacy_desktop_script = false;
	double CROUCH_RATIO = 0.55;
	double CROUCH_LERP = 12.0;
	double WALK_TAP = 0.3;
	double FLY_SHIFT_BOOST = 12.0;
	double SLEEP_HOLD = 1.5;
	bool CAPSULE_SETTLED_SKIP = true;
	void _read_constants();

	Camera3D *_camera() const;
	Object *_member_object(const StringName &p_name) const;
	bool _swim_active(Object *p_swimming) const;

	void n_apply_look();
	bool n_typing();
	bool n_walking();
	bool n_sprint_held();
	Vector2 n_auto_run(const Vector2 &p_input);
	void n_drive(double p_delta, const Vector2 &p_move, bool p_sprint, bool p_slow);
	void n_fly(const Vector2 &p_input, bool p_sprinting);
	void n_pony_step(double p_delta, const Vector2 &p_input);
	Vector3 n_desktop_velocity(const Vector3 &p_current, const Vector3 &p_dir, double p_speed, double p_delta) const;
	void n_update_crouch(double p_delta);
	void n_update_bob(double p_delta, double p_speed, Object *p_swimming);
	void n_set_eye_y(double p_h);

protected:
	static void _bind_methods();

public:
	DesktopPlayerNative();
	void native_physics_process(double p_delta);

#define DPN_ACCESSORS(m_type, m_member)                          \
	void _np_set_##m_member(m_type p_value) { m_member = p_value; } \
	std::remove_cv_t<std::remove_reference_t<m_type>> _np_get_##m_member() const { return m_member; }

	DPN_ACCESSORS(double, walk_speed)
	DPN_ACCESSORS(double, sprint_speed)
	DPN_ACCESSORS(double, crouch_speed)
	DPN_ACCESSORS(double, stroll_speed)
	DPN_ACCESSORS(double, fly_speed)
	DPN_ACCESSORS(double, jump_velocity)
	DPN_ACCESSORS(bool, bob_enabled)
	DPN_ACCESSORS(double, bob_frequency)
	DPN_ACCESSORS(double, bob_amplitude)
	DPN_ACCESSORS(double, bob_sprint_scale)
	DPN_ACCESSORS(bool, walk_toggled)
	DPN_ACCESSORS(bool, walk_key_down)
	DPN_ACCESSORS(double, walk_key_since)
	DPN_ACCESSORS(bool, sprint_toggle)
	DPN_ACCESSORS(bool, sprint_toggled)
	DPN_ACCESSORS(bool, sprint_key_down)
	DPN_ACCESSORS(bool, sprinting)
	DPN_ACCESSORS(bool, auto_running)
	DPN_ACCESSORS(bool, auto_key_down)
	DPN_ACCESSORS(bool, headset_view)
	DPN_ACCESSORS(bool, view_hold)
	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _np_set_form_driver(const Variant &p_value) { form_driver = p_value; }
	Node *_np_get_form_driver() const { return Object::cast_to<Node>(form_driver.get_validated_object()); }
	DPN_ACCESSORS(bool, flying)
	DPN_ACCESSORS(double, fly_multiplier)
	DPN_ACCESSORS(bool, noclip)
	DPN_ACCESSORS(bool, wing_sandals_equipped)
	DPN_ACCESSORS(double, wing_air_time)
	DPN_ACCESSORS(bool, controls_locked)
	DPN_ACCESSORS(const Vector3 &, drunk_drift)
	DPN_ACCESSORS(double, space_hold)
	DPN_ACCESSORS(bool, slept_hold)
	DPN_ACCESSORS(bool, crouching)
	DPN_ACCESSORS(double, pitch)
	DPN_ACCESSORS(double, gravity)
	DPN_ACCESSORS(double, stand_eye)
	DPN_ACCESSORS(double, eye_height)
	DPN_ACCESSORS(double, stand_capsule_height)
	DPN_ACCESSORS(double, bob_phase)
	DPN_ACCESSORS(double, bob_offset)
	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _np_set_seat(const Variant &p_value) { seat = p_value; }
	Node3D *_np_get_seat() const { return Object::cast_to<Node3D>(seat.get_validated_object()); }
	DPN_ACCESSORS(double, seated_eye)
	// Typed getter (2026-12-07): scripts and mods infer types from a native property's getter, so it
	// returns the type the script variable had (a freed or missing object reads as null).
	void _np_set_couch_rest(const Variant &p_value) { couch_rest = p_value; }
	Node *_np_get_couch_rest() const { return Object::cast_to<Node>(couch_rest.get_validated_object()); }
	DPN_ACCESSORS(bool, rest_held)
	DPN_ACCESSORS(bool, q_held)
	DPN_ACCESSORS(const Vector2 &, look_pending)
	DPN_ACCESSORS(bool, typing_now)
#undef DPN_ACCESSORS
};

} // namespace godot
