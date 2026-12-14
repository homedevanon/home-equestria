#include "pony_life_queries_native.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <array>
#include <cmath>

namespace godot {

namespace {

bool read_position(const Variant &p_value, Vector3 &r_position) {
	if (p_value.get_type() != Variant::ARRAY) {
		return false;
	}
	const Array xyz = p_value;
	if (xyz.size() != 3) {
		return false;
	}
	for (int axis = 0; axis < 3; ++axis) {
		const Variant &value = xyz[axis];
		if (value.get_type() != Variant::FLOAT && value.get_type() != Variant::INT) {
			return false;
		}
		r_position[axis] = real_t(double(value));
	}
	return r_position.is_finite();
}

} // namespace

void PonyLifeQueriesNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("local_places", "ids", "places", "resident", "region", "origin"),
			&PonyLifeQueriesNative::local_places);
	ClassDB::bind_method(D_METHOD("has_settled_peer", "residents", "activities", "resident", "region", "position"),
			&PonyLifeQueriesNative::has_settled_peer);
}

Variant PonyLifeQueriesNative::local_places(const Array &p_ids, const Dictionary &p_places, const String &p_resident,
		const Variant &p_region, const Vector3 &p_origin) const {
	// IDs are already in Godot's key order. Equal distances keep that order.
	std::array<double, 3> distances{};
	std::array<int64_t, 3> nearest{};
	size_t count = 0;
	Array homes;
	const Variant home_tag = String("home:") + p_resident;
	const Variant region_key = String("region");
	const Variant enabled_key = String("enabled");
	const Variant reserved_key = String("reserved");
	const Variant position_key = String("position");
	const Variant tags_key = String("tags");
	for (int64_t i = 0; i < p_ids.size(); ++i) {
		const Variant id = p_ids[i];
		const Variant value = p_places.get(id, Variant());
		if (value.get_type() != Variant::DICTIONARY) {
			return Variant();
		}
		const Dictionary place = value;
		if (place.get(region_key, Variant()) != p_region) {
			continue;
		}
		const Variant enabled = place.get(enabled_key, Variant());
		const Variant reserved = place.get(reserved_key, Variant());
		if (enabled.get_type() != Variant::BOOL || reserved.get_type() != Variant::ARRAY) {
			return Variant();
		}
		if (!bool(enabled) || !Array(reserved).is_empty()) {
			continue;
		}
		Vector3 position;
		if (!read_position(place.get(position_key, Variant()), position)) {
			return Variant();
		}
		const double distance = p_origin.distance_squared_to(position);
		if (!std::isfinite(distance)) {
			return Variant();
		}
		size_t slot = 0;
		while (slot < count && distances[slot] <= distance) {
			++slot;
		}
		if (slot < nearest.size()) {
			count = std::min(count + 1, nearest.size());
			for (size_t j = count - 1; j > slot; --j) {
				distances[j] = distances[j - 1];
				nearest[j] = nearest[j - 1];
			}
			distances[slot] = distance;
			nearest[slot] = i;
		}
		const Variant tags = place.get(tags_key, Variant());
		if (tags.get_type() != Variant::ARRAY) {
			return Variant();
		}
		if (Array(tags).has(home_tag)) {
			homes.append(id);
		}
	}
	Array result;
	for (size_t i = 0; i < count; ++i) {
		result.append(p_ids[nearest[i]]);
	}
	for (int64_t i = 0; i < homes.size(); ++i) {
		if (!result.has(homes[i])) {
			result.append(homes[i]);
		}
	}
	return result;
}

Variant PonyLifeQueriesNative::has_settled_peer(const Dictionary &p_residents, const Dictionary &p_activities,
		const String &p_resident, const Variant &p_region, const Array &p_position) const {
	Vector3 position;
	if (!read_position(p_position, position)) {
		return Variant();
	}
	const Variant resident_id = p_resident;
	const Variant spending_time = String("spending_time");
	const Variant empty_activity = Dictionary();
	const Variant id_key = String("id");
	const Variant region_key = String("region");
	const Variant activity_key = String("activity");
	const Variant stage_key = String("stage");
	const Variant position_key = String("position");
	const Variant residents = p_residents;
	Variant cursor;
	bool valid = false;
	for (bool has_peer = residents.iter_init(cursor, valid); valid && has_peer;
			has_peer = residents.iter_next(cursor, valid)) {
		const Variant key = residents.iter_get(cursor, valid);
		if (!valid) {
			return Variant();
		}
		const Variant value = p_residents.get(key, Variant());
		if (value.get_type() != Variant::DICTIONARY) {
			return Variant();
		}
		const Dictionary peer = value;
		if (peer.get(id_key, Variant()) == resident_id || peer.get(region_key, Variant()) != p_region) {
			continue;
		}
		const Variant activity = p_activities.get(peer.get(activity_key, Variant()), empty_activity);
		if (activity.get_type() != Variant::DICTIONARY) {
			return Variant();
		}
		if (Dictionary(activity).get(stage_key, spending_time) != spending_time) {
			continue;
		}
		Vector3 peer_position;
		if (!read_position(peer.get(position_key, Variant()), peer_position)) {
			return Variant();
		}
		if (peer_position.distance_to(position) < 35.0) {
			return true;
		}
	}
	return valid ? Variant(false) : Variant();
}

} // namespace godot
