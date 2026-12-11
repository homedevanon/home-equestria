// Native base of pony_navigator.gd (unit navigator, 2026-12-07). See pony_navigator_native.h.
#include "pony_navigator_native.h"

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace godot {

namespace {

struct Names {
	StringName pony{ "pony" };
	StringName profile{ "profile" };
	StringName max_travel_speed{ "max_travel_speed" };
};

Names &names() {
	static Names value;
	return value;
}

} // namespace

// pony_navigator.gd _script_on_safe_velocity, line for line:
//   _safe_velocity = Vector3(value.x, 0.0, value.z).limit_length(pony.profile.max_travel_speed)
//   _avoid_frame = Engine.get_physics_frames()
//   _avoid_answer_intent = _avoid_submit_intent
// Where the script would stop on an error (no pony, no profile, no speed), this stops before
// changing anything, as the script did.
void PonyNavigatorNative::on_safe_velocity(const Vector3 &p_value) {
	Names &n = names();
	const Variant pony_value = get(n.pony);
	Object *pony = pony_value.get_type() == Variant::OBJECT ? pony_value.get_validated_object() : nullptr;
	if (pony == nullptr) {
		UtilityFunctions::push_error("PonyNavigatorNative._on_safe_velocity: navigator has no pony");
		return;
	}
	const Variant profile_value = pony->get(n.profile);
	Object *profile = profile_value.get_type() == Variant::OBJECT ? profile_value.get_validated_object() : nullptr;
	if (profile == nullptr) {
		UtilityFunctions::push_error("PonyNavigatorNative._on_safe_velocity: pony has no profile");
		return;
	}
	const Variant limit = profile->get(n.max_travel_speed);
	if (limit.get_type() != Variant::FLOAT && limit.get_type() != Variant::INT) {
		UtilityFunctions::push_error("PonyNavigatorNative._on_safe_velocity: profile has no max_travel_speed");
		return;
	}
	safe_velocity = Vector3(p_value.x, 0.0, p_value.z).limit_length(real_t(double(limit)));
	avoid_frame = int64_t(Engine::get_singleton()->get_physics_frames());
	avoid_answer_intent = avoid_submit_intent;
}

void PonyNavigatorNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("_on_safe_velocity", "value"), &PonyNavigatorNative::on_safe_velocity);
	ClassDB::bind_method(D_METHOD("set_safe_velocity", "value"), &PonyNavigatorNative::set_safe_velocity);
	ClassDB::bind_method(D_METHOD("get_safe_velocity"), &PonyNavigatorNative::get_safe_velocity);
	ClassDB::bind_method(D_METHOD("set_avoid_frame", "value"), &PonyNavigatorNative::set_avoid_frame);
	ClassDB::bind_method(D_METHOD("get_avoid_frame"), &PonyNavigatorNative::get_avoid_frame);
	ClassDB::bind_method(D_METHOD("set_avoid_submit_intent", "value"), &PonyNavigatorNative::set_avoid_submit_intent);
	ClassDB::bind_method(D_METHOD("get_avoid_submit_intent"), &PonyNavigatorNative::get_avoid_submit_intent);
	ClassDB::bind_method(D_METHOD("set_avoid_answer_intent", "value"), &PonyNavigatorNative::set_avoid_answer_intent);
	ClassDB::bind_method(D_METHOD("get_avoid_answer_intent"), &PonyNavigatorNative::get_avoid_answer_intent);
	ADD_PROPERTY(PropertyInfo(Variant::VECTOR3, "_safe_velocity", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_safe_velocity", "get_safe_velocity");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "_avoid_frame", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_avoid_frame", "get_avoid_frame");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "_avoid_submit_intent", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_avoid_submit_intent", "get_avoid_submit_intent");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "_avoid_answer_intent", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_avoid_answer_intent", "get_avoid_answer_intent");
}

} // namespace godot
