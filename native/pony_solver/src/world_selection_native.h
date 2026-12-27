#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

// Read-only per-view selection. No scene objects, render calls or threaded state.
class WorldSelectionNative : public RefCounted {
	GDCLASS(WorldSelectionNative, RefCounted)
protected:
	static void _bind_methods();

public:
	// Returns [count, buffer]. An unsupported layout returns [] for the script traversal.
	static Array ocean(const Vector3 &eye, double far_dist, const Array &planes, const Vector3 &behind,
			double sea_level, const Array &dry, const Vector2i &dry_size, const Vector2 &dry_origin,
			const PackedFloat64Array &ranges, const PackedFloat64Array &morph, const PackedFloat64Array &behind_reach,
			const PackedFloat32Array &buffer);
};

} // namespace godot
