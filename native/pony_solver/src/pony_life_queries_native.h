#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

// Read-only queries over the current living-world state. A nil result asks the
// caller to use its script implementation for nonstandard records.
class PonyLifeQueriesNative : public RefCounted {
	GDCLASS(PonyLifeQueriesNative, RefCounted)

protected:
	static void _bind_methods();

public:
	Variant local_places(const Array &p_ids, const Dictionary &p_places, const String &p_resident,
			const Variant &p_region, const Vector3 &p_origin) const;
	Variant has_settled_peer(const Dictionary &p_residents, const Dictionary &p_activities, const String &p_resident,
			const Variant &p_region, const Array &p_position) const;
};

} // namespace godot
