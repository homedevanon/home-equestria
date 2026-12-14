// excitement.gd calm beat in C++ (see excitement_native.h).
#include "excitement_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/node_path.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

using namespace godot;

namespace {

// The live object behind an id, or null once it is freed (GDScript is_instance_valid()).
Object *excite_object_of(ObjectID id) {
	return id.is_valid() ? ObjectDB::get_instance(uint64_t(id)) : nullptr;
}

// A Variant's object, or null when it holds none or a freed one (read through its id, never
// through the stored pointer, which dangles after a free).
Object *excite_variant_object(const Variant &v) {
	if (v.get_type() != Variant::OBJECT) {
		return nullptr;
	}
	return excite_object_of(ObjectID(v));
}

} // namespace

void PonyExcitementNative::set_mare(Node3D *p_value) {
	mare = p_value != nullptr ? ObjectID(p_value->get_instance_id()) : ObjectID();
}
Node3D *PonyExcitementNative::get_mare() const {
	return Object::cast_to<Node3D>(excite_object_of(mare));
}
void PonyExcitementNative::set_affection_node(Node *p_value) {
	affection_node = p_value != nullptr ? ObjectID(p_value->get_instance_id()) : ObjectID();
}
Node *PonyExcitementNative::get_affection_node() const {
	return Object::cast_to<Node>(excite_object_of(affection_node));
}

// excitement.gd _script_calm_beat() with BEAT_CACHE on: the same tests in the same order, the same
// engine and script reads (Affection's kind, then her touch_body's petting, then its pet_region
// only while petting), the same writes (_affection_node, then _spark = 0 when calm).
bool PonyExcitementNative::_calm_beat() {
	if (until != 0.0 || petted != 0.0 || shown || hoof != 0 || raise_leg != -1 || flutter >= 0.0) {
		return false;
	}
	Node3D *m = get_mare();
	if (m == nullptr) {
		return false;
	}
	static const NodePath affection_path("Affection");
	static const StringName kind_name("kind");
	static const StringName touch_body_name("touch_body");
	static const StringName petting_name("petting");
	static const StringName pet_region_name("pet_region");
	static const String kiss("kiss");
	static const String head("head");
	static const String neck("neck");
	static const String mane("mane");

	Node *cached = get_affection_node();
	Node *affection = (cached != nullptr && cached->get_parent() == m) ? cached : m->get_node_or_null(affection_path);
	if (affection != nullptr) {
		affection_node = ObjectID(affection->get_instance_id());
		if (affection->get(kind_name).stringify() == kiss) {
			return false;
		}
	}
	Object *touch = excite_variant_object(m->get(touch_body_name));
	if (touch != nullptr && Object::cast_to<Node>(touch) != nullptr && touch->get(petting_name).booleanize()) {
		const String region = touch->get(pet_region_name).stringify();
		if (region == head || region == neck || region == mane) {
			return false;
		}
	}
	spark = 0.0;
	return true;
}

// The Beat timer's callback (NATIVE_CALM): calm beats end here; any other beat runs the rest of
// excitement.gd _on_beat() in script.
void PonyExcitementNative::_native_beat() {
	if (_calm_beat()) {
		return;
	}
	static const StringName after_calm("_beat_after_calm");
	call(after_calm);
}

void PonyExcitementNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("_calm_beat"), &PonyExcitementNative::_calm_beat);
	ClassDB::bind_method(D_METHOD("_native_beat"), &PonyExcitementNative::_native_beat);
	ClassDB::bind_method(D_METHOD("set_mare", "value"), &PonyExcitementNative::set_mare);
	ClassDB::bind_method(D_METHOD("get_mare"), &PonyExcitementNative::get_mare);
	ClassDB::bind_method(D_METHOD("set_until", "value"), &PonyExcitementNative::set_until);
	ClassDB::bind_method(D_METHOD("get_until"), &PonyExcitementNative::get_until);
	ClassDB::bind_method(D_METHOD("set_petted", "value"), &PonyExcitementNative::set_petted);
	ClassDB::bind_method(D_METHOD("get_petted"), &PonyExcitementNative::get_petted);
	ClassDB::bind_method(D_METHOD("set_shown", "value"), &PonyExcitementNative::set_shown);
	ClassDB::bind_method(D_METHOD("get_shown"), &PonyExcitementNative::get_shown);
	ClassDB::bind_method(D_METHOD("set_hoof", "value"), &PonyExcitementNative::set_hoof);
	ClassDB::bind_method(D_METHOD("get_hoof"), &PonyExcitementNative::get_hoof);
	ClassDB::bind_method(D_METHOD("set_raise_leg", "value"), &PonyExcitementNative::set_raise_leg);
	ClassDB::bind_method(D_METHOD("get_raise_leg"), &PonyExcitementNative::get_raise_leg);
	ClassDB::bind_method(D_METHOD("set_flutter", "value"), &PonyExcitementNative::set_flutter);
	ClassDB::bind_method(D_METHOD("get_flutter"), &PonyExcitementNative::get_flutter);
	ClassDB::bind_method(D_METHOD("set_spark", "value"), &PonyExcitementNative::set_spark);
	ClassDB::bind_method(D_METHOD("get_spark"), &PonyExcitementNative::get_spark);
	ClassDB::bind_method(D_METHOD("set_affection_node", "value"), &PonyExcitementNative::set_affection_node);
	ClassDB::bind_method(D_METHOD("get_affection_node"), &PonyExcitementNative::get_affection_node);
	// The script's variables, same names; not stored or shown (they were plain script variables).
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "mare", PROPERTY_HINT_NODE_TYPE, "Node3D", PROPERTY_USAGE_NONE, "Node3D"), "set_mare", "get_mare");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_until", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_until", "get_until");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_petted", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_petted", "get_petted");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "_shown", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_shown", "get_shown");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "_hoof", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_hoof", "get_hoof");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "_raise_leg", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_raise_leg", "get_raise_leg");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_flutter", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_flutter", "get_flutter");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_spark", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_spark", "get_spark");
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "_affection_node", PROPERTY_HINT_NODE_TYPE, "Node", PROPERTY_USAGE_NONE, "Node"), "set_affection_node", "get_affection_node");
}
