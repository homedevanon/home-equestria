// player/desktop_anon.gd frame pass in C++ (CPU port 2026-12-07, unit desktop_player). See the header.
// Float maths keeps the script's order and types: scalars are doubles (GDScript float), vectors are
// real_t, and each `vector * scalar` step converts the scalar to real_t on its own, as the Variant
// operator does (so `v * a * b` is never folded into `v * (a * b)`).

#include "desktop_anon_native.h"

#include <godot_cpp/classes/camera3d.hpp>
#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <cmath>
#include <limits>

namespace godot {

namespace {

// desktop_anon.gd constants.
constexpr double CONTACT_TIME = .28;
constexpr double BOOP_REACH = .55;
constexpr double BOOP_RETURN = .5;
constexpr double BOOP_TILT = .45;

const Vector3 V_UP(0, 1, 0);
const Vector3 V_DOWN(0, -1, 0);
const Vector3 V_FORWARD(0, 0, -1);

inline Object *valid_object(const Variant &p_value) {
	return p_value.get_type() == Variant::OBJECT ? p_value.get_validated_object() : nullptr;
}

// `a == b` with GDScript's semantics (the engine's operator). godot-cpp's Variant::operator== returns
// false for any two types that differ (String "rub" against StringName &"rub", for one).
inline bool gd_eq(const Variant &p_a, const Variant &p_b) {
	bool valid = false;
	Variant result;
	Variant::evaluate(Variant::OP_EQUAL, p_a, p_b, result, valid);
	return bool(result);
}

// Vector3 * float in GDScript: the float becomes real_t, then each component is multiplied.
inline Vector3 vmul(const Vector3 &p_v, double p_s) {
	return p_v * (real_t)p_s;
}

} // namespace

void DesktopAnonNative::_read_constants() {
	// const PUNCH := preload(...), const FORM := preload(...), FORM.PONY_FORM_GROUP: the script's own
	// constants (GDScriptInstance::get answers constants too), so the same resources.
	static const StringName punch_name("PUNCH");
	static const StringName form_name("FORM");
	static const StringName group_name("PONY_FORM_GROUP");
	constants_read = true;
	punch = get(punch_name);
	form = get(form_name);
	if (form.is_valid()) {
		pony_form_group = StringName(form->get_script_constant_map().get(group_name, Variant()));
	}
}

// cancel_action()
void DesktopAnonNative::n_cancel_action() {
	static const StringName action_finished("action_finished");
	const String previous = kind;
	kind = String();
	from_frame = Variant();
	elapsed = 0.0;
	torso_yaw = 0.0;
	torso_forward = 0.0;
	if (!previous.is_empty()) {
		emit_signal(action_finished, previous);
	}
}

// _advance_trimmed(delta), statement for statement.
void DesktopAnonNative::native_advance_trimmed(double p_delta) {
	static const StringName model_scale_name("model_scale");
	static const StringName couch_rest_frame_name("couch_rest_frame");
	static const StringName controls_locked_name("controls_locked");
	static const StringName reset_desktop_pose_name("reset_desktop_pose");
	static const StringName interaction_hand_name("interaction_hand");
	static const StringName motion_hand_marker_name("motion_hand_marker");
	static const StringName motion_amount_name("motion_amount");
	static const StringName set_grip_name("set_grip");
	static const StringName set_trigger_name("set_trigger");
	static const StringName active_name("active");
	static const StringName is_pony_name("is_pony");
	static const StringName action_contact_name("action_contact");
	static const String s_left("left");
	static const String s_right("right");
	static const String s_punch("punch");
	static const String s_slap("slap");
	static const String s_boop("boop");
	static const String s_pet("pet");
	static const String s_read("read");
	static const Variant v_tip(String("tip"));
	static const Variant v_wrist(String("wrist"));
	static const Variant v_frame(String("frame"));
	static const Variant v_kind(String("kind"));
	static const Variant v_rub(String("rub"));
	static const Variant v_read(String("read"));
	static const Variant v_true(true);

	if (!constants_read) {
		_read_constants();
	}

	// if not is_instance_valid(camera) or not is_instance_valid(avatar) or not camera.global_transform.is_finite(): return
	Camera3D *cam = Object::cast_to<Camera3D>(valid_object(camera));
	if (cam == nullptr) {
		return;
	}
	Node3D *av = Object::cast_to<Node3D>(valid_object(avatar));
	if (av == nullptr || !cam->get_global_transform().is_finite()) {
		return;
	}
	SceneTree *tree = get_tree();
	Node *form_driver = tree != nullptr ? tree->get_first_node_in_group(pony_form_group) : nullptr;
	bool human = true;
	if (form_driver != nullptr) {
		if (form.is_null()) {
			return; // the script stops here with an error
		}
		// not FORM.is_pony(FORM.active(tree))
		human = !bool(form->call(is_pony_name, form->call(active_name, tree)));
	}
	const bool shown = enabled && human;
	if (av->is_visible() != shown) {
		av->set_visible(shown);
	}
	if (avatar_processing != shown) {
		avatar_processing = shown;
		av->set_process_mode(avatar_processing ? Node::PROCESS_MODE_INHERIT : Node::PROCESS_MODE_DISABLED);
		if (avatar_processing) {
			av->call(reset_desktop_pose_name);
		}
	}
	if (!av->is_visible()) {
		n_cancel_action();
		return;
	}
	Node3D *body = Object::cast_to<Node3D>(valid_object(player_body));
	if (body != nullptr) {
		// This rig is top level. Reassigning the same position makes the
		// entire avatar subtree update again between physics ticks.
		const Vector3 at = body->get_global_position();
		if (get_global_position() != at) {
			set_global_position(at);
		}
	}
	const Transform3D view = cam->get_global_transform();
	const Vector3 view_x = view.basis.get_column(0);
	const Vector3 flat_right = Vector3(view_x.x, 0, view_x.z).normalized();
	const Vector3 forward = V_UP.cross(flat_right).normalized();
	const Basis frame(flat_right, V_UP, -forward);
	const double scale = double(av->get(model_scale_name));
	const Vector3 eye = view.origin;
	bool busy = !kind.is_empty();
	if (busy) {
		bool cancel = double(eye.distance_to(start_eye)) > .2 * scale || double((-view.basis.get_column(2)).dot(start_forward)) < .70;
		if (!cancel) {
			Node3D *locked_body = Object::cast_to<Node3D>(valid_object(player_body));
			cancel = locked_body != nullptr && gd_eq(locked_body->get(controls_locked_name), v_true);
		}
		if (cancel) {
			n_cancel_action();
			busy = false;
		} else {
			elapsed += Math::max(p_delta, 0.0);
		}
	}
	double contact_amount = 0.0;
	Vector3 active_offset;
	Vector3 helper_offset;
	torso_yaw = 0.0;
	torso_forward = 0.0;
	if (busy && (kind == s_punch || kind == s_slap)) {
		if (punch.is_null()) {
			return; // the script stops here with an error
		}
		contact_amount = double(punch->value_track_interpolate(0, elapsed));
		active_offset = punch->value_track_interpolate(1, elapsed);
		helper_offset = punch->value_track_interpolate(2, elapsed);
		torso_yaw = double(punch->value_track_interpolate(3, elapsed)) * (active_side == s_right ? 1.0 : -1.0);
		torso_forward = double(punch->value_track_interpolate(4, elapsed)) * scale;
	} else if (busy) {
		const double reach = kind == s_boop ? BOOP_REACH : .25;
		const double back = kind == s_boop ? BOOP_RETURN : .20;
		contact_amount = Math::smoothstep(0.0, reach, elapsed) * (1.0 - Math::smoothstep(duration - back, duration, elapsed));
		torso_forward = contact_amount * .018 * scale;
	}
	if (!gd_eq(avatar, marker_avatar)) {
		marker_avatar = avatar;
		avatar_has_marker = av->has_method(motion_hand_marker_name);
	}
	const Variant couch_frame = av->get(couch_rest_frame_name);
	const bool couch_resting = valid_object(couch_frame) != nullptr;
	double animated_weight = std::numeric_limits<double>::quiet_NaN();
	for (int side_index = 0; side_index < 2; side_index++) {
		const String &side = side_index == 0 ? s_left : s_right;
		const double sign_side = side == s_right ? 1.0 : -1.0;
		if (!point_forward.has(side) && !busy) {
			const Dictionary visible_hand = av->call(interaction_hand_name, side);
			Node3D *previous_marker = Object::cast_to<Node3D>(valid_object(hands.get(side, Variant())));
			if (visible_hand.has(v_tip) && visible_hand.has(v_wrist)) {
				if (previous_marker == nullptr) {
					return; // the script stops here with an error
				}
				const Vector3 actual_forward = Vector3(visible_hand[v_tip]) - Vector3(visible_hand[v_wrist]);
				if (double(actual_forward.length_squared()) > .0001) {
					point_forward[side] = previous_marker->get_global_basis().inverse().xform(actual_forward).normalized();
					point_tip_local[side] = previous_marker->to_local(Vector3(visible_hand[v_tip])) / (real_t)Math::max(scale, .001);
				}
			}
		}
		const Vector3 rest(sign_side * .22, -.88, .01);
		Vector3 palm = eye + vmul(frame.xform(rest), scale);
		Basis hand_basis = frame;
		const Vector3 finger = point_forward.get(side, V_FORWARD);
		const Vector3 finger_world = frame.xform(finger).normalized();
		if (double(finger_world.cross(V_DOWN).length_squared()) > .000001) {
			hand_basis = Basis(Quaternion(finger_world, V_DOWN)) * frame;
		}
		const Variant animated_hand = avatar_has_marker ? av->call(motion_hand_marker_name, side) : Variant();
		if (animated_hand.get_type() == Variant::TRANSFORM3D && Transform3D(animated_hand).is_finite()) {
			const Transform3D animated = animated_hand;
			if (std::isnan(animated_weight)) {
				animated_weight = double(av->call(motion_amount_name));
			}
			palm = palm.lerp(animated.origin, (real_t)animated_weight);
			hand_basis = hand_basis.orthonormalized().slerp(animated.basis.orthonormalized(), (real_t)animated_weight);
		}
		double grip = .0;
		Variant trigger;
		Node3D *supported = Object::cast_to<Node3D>(valid_object(rest_hands.get(side, Variant())));
		if (couch_resting && supported != nullptr && supported->get_global_transform().is_finite()) {
			palm = supported->get_global_position();
			hand_basis = supported->get_global_basis().orthonormalized();
		}
		if (busy) {
			if (side == active_side) {
				if (from_frame.get_type() == Variant::TRANSFORM3D) {
					const Transform3D start = from_frame;
					palm = start.origin;
					hand_basis = start.basis.orthonormalized();
				}
				const double clearance = kind == s_boop ? .125 : (kind == s_punch ? .055 : .035);
				Vector3 surface = target + vmul(vmul(normal, clearance), scale);
				Vector3 boop_direction;
				if (kind == s_boop) {
					boop_direction = (Vector3(-normal.x, 0.0, -normal.z).normalized() + vmul(V_UP, BOOP_TILT)).normalized();
					surface = target - vmul(vmul(boop_direction, clearance), scale);
				}
				if (kind == s_pet) {
					surface += vmul(vmul(vmul(vmul(flat_right, std::sin((elapsed - .25) * Math_TAU * 2.0)), .045), contact_amount), scale);
				}
				const Vector3 variation(0, double((sequence % 3) - 1) * .012, 0);
				palm = (palm + vmul(frame.xform(active_offset + variation), scale)).lerp(surface, (real_t)contact_amount);
				Vector3 toward;
				if (kind == s_boop) {
					toward = boop_direction;
				} else {
					toward = (surface - palm).normalized();
					if (double(toward.length_squared()) < .5) {
						toward = -normal;
					}
				}
				if (std::abs(double(toward.dot(V_UP))) < .95) {
					Basis contact_basis = Basis::looking_at(toward, V_UP);
					if (kind == s_boop && point_forward.has(side)) {
						contact_basis = contact_basis * Basis(Quaternion(Vector3(point_forward[side]), V_FORWARD));
						contact_basis = Basis(toward.normalized(), (real_t)boop_roll) * contact_basis;
						if (point_tip_local.has(side)) {
							const Vector3 finger_contact = target - vmul(contact_basis.xform(Vector3(point_tip_local[side])), scale);
							palm += vmul(finger_contact - surface, contact_amount);
						}
					}
					if (kind == s_slap) {
						const Vector3 fingers = (V_UP - vmul(normal, double(normal.dot(V_UP)))).normalized();
						const Vector3 across = vmul(normal, side == s_right ? 1.0 : -1.0);
						contact_basis = Basis(across, -fingers.cross(across), -fingers);
					}
					hand_basis = hand_basis.slerp(contact_basis, (real_t)contact_amount);
				}
				grip = (kind == s_punch || kind == s_boop) ? 1.0 : .0;
				if (kind == s_boop) {
					trigger = 0.0;
				}
			} else {
				palm += vmul(frame.xform(helper_offset), scale);
				grip = kind == s_punch ? .65 : .15;
			}
		}
		if (holds.has(side)) {
			const Dictionary held = holds[side];
			const Transform3D held_frame = held[v_frame];
			palm = held_frame.origin;
			hand_basis = held_frame.basis.orthonormalized();
			grip = gd_eq(held[v_kind], v_rub) ? .0 : .55;
		}
		Node3D *marker = Object::cast_to<Node3D>(valid_object(hands.get(side, Variant())));
		if (marker == nullptr) {
			return; // the script stops here with an error
		}
		marker->set_global_transform(Transform3D(hand_basis, palm));
		av->call(set_grip_name, side, grip);
		av->call(set_trigger_name, side, trigger);
	}
	const Array held_sides = holds.keys();
	for (int64_t i = 0; i < held_sides.size(); i++) {
		const String side = held_sides[i];
		const Dictionary held = holds[side];
		const String helper_side = side == s_right ? s_left : s_right;
		if (gd_eq(held[v_kind], v_read) && !holds.has(helper_side) && !busy) {
			const Transform3D held_frame = held[v_frame];
			Node3D *helper = Object::cast_to<Node3D>(valid_object(hands.get(helper_side, Variant())));
			if (helper == nullptr) {
				return; // the script stops here with an error
			}
			helper->set_global_transform(Transform3D(held_frame.basis.orthonormalized(),
					held_frame.origin - vmul(vmul(vmul(held_frame.basis.get_column(0), side == s_right ? 1.0 : -1.0), .20), scale)));
			av->call(set_grip_name, helper_side, .4);
		}
	}
	if (busy && !contact_done && elapsed >= (kind == s_boop ? BOOP_REACH : CONTACT_TIME)) {
		contact_done = true;
		emit_signal(action_contact_name, kind, target, active_side);
	}
	if (busy && elapsed >= duration) {
		n_cancel_action();
	}
}

void DesktopAnonNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("native_advance_trimmed", "delta"), &DesktopAnonNative::native_advance_trimmed);

#define DAN_BIND(m_variant_type, m_name, m_member)                                                                \
	ClassDB::bind_method(D_METHOD("_na_set_" #m_member, "value"), &DesktopAnonNative::_na_set_##m_member);     \
	ClassDB::bind_method(D_METHOD("_na_get_" #m_member), &DesktopAnonNative::_na_get_##m_member);              \
	ADD_PROPERTY(PropertyInfo(m_variant_type, m_name, PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "_na_set_" #m_member, "_na_get_" #m_member);

#define DAN_BIND_OBJECT(m_name, m_member, m_class)                                                                \
	ClassDB::bind_method(D_METHOD("_na_set_" #m_member, "value"), &DesktopAnonNative::_na_set_##m_member);     \
	ClassDB::bind_method(D_METHOD("_na_get_" #m_member), &DesktopAnonNative::_na_get_##m_member);              \
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, m_name, PROPERTY_HINT_NODE_TYPE, m_class, PROPERTY_USAGE_NONE, m_class), "_na_set_" #m_member, "_na_get_" #m_member);

	DAN_BIND_OBJECT("avatar", avatar, "Node3D")
	DAN_BIND_OBJECT("camera", camera, "Camera3D")
	DAN_BIND_OBJECT("player_body", player_body, "Node3D")
	DAN_BIND(Variant::STRING, "active_side", active_side)
	DAN_BIND(Variant::DICTIONARY, "_hands", hands)
	DAN_BIND(Variant::DICTIONARY, "_holds", holds)
	DAN_BIND(Variant::DICTIONARY, "_rest_hands", rest_hands)
	DAN_BIND(Variant::STRING, "_kind", kind)
	DAN_BIND(Variant::VECTOR3, "_target", target)
	DAN_BIND(Variant::VECTOR3, "_normal", normal)
	DAN_BIND(Variant::FLOAT, "_elapsed", elapsed)
	DAN_BIND(Variant::FLOAT, "_duration", duration)
	DAN_BIND(Variant::BOOL, "_contact_done", contact_done)
	DAN_BIND(Variant::VECTOR3, "_start_eye", start_eye)
	DAN_BIND(Variant::VECTOR3, "_start_forward", start_forward)
	DAN_BIND(Variant::INT, "_sequence", sequence)
	DAN_BIND(Variant::FLOAT, "_torso_yaw", torso_yaw)
	DAN_BIND(Variant::FLOAT, "_torso_forward", torso_forward)
	DAN_BIND(Variant::BOOL, "_enabled", enabled)
	DAN_BIND(Variant::BOOL, "_avatar_processing", avatar_processing)
	DAN_BIND(Variant::DICTIONARY, "_point_forward", point_forward)
	DAN_BIND(Variant::DICTIONARY, "_point_tip_local", point_tip_local)
	// var _from_frame: Variant = null
	ClassDB::bind_method(D_METHOD("_na_set_from_frame", "value"), &DesktopAnonNative::_na_set_from_frame);
	ClassDB::bind_method(D_METHOD("_na_get_from_frame"), &DesktopAnonNative::_na_get_from_frame);
	ADD_PROPERTY(PropertyInfo(Variant::NIL, "_from_frame", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NIL_IS_VARIANT), "_na_set_from_frame", "_na_get_from_frame");
	DAN_BIND_OBJECT("_marker_avatar", marker_avatar, "Node3D")
	DAN_BIND(Variant::BOOL, "_avatar_has_marker", avatar_has_marker)
	DAN_BIND(Variant::FLOAT, "BOOP_ROLL", boop_roll)

#undef DAN_BIND
#undef DAN_BIND_OBJECT
}

} // namespace godot
