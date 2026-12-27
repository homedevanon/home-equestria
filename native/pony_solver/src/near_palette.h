#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/rid.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class Skeleton3D;

// One stream of the actor's shared NEAR skin. The script owns the RID,
// animation signals and nodes. Only immutable binding values live here.
class PonyNearPalette : public RefCounted {
	GDCLASS(PonyNearPalette, RefCounted)

	struct Binding {
		int32_t bone;
		int32_t slot;
		Transform3D inverse_bind;
	};
	std::vector<Binding> bindings;

protected:
	static void _bind_methods();

public:
	bool configure(int32_t p_bone_count, int32_t p_slot_count, const PackedInt32Array &p_bones,
			const Array &p_poses, const PackedInt32Array &p_slots);
	bool upload(Skeleton3D *p_owner, Skeleton3D *p_rig, const RID &p_palette) const;
};

} // namespace godot
