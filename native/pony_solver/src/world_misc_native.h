// Native bases of two small world helper scripts (CPU port 2026-12-07, unit world_misc).
//   InteriorRangeNative  world/buildings/interior_range.gd  (tend_door_detail, NATIVE_DOOR_DETAIL)
//   WaterContactNative   world/water/water_contact.gd       (surface_above, NATIVE_SURFACE)
// Both scripts are static helpers (extends RefCounted before): they hold no state, so these
// classes add no properties. Each static here repeats its script function statement for statement:
// same engine calls in the same order, same Dictionary state, no extra Objects created
// (pony randomness is seeded from instance ids, docs/codebase/hazards.md).
#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

class InteriorRangeNative : public RefCounted {
	GDCLASS(InteriorRangeNative, RefCounted)

protected:
	static void _bind_methods();

public:
	// interior_range.gd _script_tend_door_detail(context, doors); `doors` is changed in place.
	static void native_tend_door_detail(Node *context, Dictionary doors);
};

class WaterContactNative : public RefCounted {
	GDCLASS(WaterContactNative, RefCounted)

protected:
	static void _bind_methods();

public:
	// water_contact.gd _script_surface_above(space, point).
	static double native_surface_above(PhysicsDirectSpaceState3D *space, const Vector3 &point);
};

} // namespace godot
