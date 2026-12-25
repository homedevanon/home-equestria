// Native solve of the player's full-body IK (player/valve_body_ik.gd), unit player_ik, 2026-12-07.
//
// A helper, not a base class: the BodyIK node in player/anon_body.tscn is saved as
// type="SkeletonModifier3D", and a script whose native base is a subclass cannot be assigned to
// that node (the engine refuses: "Script inherits from native type ..."). So the script keeps
// `extends SkeletonModifier3D`, makes one PlayerIKNative in _resolve() and hands it the rig tables
// it already built. step() is _modification_step() after the target checks: the replay, the pelvis,
// spine, head and limb solves and every _write_global(), with the same engine calls in the same
// order. The solve state (_poles, _arm_axes, _stretch_demand, _solved_*, _skipped_delta) lives here
// while the switch is on; the script's own variables of those names are used only by the script
// path. Rollback: valve_body_ik.gd NATIVE_STEP = false.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/object_id.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class Node3D;
class Skeleton3D;

class PlayerIKNative : public RefCounted {
	GDCLASS(PlayerIKNative, RefCounted)

	struct Limb {
		int32_t upper = -1;
		int32_t lower = -1;
		int32_t leaf = -1;
		ObjectID target;
		Vector3 pole;
	};

	// Script Dictionary keyed by bone id (_poles, _arm_axes): insertion order does not matter here.
	struct BoneVectors {
		std::vector<int64_t> keys;
		std::vector<Vector3> values;
		const Vector3 *find(int64_t p_key) const;
		void put(int64_t p_key, const Vector3 &p_value);
	};

	// Rig tables, copied from the script's _resolve().
	int32_t pelvis = -1;
	int32_t head = -1;
	std::vector<int32_t> spine_chain;
	std::vector<double> spine_weights;
	std::vector<int32_t> parents;
	std::vector<Vector3> rest_offsets;
	std::vector<Vector3> rest_axes;
	std::vector<double> rest_lengths;
	std::vector<Basis> rest_bases;
	std::vector<Limb> limbs;
	bool bound = false;

	// Solve state (the script's variables of the same names without the underscore).
	double stretch_demand = 0.0;
	BoneVectors poles;
	BoneVectors arm_axes;
	int64_t solved_serial = -1;
	Transform3D solved_skeleton;
	double solved_orient = -1.0;
	double solved_stretch = -1.0;
	std::vector<int32_t> solved_bones;
	std::vector<Transform3D> solved_poses;
	double skipped_delta = 0.0;

	// Per-step inputs.
	int64_t input_serial = -1;
	double max_arm_stretch = 1.25;

	static Node3D *limb_target(const Limb &p_limb);
	double rest_length_at(int64_t p_index) const;
	void write_global(Skeleton3D *p_skel, int32_t p_bone, const Transform3D &p_pose);
	Vector3 reachable_shift(Skeleton3D *p_skel, const Transform3D &p_to_skel, const Vector3 &p_shift) const;
	double leg_slack(Skeleton3D *p_skel, const Transform3D &p_to_skel, const Vector3 &p_shift) const;
	void solve_tracked_arm(Skeleton3D *p_skel, int32_t p_upper, int32_t p_lower, int32_t p_leaf,
			const Transform3D &p_target, const Vector3 &p_pole_dir);
	Vector3 arm_pole(int64_t p_key, const Vector3 &p_shoulder, const Transform3D &p_target,
			const Basis &p_hip_basis, double p_outward_sign, double p_delta, const Vector3 &p_support);
	void solve_two_bone(Skeleton3D *p_skel, int32_t p_upper, int32_t p_lower, int32_t p_leaf,
			const Transform3D &p_target, const Vector3 &p_pole_dir, double p_base_scale, double p_stretch_limit);

protected:
	static void _bind_methods();

public:
	void bind_rig(int64_t p_pelvis, int64_t p_head, const PackedInt32Array &p_spine_chain,
			const PackedFloat64Array &p_spine_weights, const PackedInt32Array &p_parents,
			const PackedVector3Array &p_rest_offsets, const PackedVector3Array &p_rest_axes,
			const PackedFloat64Array &p_rest_lengths, const Array &p_rest_bases, const Array &p_limbs);
	// Returns the new value of the script's `replayed`.
	bool step(Skeleton3D *p_skel, Node3D *p_head_target, Node3D *p_hip_target, int64_t p_input_serial,
			double p_head_orient, double p_max_arm_stretch, bool p_leg_stretch, const Dictionary &p_knee_hints,
			double p_process_delta);
	bool is_bound() const { return bound; }
};

} // namespace godot
