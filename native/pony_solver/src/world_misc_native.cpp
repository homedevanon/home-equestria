// InteriorRangeNative and WaterContactNative: see world_misc_native.h.
#include "world_misc_native.h"

#include <godot_cpp/classes/geometry_instance3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/node_path.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include <limits>

using namespace godot;

// interior_range.gd constants (kept in step with the script).
static constexpr double PULL_RANGE = 40.0;
static constexpr double PULL_FADE = 8.0;
static constexpr double SHUT_BACK_RANGE = 60.0;
static constexpr double SHUT_BACK_MARGIN = 6.0;
static constexpr double DOOR_SHUT = 0.02;

void InteriorRangeNative::_bind_methods() {
	ClassDB::bind_static_method("InteriorRangeNative", D_METHOD("native_tend_door_detail", "context", "doors"),
			&InteriorRangeNative::native_tend_door_detail);
}

// Where the script would stop on a runtime type error, this stops too (same writes done before it).
void InteriorRangeNative::native_tend_door_detail(Node *context, Dictionary doors) {
	static const StringName house_doors("house_doors");
	static const StringName opening_angle("opening_angle");
	static const NodePath pull_handles("PullHandles");
	static const NodePath back_parts[2] = { NodePath("LeafThickness"), NodePath("InsideArtwork") };
	static const String open_key("open");
	static const String parts_key("parts");

	ERR_FAIL_NULL(context);
	Node *house = context->get_parent();
	if (house == nullptr) {
		return;
	}
	if (doors.is_empty()) {
		TypedArray<Node> children = house->get_children();
		for (int64_t i = 0; i < children.size(); i++) {
			Node *child = Object::cast_to<Node>(children[i]);
			if (child == nullptr) {
				continue;
			}
			if (child->is_in_group(house_doors) && child->has_method(opening_angle)) {
				Dictionary entry;
				entry[open_key] = -1;
				entry[parts_key] = Dictionary();
				doors[child] = entry;
			}
		}
		if (doors.is_empty()) {
			return;
		}
	}
	const Array door_keys = doors.keys();
	for (int64_t d = 0; d < door_keys.size(); d++) {
		const Variant door = door_keys[d];
		Object *door_object = door.get_validated_object(); // is_instance_valid(door)
		if (door_object == nullptr) {
			continue;
		}
		Node3D *leaf = Object::cast_to<Node3D>(door_object);
		ERR_FAIL_NULL_MSG(leaf, "tend_door_detail: a door is not a Node3D.");
		const Variant entry_v = doors[door];
		ERR_FAIL_COND_MSG(entry_v.get_type() != Variant::DICTIONARY, "tend_door_detail: door entry is not a Dictionary.");
		Dictionary entry = entry_v;
		// The door builds its pulls deferred (and can rebuild them): set the range when they appear.
		GeometryInstance3D *pulls = Object::cast_to<GeometryInstance3D>(leaf->get_node_or_null(pull_handles));
		if (pulls != nullptr && (double)pulls->get_visibility_range_end() != PULL_RANGE) {
			pulls->set_visibility_range_end(PULL_RANGE);
			pulls->set_visibility_range_end_margin(PULL_FADE);
			pulls->set_visibility_range_fade_mode(GeometryInstance3D::VISIBILITY_RANGE_FADE_SELF);
		}
		ERR_FAIL_COND_MSG(!entry.has(parts_key), "tend_door_detail: door entry has no parts.");
		const Variant parts_v = entry[parts_key];
		ERR_FAIL_COND_MSG(parts_v.get_type() != Variant::DICTIONARY, "tend_door_detail: parts is not a Dictionary.");
		Dictionary parts = parts_v;
		if (parts.is_empty()) {
			for (int p = 0; p < 2; p++) {
				GeometryInstance3D *part = Object::cast_to<GeometryInstance3D>(leaf->get_node_or_null(back_parts[p]));
				if (part != nullptr) {
					Array own;
					own.push_back((double)part->get_visibility_range_end());
					own.push_back((double)part->get_visibility_range_end_margin());
					own.push_back((int64_t)part->get_visibility_range_fade_mode());
					parts[part] = own;
				}
			}
		}
		const int64_t open = Math::abs((double)leaf->call(opening_angle)) >= DOOR_SHUT ? 1 : 0;
		ERR_FAIL_COND_MSG(!entry.has(open_key), "tend_door_detail: door entry has no open state.");
		if (open == (int64_t)entry[open_key]) {
			continue;
		}
		entry[open_key] = open;
		const Array part_keys = parts.keys();
		for (int64_t k = 0; k < part_keys.size(); k++) {
			const Variant key = part_keys[k];
			Object *key_object = key.get_validated_object(); // is_instance_valid(key)
			if (key_object == nullptr) {
				continue;
			}
			GeometryInstance3D *gi = Object::cast_to<GeometryInstance3D>(key_object);
			ERR_FAIL_NULL_MSG(gi, "tend_door_detail: a part is not a GeometryInstance3D.");
			const Variant own_v = parts[key];
			ERR_FAIL_COND_MSG(own_v.get_type() != Variant::ARRAY, "tend_door_detail: part ranges are not an Array.");
			const Array own = own_v;
			const double end = own[0];
			if (open == 0 && (end <= 0.0 || end > SHUT_BACK_RANGE)) {
				gi->set_visibility_range_end(SHUT_BACK_RANGE);
				gi->set_visibility_range_end_margin(SHUT_BACK_MARGIN);
				gi->set_visibility_range_fade_mode(GeometryInstance3D::VISIBILITY_RANGE_FADE_DISABLED);
			} else {
				gi->set_visibility_range_end(end);
				gi->set_visibility_range_end_margin((double)own[1]);
				gi->set_visibility_range_fade_mode((GeometryInstance3D::VisibilityRangeFadeMode)(int64_t)own[2]);
			}
		}
	}
}

// water_contact.gd MASK.
static constexpr uint32_t WATER_MASK = 1u << 15;

void WaterContactNative::_bind_methods() {
	ClassDB::bind_static_method("WaterContactNative", D_METHOD("native_surface_above", "space", "point"),
			&WaterContactNative::native_surface_above);
}

double WaterContactNative::native_surface_above(PhysicsDirectSpaceState3D *space, const Vector3 &point) {
	static const String position_key("position");
	const double no_surface = -std::numeric_limits<double>::infinity();
	if (!point.is_finite()) {
		return no_surface;
	}
	ERR_FAIL_NULL_V(space, no_surface);
	// One new query per call, as the script made: the instance id sequence stays the same.
	Ref<PhysicsRayQueryParameters3D> query =
			PhysicsRayQueryParameters3D::create(point + Vector3(0.0, 1.0, 0.0) * 2048.0, point, WATER_MASK);
	query->set_hit_back_faces(true);
	const Dictionary hit = space->intersect_ray(query);
	if (hit.is_empty()) {
		return no_surface;
	}
	const Vector3 at = hit[position_key];
	return (double)at.y;
}
