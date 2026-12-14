// Native base of world/characters/navigation/pony_navigator.gd (native port, unit navigator, 2026-12-07).
//
// The navigator keeps almost all of its state as script variables: route, intent and ownership state
// is read and written by name all over the navigation code, the helper scripts, the crowd batch and
// mods, and a native property costs more than a script member for every GDScript reader. Only the
// avoidance answer moves here: velocity_computed fires once per physics tick for every pony whose
// avoidance agent is on, and its handler (_on_safe_velocity) is pure state.
//
// Properties, under the names the script variables had (other scripts, traces and tests read them):
//   _safe_velocity, _avoid_frame, _avoid_submit_intent, _avoid_answer_intent.
// _on_safe_velocity(value) is the script's handler, line for line. The script keeps its old body as
// _script_on_safe_velocity() behind NATIVE_AVOIDANCE.
#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>

namespace godot {

class PonyNavigatorNative : public Node {
	GDCLASS(PonyNavigatorNative, Node)

	Vector3 safe_velocity;
	int64_t avoid_frame = -1;
	int64_t avoid_submit_intent = -1;
	int64_t avoid_answer_intent = -2;

protected:
	static void _bind_methods();

public:
	// pony_navigator.gd _on_safe_velocity (the agent's velocity_computed handler).
	void on_safe_velocity(const Vector3 &p_value);

	void set_safe_velocity(const Vector3 &p_value) { safe_velocity = p_value; }
	Vector3 get_safe_velocity() const { return safe_velocity; }
	void set_avoid_frame(int64_t p_value) { avoid_frame = p_value; }
	int64_t get_avoid_frame() const { return avoid_frame; }
	void set_avoid_submit_intent(int64_t p_value) { avoid_submit_intent = p_value; }
	int64_t get_avoid_submit_intent() const { return avoid_submit_intent; }
	void set_avoid_answer_intent(int64_t p_value) { avoid_answer_intent = p_value; }
	int64_t get_avoid_answer_intent() const { return avoid_answer_intent; }
};

} // namespace godot
