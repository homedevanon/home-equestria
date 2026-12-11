// Native base of world/characters/hybrid_mare/excitement.gd (CPU port 2026-12-07, unit excitement).
//
// The script extends PonyExcitementNative. The state its calm beat reads lives here as properties
// with the names the script variables had (mare, _until, _petted, _shown, _hoof, _raise_leg,
// _flutter, _spark, _affection_node), so the script, tests, probes and mods still read and write
// them by name. _calm_beat() is the script's _script_calm_beat() in C++ (BEAT_CACHE on).
// _native_beat() is the Beat timer's callback while the script's NATIVE_CALM is on: the calm test
// here, and only when she is not calm, the rest of the beat in script (_beat_after_calm()).
#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/core/object_id.hpp>

#include <cstdint>

namespace godot {

class PonyExcitementNative : public Node {
	GDCLASS(PonyExcitementNative, Node)

	ObjectID mare;
	double until = 0.0;
	double petted = 0.0;
	bool shown = false;
	int64_t hoof = 0; // excitement.gd Hoof.IDLE
	int64_t raise_leg = -1;
	double flutter = 0.0;
	double spark = 0.0;
	ObjectID affection_node;

protected:
	static void _bind_methods();

public:
	bool _calm_beat();
	void _native_beat();

	void set_mare(Node3D *p_value);
	Node3D *get_mare() const;
	void set_until(double p_value) { until = p_value; }
	double get_until() const { return until; }
	void set_petted(double p_value) { petted = p_value; }
	double get_petted() const { return petted; }
	void set_shown(bool p_value) { shown = p_value; }
	bool get_shown() const { return shown; }
	void set_hoof(int64_t p_value) { hoof = p_value; }
	int64_t get_hoof() const { return hoof; }
	void set_raise_leg(int64_t p_value) { raise_leg = p_value; }
	int64_t get_raise_leg() const { return raise_leg; }
	void set_flutter(double p_value) { flutter = p_value; }
	double get_flutter() const { return flutter; }
	void set_spark(double p_value) { spark = p_value; }
	double get_spark() const { return spark; }
	void set_affection_node(Node *p_value);
	Node *get_affection_node() const;
};

} // namespace godot
