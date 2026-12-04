// The crowd batch (2026-12-03, PERF_SCAN_2026_12_03.md item 10): one native call per physics step
// for the off-beat steps of every clip-tier pony body and every clip-tier navigator.
//
// Before, each pony body (hybrid_mare.gd + pony_locomotion.gd) and each navigator
// (pony_navigator.gd) had its own GDScript _physics_process. On most steps a NEAR or FAR pony is
// off her logic beat: the script only tests its gates, adds the step's time to a few counters and
// calls the native clip step. Those engine-to-script calls and the gate tests in GDScript were most
// of the cost of such a step (measured 2026-12-03: 3.8 us for a standing NEAR step, of which the
// native clip step with all its member reads and writes was 1.1 us).
//
// One instance per role, a child of the tree root:
//   ROLE_BODIES      (physics priority -1): every member body, in tree order. An off-beat step that
//                    the script would spend only on its gates, counters, the impostor flip-book, the
//                    sleep decision and the clip step runs here, statement for statement with the
//                    script (same reads, writes, float types and order). Any other step (her logic or
//                    work beat, a posture tick, a pin, a held, thrown, flying or speaking pony, a
//                    resting rig, Pinkie's bounce, a frozen rest, a non-clip tier) calls the script's
//                    full step (_crowd_full_step), which is the old _physics_process body. Each test
//                    reads first and changes nothing, so a declined step runs the script exactly.
//   ROLE_NAVIGATORS  (physics priority -10): every member navigator, in tree order. Off her pony's
//                    logic beat a navigator only adds the step's time to _clip_skipped; that runs
//                    here, any other step calls the navigator's _crowd_full_step (its old _physics_process body).
// The members keep all their state in their script members: this object holds only the member list
// (so a member read elsewhere, by a save or a test, is always current). A member's own
// _physics_process is switched off while she is a member; she leaves (and it is switched back on)
// when she exits the tree, or when something switches it on again (the script then leaves).
// Main thread only.
#pragma once

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/core/object_id.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include <vector>

namespace godot {

class PonyCrowdBatchNative : public Node {
	GDCLASS(PonyCrowdBatchNative, Node)

public:
	enum Role {
		ROLE_BODIES = 0,
		ROLE_NAVIGATORS = 1,
	};

private:
	int64_t role = ROLE_BODIES;
	// Script constants (configure()).
	int64_t tier_hero = 0;
	int64_t tier_near = 1;
	int64_t tier_far = 2;
	int64_t logic_divisor_near = 3; // LOGIC_DIVISOR
	bool offbeat_half = true; // OFFBEAT_HALF
	bool tick_skip = true; // tick_skip_enabled
	bool impostor_on_physics = true; // hybrid_mare.gd IMPOSTOR_ON_PHYSICS
	bool clip_step_native = true; // pony_locomotion.gd clip_step_native
	StringName hidden_meta = "crowd_hidden"; // PonyCrowd.HIDDEN
	bool configured = false;

	std::vector<ObjectID> members;
	bool order_dirty = false;
	// Members added while this node was outside the tree: their processing is switched off on READY.
	std::vector<ObjectID> waiting;

	int64_t fast_steps = 0;
	int64_t script_steps = 0;
	int64_t last_step_us = 0;
	int64_t total_us = 0;
	int64_t batches = 0;

	void sort_members();
	void release(Node *member, bool restore);
	void on_member_exiting(uint64_t id);
	bool fast_body(Node *node, double delta, uint64_t frames);
	bool fast_navigator(Node *node, double delta, uint64_t frames);
	void clip_step(Object *pony, double delta);
	void clock_after_step(Object *pony, uint64_t frames);
	void animate_impostor(Object *pony, double delta);

protected:
	static void _bind_methods();
	void _notification(int p_what);

public:
	void configure(const Dictionary &constants);
	bool is_configured() const { return configured; }
	bool add(Node *member);
	bool remove(Node *member);
	bool has(Node *member) const;
	int64_t size() const { return int64_t(members.size()); }
	// One pass over every member (the node's own physics step calls it; tests may call it).
	void step(double delta);

	int64_t get_role() const { return role; }
	int64_t get_fast_steps() const { return fast_steps; }
	int64_t get_script_steps() const { return script_steps; }
	int64_t get_last_step_us() const { return last_step_us; }
	int64_t get_total_us() const { return total_us; }
	int64_t get_batches() const { return batches; }
	void reset_counters();
};

} // namespace godot
