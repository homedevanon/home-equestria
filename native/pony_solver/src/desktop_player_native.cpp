// player/desktop_player.gd tick in C++ (CPU port 2026-12-07, unit desktop_player). See the header.
// Every block below names the script lines it repeats. Float maths keeps the script's order and
// types: scalars are doubles (GDScript float), vectors are real_t, and a Vector3 * scalar step
// converts the scalar to real_t exactly as the Variant operator does.

#include "desktop_player_native.h"

#include <godot_cpp/classes/capsule_shape3d.hpp>
#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/control.hpp>
#include <godot_cpp/classes/global_constants.hpp>
#include <godot_cpp/classes/input.hpp>
#include <godot_cpp/classes/input_map.hpp>
#include <godot_cpp/classes/line_edit.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/classes/resource_loader.hpp>
#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/classes/text_edit.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/classes/viewport.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/node_path.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>

namespace godot {

namespace {

// GDScript lerpf / move_toward / clampf on doubles (core/math/math_funcs.h).
inline double lerpd(double p_from, double p_to, double p_weight) {
	return p_from + (p_to - p_from) * p_weight;
}

inline double move_toward_d(double p_from, double p_to, double p_delta) {
	return std::abs(p_to - p_from) <= p_delta ? p_to : p_from + (p_to - p_from > 0.0 ? 1.0 : (p_to - p_from < 0.0 ? -1.0 : 0.0)) * p_delta;
}

inline double clamp_d(double p_value, double p_min, double p_max) {
	return p_value < p_min ? p_min : (p_value > p_max ? p_max : p_value);
}

// `value == null` with GDScript's semantics: the engine's own operator, under which a freed object
// equals null (OperatorEvaluatorEqualObjectNil). godot-cpp's Variant::operator== returns false for
// any two types that differ, so it is not used here.
inline bool is_null(const Variant &p_value) {
	bool valid = false;
	Variant result;
	Variant::evaluate(Variant::OP_EQUAL, p_value, Variant(), result, valid);
	return bool(result);
}

inline Object *valid_object(const Variant &p_value) {
	return p_value.get_type() == Variant::OBJECT ? p_value.get_validated_object() : nullptr;
}

} // namespace

DesktopPlayerNative::DesktopPlayerNative() {
	// var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	ProjectSettings *settings = ProjectSettings::get_singleton();
	if (settings != nullptr) {
		gravity = double(settings->get_setting("physics/3d/default_gravity", 9.8));
	}
}

Camera3D *DesktopPlayerNative::_camera() const {
	static const StringName camera_name("camera");
	return Object::cast_to<Camera3D>(valid_object(get(camera_name)));
}

Object *DesktopPlayerNative::_member_object(const StringName &p_name) const {
	return valid_object(get(p_name));
}

bool DesktopPlayerNative::_swim_active(Object *p_swimming) const {
	static const StringName active_name("active");
	return p_swimming != nullptr && bool(p_swimming->get(active_name));
}

// _apply_look()
void DesktopPlayerNative::n_apply_look() {
	if (look_pending == Vector2()) {
		return;
	}
	const Vector2 turn = look_pending;
	look_pending = Vector2();
	rotate_y(turn.x);
	pitch = clamp_d(pitch + double(turn.y), -1.5, 1.5);
	if (is_null(form_driver) && !headset_view) {
		Camera3D *camera = _camera();
		if (camera != nullptr) {
			Vector3 rotation = camera->get_rotation();
			rotation.x = pitch;
			camera->set_rotation(rotation);
		}
	}
}

// typing()
bool DesktopPlayerNative::n_typing() {
	Control *focus = nullptr;
	if (is_inside_tree()) {
		Viewport *viewport = get_viewport();
		if (viewport != nullptr) {
			focus = viewport->gui_get_focus_owner();
		}
	}
	return Object::cast_to<LineEdit>(focus) != nullptr || Object::cast_to<TextEdit>(focus) != nullptr;
}

// _walking()
bool DesktopPlayerNative::n_walking() {
	static const StringName move_walk("move_walk");
	static const StringName move_sprint("move_sprint");
	Input *input = Input::get_singleton();
	const bool down = !controls_locked && !typing_now && InputMap::get_singleton()->has_action(move_walk) && input->is_action_pressed(move_walk);
	if (down && !walk_key_down) {
		walk_key_since = double(Time::get_singleton()->get_ticks_msec()) * .001;
	} else if (!down && walk_key_down && double(Time::get_singleton()->get_ticks_msec()) * .001 - walk_key_since < WALK_TAP) {
		walk_toggled = !walk_toggled;
		if (walk_toggled) {
			sprint_toggled = false;
		}
	}
	walk_key_down = down;
	if (!controls_locked && !typing_now && input->is_action_pressed(move_sprint)) {
		walk_toggled = false;
	}
	return walk_toggled || down;
}

// _sprint_held()
bool DesktopPlayerNative::n_sprint_held() {
	static const StringName move_sprint("move_sprint");
	const bool down = !controls_locked && !typing_now && Input::get_singleton()->is_action_pressed(move_sprint);
	const bool tapped = down && !sprint_key_down;
	sprint_key_down = down;
	if (!sprint_toggle) {
		return down;
	}
	if (tapped) {
		sprint_toggled = !sprint_toggled;
	}
	return sprint_toggled && !controls_locked;
}

// _auto_run(input)
Vector2 DesktopPlayerNative::n_auto_run(const Vector2 &p_input) {
	static const StringName auto_run("auto_run");
	static const StringName kiss_hold("kiss_hold");
	static const StringName lay_hold("lay_hold");
	static const StringName move_forward("move_forward");
	static const StringName move_back("move_back");
	Input *input = Input::get_singleton();
	const bool down = !controls_locked && !typing_now && InputMap::get_singleton()->has_action(auto_run) && input->is_action_pressed(auto_run);
	if (down && !auto_key_down) {
		auto_running = !auto_running;
	}
	auto_key_down = down;
	if (!auto_running) {
		return p_input;
	}
	if (controls_locked || has_meta(kiss_hold) || has_meta(lay_hold) || (!typing_now && (input->is_action_pressed(move_forward) || input->is_action_pressed(move_back)))) {
		auto_running = false;
		return p_input;
	}
	return Vector2(p_input.x, -1.0).limit_length(1.0);
}

// _drive(delta, move, sprint, slow)
void DesktopPlayerNative::n_drive(double p_delta, const Vector2 &p_move, bool p_sprint, bool p_slow) {
	static const StringName drive("drive");
	Object *driver = valid_object(form_driver);
	if (driver != nullptr) {
		driver->call(drive, p_delta, p_move, p_sprint, p_slow);
	}
}

// _fly(input, sprinting)
void DesktopPlayerNative::n_fly(const Vector2 &p_input, bool p_sprinting) {
	static const StringName move_jump("move_jump");
	const double speed = fly_speed * fly_multiplier * (p_sprinting ? FLY_SHIFT_BOOST : 1.0);
	double vertical = 0.0;
	Input *input = Input::get_singleton();
	if (!controls_locked && !typing_now && input->is_action_pressed(move_jump)) {
		vertical += 1.0;
	}
	if (!controls_locked && !typing_now && input->is_key_pressed(KEY_CTRL)) {
		vertical -= 1.0;
	}
	Camera3D *camera = _camera();
	if (camera == nullptr) {
		return; // the script stops here with an error on a missing camera
	}
	const Vector3 fwd = -camera->get_global_transform().basis.get_column(2) * (real_t)(-double(p_input.y));
	const Vector3 right = camera->get_global_transform().basis.get_column(0) * p_input.x;
	set_velocity((fwd + right).normalized() * (real_t)speed + Vector3(0, 1, 0) * (real_t)vertical * (real_t)speed);
	if (noclip) {
		set_global_position(get_global_position() + get_velocity() * (real_t)get_physics_process_delta_time());
	} else {
		move_and_slide();
	}
}

// _pony_step(delta, input)
void DesktopPlayerNative::n_pony_step(double p_delta, const Vector2 &p_input) {
	static const StringName kiss_hold("kiss_hold");
	const bool sprint_now = sprinting;
	if (flying) {
		n_fly(p_input, sprint_now);
		n_drive(p_delta, Vector2(), false, false);
		return;
	}
	const bool walking = n_walking() && !sprint_now;
	const bool unheld = !controls_locked && !has_meta(kiss_hold);
	n_drive(p_delta, p_input, unheld && sprint_now, unheld && ((!typing_now && Input::get_singleton()->is_key_pressed(KEY_CTRL)) || walking));
}

// _desktop_velocity(current, dir, speed, delta) on foot only. Move in the plane
// so releasing a diagonal brakes at the same rate as releasing forward.
Vector3 DesktopPlayerNative::n_desktop_velocity(const Vector3 &p_current, const Vector3 &p_dir, double p_speed, double p_delta) const {
	const Vector2 flat(p_current.x, p_current.z);
	Vector2 target;
	if (p_dir != Vector3()) {
		target = Vector2(double(p_dir.x) * p_speed + double(drunk_drift.x), double(p_dir.z) * p_speed + double(drunk_drift.z));
	}
	const double full = Math::max(0.01, Math::max(walk_speed, sprint_speed));
	// Compensate for integrating the post-brake speed in move_and_slide.
	double rate = full / (0.080 + Math::min(p_delta, 1.0 / 30.0));
	if (target != Vector2()) {
		const double pace = flat.length();
		const double wanted = target.length();
		const double alignment = flat.dot(target);
		if (wanted < walk_speed - 0.001 && pace > wanted) {
			rate = Math::max(rate, (full - wanted) / 0.048);
		} else if (Math::min(pace, wanted) >= walk_speed - 0.001 && alignment > 0.98 * pace * wanted) {
			rate = Math::max(full * 0.20, sprint_speed - walk_speed) / 0.048;
		} else if (wanted >= pace || alignment < 0.0) {
			rate = Math::max(full * 0.70, walk_speed) / 0.048;
		}
	}
	const Vector2 next = flat.move_toward(target, (real_t)(rate * p_delta));
	return Vector3(next.x, p_current.y, next.y);
}

// _update_crouch(delta)
void DesktopPlayerNative::n_update_crouch(double p_delta) {
	static const NodePath collision_path("Collision");
	static const StringName stand_blocked("_stand_blocked");
	CollisionShape3D *col = Object::cast_to<CollisionShape3D>(get_node_or_null(collision_path));
	if (col == nullptr) {
		return; // the script stops here with an error
	}
	Ref<CapsuleShape3D> capsule = col->get_shape();
	if (capsule.is_null()) {
		return;
	}
	const double current_height = double(capsule->get_height());
	if (!headset_view && !crouching && stand_capsule_height - current_height > 0.0005 && bool(call(stand_blocked))) {
		crouching = true;
	}
	const double ease = headset_view ? Math::min(1.0, CROUCH_LERP * p_delta) : 1.0 - std::exp(-CROUCH_LERP * p_delta);
	const double target = stand_eye * (crouching ? CROUCH_RATIO : 1.0);
	eye_height = lerpd(eye_height, target, ease);
	double target_h = stand_capsule_height * (crouching ? CROUCH_RATIO : 1.0);
	if (!headset_view) {
		target_h = Math::max(double(capsule->get_radius()) * 2.0, target_h);
	}
	const double height = lerpd(current_height, target_h, ease);
	if (CAPSULE_SETTLED_SKIP && std::abs(height - current_height) < 0.00001 && std::abs(double(col->get_position().y) - current_height * 0.5) < 0.00001) {
		return;
	}
	capsule->set_height(height);
	Vector3 position = col->get_position();
	position.y = double(capsule->get_height()) * 0.5;
	col->set_position(position);
}

// _update_bob(delta, speed)
void DesktopPlayerNative::n_update_bob(double p_delta, double /*p_speed*/, Object *p_swimming) {
	if (!bob_enabled || view_hold) {
		bob_offset = 0.0;
		return;
	}
	const Vector3 velocity = get_velocity();
	const double ground_speed = Vector2(velocity.x, velocity.z).length();
	double target = 0.0;
	if (is_on_floor() && !_swim_active(p_swimming) && ground_speed > 0.1) {
		bob_phase += p_delta * bob_frequency * ground_speed;
		const double run = clamp_d((ground_speed - walk_speed) / Math::max(0.01, sprint_speed - walk_speed), 0.0, 1.0);
		double amp = bob_amplitude * 0.38 * lerpd(1.0, bob_sprint_scale, run);
		amp *= Math::min(1.0, ground_speed / Math::max(0.01, stroll_speed));
		target = -std::abs(std::sin(bob_phase)) * amp * (crouching ? 0.5 : 1.0);
	}
	bob_offset = lerpd(bob_offset, target, 1.0 - std::exp(-12.0 * p_delta));
	if (target == 0.0 && std::abs(bob_offset) < 0.00001) {
		bob_offset = 0.0;
	}
}

// _set_eye_y(h)
void DesktopPlayerNative::n_set_eye_y(double p_h) {
	static const StringName lean_down("lean_down");
	static const StringName view_origin_name("view_origin");
	if (valid_object(form_driver) != nullptr || view_hold) {
		return;
	}
	if (!headset_view) {
		Camera3D *camera = _camera();
		if (camera == nullptr) {
			return;
		}
		Vector3 position = camera->get_position();
		// Compare in the stored precision. A settled eye should not dirty
		// the camera subtree, including the held item and the HUD.
		const real_t y = real_t(p_h - double(get_meta(lean_down, 0.0)));
		if (position.y != y) {
			position.y = y;
			camera->set_position(position);
		}
	} else if (!view_hold) {
		const Variant origin_value = get(view_origin_name);
		if (!is_null(origin_value)) {
			Node3D *origin = Object::cast_to<Node3D>(valid_object(origin_value));
			const Vector3 position(0.0, p_h, 0.0);
			if (origin != nullptr && origin->get_position() != position) {
				origin->set_position(position);
			}
		}
	}
}

// The tick's desktop_player.gd constants (GDScriptInstance::get answers constants too, walking the
// script's base chain). A missing name keeps the default in the header.
void DesktopPlayerNative::_read_constants() {
	static const StringName crouch_ratio_name("CROUCH_RATIO");
	static const StringName crouch_lerp_name("CROUCH_LERP");
	static const StringName walk_tap_name("WALK_TAP");
	static const StringName fly_shift_boost_name("FLY_SHIFT_BOOST");
	static const StringName sleep_hold_name("SLEEP_HOLD");
	static const StringName capsule_settled_skip_name("CAPSULE_SETTLED_SKIP");
	constants_read = true;
	Variant v;
	v = get(crouch_ratio_name);
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) CROUCH_RATIO = double(v);
	v = get(crouch_lerp_name);
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) CROUCH_LERP = double(v);
	v = get(walk_tap_name);
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) WALK_TAP = double(v);
	v = get(fly_shift_boost_name);
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) FLY_SHIFT_BOOST = double(v);
	v = get(sleep_hold_name);
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) SLEEP_HOLD = double(v);
	v = get(capsule_settled_skip_name);
	if (v.get_type() == Variant::BOOL) CAPSULE_SETTLED_SKIP = bool(v);
}

// _script_physics_process(delta)
void DesktopPlayerNative::native_physics_process(double p_delta) {
	static const StringName script_tick("_script_physics_process");
	static const StringName wing_flight_name("wing_flight");
	static const StringName knockdown_name("knockdown");
	static const StringName swimming_name("swimming");
	static const StringName ground_step_name("_ground_step");
	static const StringName companion_pace_name("companion_pace");
	static const StringName active_name("active");
	static const StringName resume_pending_name("resume_pending");
	static const StringName charge_name("charge");
	static const StringName capacity_name("CAPACITY");
	static const StringName recover_name("recover");
	static const StringName step_name("step");
	static const StringName move_jump("move_jump");
	static const StringName move_left("move_left");
	static const StringName move_right("move_right");
	static const StringName move_forward("move_forward");
	static const StringName move_back("move_back");
	static const StringName stand_up_action("stand_up");
	static const StringName stand_up_method("stand_up");
	static const StringName force_stand_up_method("force_stand_up");
	static const StringName toggle_couch_sleep_method("toggle_couch_sleep");
	static const StringName is_lying_method("is_lying");
	static const StringName amount_name("amount");
	static const StringName shift_method("shift");
	static const StringName shared_nap_surface("shared_nap_surface");
	static const StringName sleep_picking("sleep_picking");
	static const StringName kiss_hold("kiss_hold");
	static const StringName lay_hold("lay_hold");
	static const StringName player_sleep_group("player_sleep");
	static const StringName sleep_method("sleep");
	static const StringName resume_method("resume");
	static const StringName sample_method("sample");
	static const StringName bank_exit_method("bank_exit");
	static const StringName climbing_name("climbing");
	static const StringName bank_input_name("bank_input");
	static const StringName bank_buttons_method("bank_buttons");
	static const StringName finish_method("finish");
	static const StringName landing_name("landing");
	static const StringName relax_air_view("_relax_air_view");
	static const StringName stand_blocked("_stand_blocked");
	static const StringName desktop_jump("_desktop_jump");
	static const StringName jump_left("_jump_left");
	static const StringName desktop_wall_step("_desktop_wall_step");
	static const StringName desktop_floor_change("_desktop_floor_change");
	static const StringName clip_stride("_clip_stride");
	static const StringName stride_bob("_update_stride_bob");
	static const StringName vertical_method("vertical");
	static const StringName enabled_name("enabled");
	static const StringName speed_method("speed");
	static const StringName speed_const("SPEED");
	static const StringName reset_method("reset");
	static const StringName move_method("move");
	static const StringName transfer_method("transfer");

	if (!constants_read) {
		_read_constants();
		// Older compatibility packs can mount the pre-polish desktop_player.gd.
		// Check once, then let that script run its own complete input/motion tick.
		legacy_desktop_script = has_method(script_tick) && (!has_method(desktop_jump) || !has_method(stand_blocked) ||
				!has_method(desktop_wall_step) || !has_method(desktop_floor_change) || !has_method(relax_air_view));
	}
	if (legacy_desktop_script && !headset_view && valid_object(form_driver) == nullptr) {
		call(script_tick, p_delta);
		return;
	}

	Input *input_singleton = Input::get_singleton();

	n_apply_look();
	typing_now = n_typing();

	Object *wing_flight = _member_object(wing_flight_name);
	// if not wing_flight.active and not wing_flight.resume_pending and wing_flight.charge < wing_flight.CAPACITY: wing_flight.recover(delta)
	if (wing_flight != nullptr && !bool(wing_flight->get(active_name)) && !bool(wing_flight->get(resume_pending_name)) && double(wing_flight->get(charge_name)) < double(wing_flight->get(capacity_name))) {
		wing_flight->call(recover_name, p_delta);
	}
	const bool pony = valid_object(form_driver) != nullptr;
	Object *knockdown = _member_object(knockdown_name);
	if (knockdown != nullptr && bool(knockdown->call(step_name, this, p_delta, !typing_now && input_singleton->is_action_just_pressed(move_jump)))) {
		auto_running = false;
		if (pony) {
			n_drive(p_delta, Vector2(), false, false);
		}
		return;
	}
	if (!is_null(seat)) {
		auto_running = false;
		Node3D *seat_node = Object::cast_to<Node3D>(valid_object(seat));
		if (valid_object(seat) == nullptr) {
			call(stand_up_method);
		} else {
			if (valid_object(couch_rest) == nullptr && seat_node != nullptr) {
				const Vector3 at = seat_node->get_global_position();
				if (get_global_position() != at) {
					set_global_position(at);
				}
			}
			set_velocity(Vector3());
			const bool rest_pressed = !typing_now && input_singleton->is_key_pressed(KEY_CTRL);
			if (rest_pressed && !rest_held && !controls_locked) {
				call(toggle_couch_sleep_method);
			}
			rest_held = rest_pressed;
			const Vector2 stick = typing_now ? Vector2() : input_singleton->get_vector(move_left, move_right, move_forward, move_back);
			bool lying;
			if (pony) {
				Object *driver = valid_object(form_driver);
				lying = driver != nullptr && bool(driver->call(is_lying_method));
			} else {
				Object *rest = valid_object(couch_rest);
				lying = rest != nullptr && double(rest->get(amount_name)) >= 0.99;
			}
			if (lying && !controls_locked && !pony) {
				Object *rest = valid_object(couch_rest);
				if (rest != nullptr) {
					rest->call(shift_method, Vector2(stick.x, -stick.y), p_delta);
				}
			}
			bool wants_up = !controls_locked && !lying && double(stick.length()) > 0.5;
			if (has_meta(shared_nap_surface) && !controls_locked && double(stick.length()) > .5) {
				wants_up = true;
			}
			if (lying && !controls_locked) {
				if (!typing_now && input_singleton->is_action_pressed(move_jump)) {
					space_hold += p_delta;
					if (space_hold >= SLEEP_HOLD && !slept_hold) {
						slept_hold = true;
						SceneTree *tree = get_tree();
						Node *sleeper = tree != nullptr ? tree->get_first_node_in_group(player_sleep_group) : nullptr;
						if (sleeper != nullptr) {
							sleeper->call(sleep_method);
						}
					}
				} else {
					space_hold = 0.0;
					slept_hold = false;
				}
			}
			const bool q_pressed = !typing_now && InputMap::get_singleton()->has_action(stand_up_action) && input_singleton->is_action_pressed(stand_up_action);
			const bool force_up = q_pressed && !q_held && !has_meta(sleep_picking);
			q_held = q_pressed;
			if (force_up) {
				call(force_stand_up_method);
				if (pony) {
					n_drive(p_delta, Vector2(), false, false);
				}
				return;
			}
			if (!pony && valid_object(couch_rest) == nullptr) {
				eye_height = lerpd(eye_height, seated_eye, Math::min(1.0, CROUCH_LERP * p_delta));
				n_set_eye_y(eye_height);
			}
			if (wants_up) {
				call(stand_up_method);
			}
			if (pony) {
				n_drive(p_delta, Vector2(), false, false);
			}
			return;
		}
	}
	Vector2 input_vector = (controls_locked || typing_now || has_meta(kiss_hold) || has_meta(lay_hold)) ? Vector2() : input_singleton->get_vector(move_left, move_right, move_forward, move_back);
	input_vector = n_auto_run(input_vector);
	sprinting = n_sprint_held();
	if (pony) {
		n_pony_step(p_delta, input_vector);
		return;
	}
	wing_flight = _member_object(wing_flight_name);
	if (wing_flight != nullptr && bool(wing_flight->get(resume_pending_name))) {
		if (wing_sandals_equipped) {
			set_velocity(wing_flight->call(resume_method));
			wing_air_time = 0.0;
		} else {
			wing_flight->set(resume_pending_name, false);
		}
	}
	const Vector3 dir = (get_transform().basis.xform(Vector3(input_vector.x, 0, input_vector.y))).normalized();
	const bool sprint_now = sprinting;
	Object *swimming = _member_object(swimming_name);
	if (swimming != nullptr) {
		Ref<World3D> world = get_world_3d();
		swimming->call(sample_method, world.is_valid() ? Variant(world->get_direct_space_state()) : Variant(), get_global_position(), eye_height, p_delta, !flying);
	}
	if (!flying && !controls_locked && swimming != nullptr && bool(swimming->call(bank_exit_method, this, get_global_position(), eye_height, dir, !typing_now && input_singleton->is_action_pressed(move_jump), p_delta))) {
		return;
	}
	if ((flying || controls_locked) && swimming != nullptr) {
		swimming->set(climbing_name, false);
	}

	if (flying) {
		n_fly(input_vector, sprint_now);
		return;
	}
	if (wing_flight != nullptr && bool(wing_flight->get(active_name))) {
		wing_flight->set(bank_input_name, wing_flight->call(bank_buttons_method, this));
		wing_air_time += p_delta;
		Camera3D *camera = _camera();
		const Vector3 velocity_before = get_velocity();
		const Basis view = camera != nullptr ? camera->get_global_basis() : Basis();
		const bool flap = !controls_locked && !typing_now && input_singleton->is_action_pressed(move_jump);
		const bool retract = !controls_locked && !typing_now && input_singleton->is_key_pressed(KEY_CTRL);
		set_velocity(wing_flight->call(step_name, velocity_before, view, input_vector, flap, sprint_now, retract, p_delta));
		const double descent = get_velocity().y;
		move_and_slide();
		const bool may_land = wing_air_time > 0.6 || (!headset_view && bool(wing_flight->get(landing_name)));
		if ((may_land && is_on_floor() && double(get_velocity().y) <= 0.0) || _swim_active(swimming)) {
			wing_flight->call(finish_method);
		}
		if (!headset_view) {
			crouching = false;
		}
		n_update_crouch(p_delta);
		if (!headset_view) {
			call(relax_air_view, p_delta, !bool(wing_flight->get(active_name)) && !_swim_active(swimming) ? descent : 0.0);
		} else {
			bob_offset = 0.0;
		}
		n_set_eye_y(eye_height + bob_offset);
		return;
	}

	const bool swimming_now = _swim_active(swimming);
	const bool wants_crouch = !swimming_now && !controls_locked && !typing_now && input_singleton->is_key_pressed(KEY_CTRL);
	crouching = wants_crouch || (!headset_view && crouching && bool(call(stand_blocked)));

	const bool was_floor = is_on_floor();
	const bool jump_pressed = input_singleton->is_action_just_pressed(move_jump);
	if (swimming_now) {
		Vector3 velocity = get_velocity();
		velocity.y = double(swimming->call(vertical_method, double(velocity.y), double(get_global_position().y), eye_height, !controls_locked && !typing_now && input_singleton->is_action_pressed(move_jump), p_delta));
		set_velocity(velocity);
	} else if (!headset_view && (jump_pressed || double(get(jump_left)) > 0.0) && bool(call(desktop_jump, p_delta, jump_pressed, was_floor))) {
		Vector3 velocity = get_velocity();
		velocity.y = jump_velocity;
		set_velocity(velocity);
	} else if (!was_floor) {
		Vector3 velocity = get_velocity();
		velocity.y = double(velocity.y) - gravity * p_delta;
		set_velocity(velocity);
	} else if (headset_view && !controls_locked && !typing_now && jump_pressed && !crouching) {
		Vector3 velocity = get_velocity();
		velocity.y = jump_velocity;
		set_velocity(velocity);
	}

	const bool strolling = n_walking() && !sprint_now;
	double speed = crouching ? crouch_speed : (sprint_now ? sprint_speed : (strolling ? stroll_speed : walk_speed));
	Object *companion_pace = _member_object(companion_pace_name);
	if (companion_pace != nullptr && bool(companion_pace->get(enabled_name)) && !crouching && !strolling) {
		speed = double(companion_pace->call(speed_method, this, p_delta));
	}
	if (_swim_active(swimming)) {
		speed = double(swimming->get(speed_const));
	}
	const bool desktop = !headset_view && !swimming_now && !controls_locked;
	if (desktop) {
		set_velocity(n_desktop_velocity(get_velocity(), dir, speed, p_delta));
	} else if (dir != Vector3()) {
		Vector3 velocity = get_velocity();
		velocity.x = double(dir.x) * speed + double(drunk_drift.x);
		velocity.z = double(dir.z) * speed + double(drunk_drift.z);
		set_velocity(velocity);
	} else {
		Vector3 velocity = get_velocity();
		velocity.x = move_toward_d(double(velocity.x), 0.0, speed * 4.0 * p_delta);
		velocity.z = move_toward_d(double(velocity.z), 0.0, speed * 4.0 * p_delta);
		set_velocity(velocity);
	}
	const Vector3 attempted = get_velocity();
	const double previous_y = get_global_position().y;
	bool stepped = false;
	Object *ground_step = _member_object(ground_step_name);
	if (_swim_active(swimming) || controls_locked || dir == Vector3()) {
		if (ground_step != nullptr) {
			ground_step->call(reset_method);
		}
	} else if (desktop && is_on_wall() && was_floor && attempted.y <= 0.01) {
		stepped = bool(call(desktop_wall_step, p_delta));
	} else if (ground_step != nullptr) {
		stepped = bool(ground_step->call(move_method, this, p_delta));
	}
	if (!stepped) {
		move_and_slide();
	}
	if (desktop && (stepped || was_floor != is_on_floor())) {
		call(desktop_floor_change, was_floor, double(attempted.y), previous_y, stepped);
	}
	if (body_contact.is_null()) {
		body_contact = ResourceLoader::get_singleton()->load("res://player/pony_body_contact.gd");
	}
	if (body_contact.is_valid()) {
		body_contact->call(transfer_method, this, attempted, p_delta);
	}

	n_update_crouch(p_delta);
	if (!headset_view && bool(get(clip_stride))) {
		call(stride_bob, p_delta);
	} else {
		n_update_bob(p_delta, speed, swimming);
	}
	n_set_eye_y(eye_height + bob_offset);
}

void DesktopPlayerNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("native_physics_process", "delta"), &DesktopPlayerNative::native_physics_process);

#define DPN_BIND(m_variant_type, m_name, m_member, m_usage)                                                                  \
	ClassDB::bind_method(D_METHOD("_np_set_" #m_member, "value"), &DesktopPlayerNative::_np_set_##m_member);              \
	ClassDB::bind_method(D_METHOD("_np_get_" #m_member), &DesktopPlayerNative::_np_get_##m_member);                       \
	ADD_PROPERTY(PropertyInfo(m_variant_type, m_name, PROPERTY_HINT_NONE, "", m_usage), "_np_set_" #m_member, "_np_get_" #m_member);

#define DPN_BIND_OBJECT(m_name, m_member, m_class)                                                                          \
	ClassDB::bind_method(D_METHOD("_np_set_" #m_member, "value"), &DesktopPlayerNative::_np_set_##m_member);              \
	ClassDB::bind_method(D_METHOD("_np_get_" #m_member), &DesktopPlayerNative::_np_get_##m_member);                       \
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, m_name, PROPERTY_HINT_NODE_TYPE, m_class, PROPERTY_USAGE_NONE, m_class), "_np_set_" #m_member, "_np_get_" #m_member);

	// Were @export in the script.
	DPN_BIND(Variant::FLOAT, "walk_speed", walk_speed, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "sprint_speed", sprint_speed, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "crouch_speed", crouch_speed, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "stroll_speed", stroll_speed, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "fly_speed", fly_speed, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "jump_velocity", jump_velocity, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::BOOL, "bob_enabled", bob_enabled, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "bob_frequency", bob_frequency, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "bob_amplitude", bob_amplitude, PROPERTY_USAGE_DEFAULT)
	DPN_BIND(Variant::FLOAT, "bob_sprint_scale", bob_sprint_scale, PROPERTY_USAGE_DEFAULT)

	DPN_BIND(Variant::BOOL, "walk_toggled", walk_toggled, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_walk_key_down", walk_key_down, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_walk_key_since", walk_key_since, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "sprint_toggle", sprint_toggle, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "sprint_toggled", sprint_toggled, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_sprint_key_down", sprint_key_down, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_sprinting", sprinting, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "auto_running", auto_running, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_auto_key_down", auto_key_down, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "headset_view", headset_view, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "view_hold", view_hold, PROPERTY_USAGE_NONE)
	DPN_BIND_OBJECT("form_driver", form_driver, "Node")
	DPN_BIND(Variant::BOOL, "flying", flying, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "fly_multiplier", fly_multiplier, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "noclip", noclip, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "wing_sandals_equipped", wing_sandals_equipped, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_wing_air_time", wing_air_time, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "controls_locked", controls_locked, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::VECTOR3, "drunk_drift", drunk_drift, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_space_hold", space_hold, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_slept_hold", slept_hold, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "crouching", crouching, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_pitch", pitch, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_gravity", gravity, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_stand_eye", stand_eye, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_eye_height", eye_height, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_stand_capsule_height", stand_capsule_height, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_bob_phase", bob_phase, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::FLOAT, "_bob_offset", bob_offset, PROPERTY_USAGE_NONE)
	DPN_BIND_OBJECT("seat", seat, "Node3D")
	DPN_BIND(Variant::FLOAT, "_seated_eye", seated_eye, PROPERTY_USAGE_NONE)
	DPN_BIND_OBJECT("_couch_rest", couch_rest, "Node")
	DPN_BIND(Variant::BOOL, "_rest_held", rest_held, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_q_held", q_held, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::VECTOR2, "_look_pending", look_pending, PROPERTY_USAGE_NONE)
	DPN_BIND(Variant::BOOL, "_typing", typing_now, PROPERTY_USAGE_NONE)

#undef DPN_BIND
#undef DPN_BIND_OBJECT
}

} // namespace godot
