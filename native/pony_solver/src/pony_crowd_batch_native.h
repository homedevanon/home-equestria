// The crowd batch (2026-12-03, PERF_SCAN_2026_12_03.md item 10): one native call per physics step
// for ordinary clip-tier pony body steps and off-beat navigator steps.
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
//                    script. This includes a FAR work beat without a logic beat, which consumes
//                    the elapsed time and runs the clip once. Settled posture holds and frozen
//                    sleepers advance only their counters. With stock scripts, unpinned travel
//                    logic runs here too, including water and placement watches, gait selection,
//                    terrain correction, face and rig updates. Any other step (a recovery, a pose
//                    transition, a pin, a held, thrown, flying or speaking pony, Pinkie's bounce,
//                    a non-clip tier) calls the script's
//                    full step (_crowd_full_step), which is the old _physics_process body. Each test
//                    reads first and changes nothing, so a declined step runs the script exactly.
//   ROLE_NAVIGATORS  (physics priority -10): every member navigator, in tree order. Off her pony's
//                    logic beat a navigator only adds the step's time to _clip_skipped; that runs
//                    here, any other step calls the navigator's _crowd_full_step (its old _physics_process body).
// With SimCore enabled, the batch also owns native navigator cadence and rolling clip motion
// inputs. The ordered commit remains the only writer of scene state. A member's own
// _physics_process is switched off while she is a member; she leaves (and it is switched back on)
// when she exits the tree, or when something switches it on again (the script then leaves).
// Main thread only.
#pragma once

#include "nav_cadence.h"

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/core/object_id.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include <unordered_map>
#include <vector>

namespace godot {

struct PonyFields;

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
	bool sim_core = false;
	bool clip_step_native = true; // pony_locomotion.gd clip_step_native
	bool core_fields = false; // pony_locomotion.gd NATIVE_CORE_FIELDS (PonyLocomotionCore fields, not by name)
	StringName hidden_meta = "crowd_hidden"; // PonyCrowd.HIDDEN
	bool configured = false;
	// Already-loaded script resources, only for the unmodified movement chain.
	Ref<Script> clip_tier;
	Ref<Script> water_script;
	Ref<Script> placement_script;

	std::vector<ObjectID> members;
	NavCadenceRows navigator_cadence;
	bool order_dirty = false;
	// Members added while this node was outside the tree: their processing is switched off on READY.
	std::vector<ObjectID> waiting;

	int64_t fast_steps = 0;
	int64_t script_steps = 0;
	int64_t logic_steps = 0;
	int64_t logic_callbacks = 0;
	int64_t last_step_us = 0;
	int64_t total_us = 0;
	int64_t batches = 0;

	void sort_members();
	void configure_clip_logic();
	void clip_logic(const PonyFields &f, double dt);
	void finish_body(const PonyFields &f, double frame_delta);
	void release(Node *member, bool restore);
	void on_member_exiting(uint64_t id);
	bool fast_body(Node *node, double delta, uint64_t frames);
	bool fast_navigator(Node *node, double delta, uint64_t frames);
	void clip_step(const PonyFields &f, Object *pony, double delta, uint64_t frames);
	void release_sim_core(Node *member);
	void clock_after_step(const PonyFields &f, Object *pony, uint64_t frames);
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
	void set_navigator_cadence(uint64_t navigator, int64_t phase, int64_t divisor, double initial_elapsed = -1.0);
	int64_t size() const { return int64_t(members.size()); }
	// One pass over every member (the node's own physics step calls it; tests may call it).
	void step(double delta);

	int64_t get_role() const { return role; }
	int64_t get_fast_steps() const { return fast_steps; }
	int64_t get_script_steps() const { return script_steps; }
	int64_t get_logic_steps() const { return logic_steps; }
	int64_t get_logic_callbacks() const { return logic_callbacks; }
	int64_t get_last_step_us() const { return last_step_us; }
	int64_t get_total_us() const { return total_us; }
	int64_t get_batches() const { return batches; }
	void reset_counters();
};

} // namespace godot
