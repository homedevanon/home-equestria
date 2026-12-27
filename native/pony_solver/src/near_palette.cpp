#include "near_palette.h"

#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/core/class_db.hpp>

using namespace godot;

bool PonyNearPalette::configure(int32_t p_bone_count, int32_t p_slot_count, const PackedInt32Array &p_bones,
		const Array &p_poses, const PackedInt32Array &p_slots) {
	bindings.clear();
	const int64_t count = p_bones.size();
	if (count <= 0 || count > p_slot_count || count != p_slots.size() || count != p_poses.size()) {
		return false;
	}
	std::vector<Binding> next;
	next.reserve(count);
	for (int64_t i = 0; i < count; ++i) {
		const int32_t bone = p_bones[i];
		const int32_t slot = p_slots[i];
		if (bone < 0 || bone >= p_bone_count || slot < 0 || slot >= p_slot_count || p_poses[i].get_type() != Variant::TRANSFORM3D) {
			return false;
		}
		const Transform3D pose = p_poses[i];
		if (!pose.is_finite()) {
			return false;
		}
		next.push_back({ bone, slot, pose });
	}
	bindings.swap(next);
	return true;
}

// Called inside the same skeleton_updated callback as the script loop.
// Preserve the direct head-space branch and multiplication order exactly.
// No script callbacks or retained node pointers across the loop.
bool PonyNearPalette::upload(Skeleton3D *p_owner, Skeleton3D *p_rig, const RID &p_palette) const {
	RenderingServer *server = RenderingServer::get_singleton();
	if (!p_owner || !p_rig || !p_palette.is_valid() || !server || bindings.empty()) {
		return false;
	}
	if (p_owner == p_rig) {
		for (const Binding &b : bindings) {
			server->skeleton_bone_set_transform(p_palette, b.slot, p_rig->get_bone_global_pose(b.bone) * b.inverse_bind);
		}
	} else {
		const Transform3D into_owner = p_owner->get_global_transform().affine_inverse() * p_rig->get_global_transform();
		for (const Binding &b : bindings) {
			server->skeleton_bone_set_transform(p_palette, b.slot, into_owner * p_rig->get_bone_global_pose(b.bone) * b.inverse_bind);
		}
	}
	return true;
}

void PonyNearPalette::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "bone_count", "slot_count", "bones", "poses", "slots"), &PonyNearPalette::configure);
	ClassDB::bind_method(D_METHOD("upload", "owner", "rig", "palette"), &PonyNearPalette::upload);
}
