// The crowd batch: one native call per physics step for clip-tier pony bodies and navigators.
// See pony_crowd_batch_native.h.
//
// fast_body() is hybrid_mare.gd _crowd_full_step() / _hybrid_physics() around
// pony_locomotion.gd _physics_process() and _far_tick(), for ordinary clip-tier steps: it first
// reads everything that decides the path (and changes nothing), then either returns false (the
// script runs the whole step) or makes the script's writes in the script's order. Float types follow
// GDScript: script `float` members are doubles. Keep it in step with those scripts: a change to the
// paths handled here must be made here too (docs/codebase/hazards.md "crowd batch").
#include "pony_crowd_batch_native.h"

#include "crowd_batch_math.h"
#include "pony_clip_step_native.h"
#include "pony_locomotion_core.h"

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/geometry_instance3d.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/resource_loader.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/callable_method_pointer.hpp>
#include <godot_cpp/variant/string.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

namespace {

struct Names {
	// pony_locomotion.gd / hybrid_mare.gd members.
	StringName clock_asleep = "_clock_asleep";
	StringName clock_next = "_clock_next";
	StringName clock_coarse = "_clock_coarse";
	StringName clock_woke = "_clock_woke";
	StringName clock_gate = "_clock_gate";
	StringName clock_phase = "_clock_phase";
	StringName clock_far_tick = "_clock_far_tick";
	StringName clock_far_logic = "_clock_far_logic";
	StringName rig_rest_affection = "_rig_rest_affection";
	StringName affection = "_affection";
	StringName far_tick_delta = "_far_tick_delta";
	StringName coarse_motion_delta = "_coarse_motion_delta";
	StringName offbeat_hold = "_offbeat_hold";
	StringName watch_delta = "_watch_delta";
	StringName logic_delta = "_logic_delta";
	StringName logic_steps = "_logic_steps";
	StringName tick = "_tick";
	StringName posture_delta = "_posture_delta";
	StringName face_delta = "_face_delta";
	StringName sim_tier = "sim_tier";
	StringName sim_phase = "sim_phase";
	StringName far_logic_divisor = "far_logic_divisor";
	StringName far_tick_divisor = "far_tick_divisor";
	StringName hero_divisor = "hero_divisor";
	StringName detail_divisor = "detail_divisor";
	StringName held = "_held";
	StringName carry_reaction = "_carry_reaction";
	StringName struggle = "struggle";
	StringName phase = "phase";
	StringName active = "active";
	StringName pinkie_bounce = "pinkie_bounce";
	StringName expression_stance = "expression_stance";
	StringName amount = "amount";
	StringName activity_mouth_pose = "activity_mouth_pose";
	StringName water_escape = "water_escape";
	StringName placement_recovery = "placement_recovery";
	StringName pending = "pending";
	StringName watch_timer = "_watch_timer";
	StringName sunk_timer = "_sunk_timer";
	StringName update = "update";
	StringName requested_rest = "requested_rest";
	StringName bed_transfer = "bed_transfer";
	StringName sideways = "_sideways";
	StringName loft_route = "loft_route";
	StringName moving_support = "moving_support";
	StringName thrown = "thrown";
	StringName flight = "flight";
	StringName hoof_hold = "hoof_hold";
	StringName leg_index = "leg_index";
	StringName hoof_delta = "_delta";
	StringName interaction = "_interaction";
	StringName carry = "carry";
	StringName blend = "blend";
	StringName head = "head";
	StringName is_speaking = "is_speaking";
	StringName posture = "posture";
	StringName progress = "progress";
	StringName requested = "requested";
	StringName kind = "kind";
	StringName sleep_blend = "_sleep_blend";
	StringName clip_output = "clip_output";
	StringName slope = "_slope";
	StringName posture_pivot_slope = "_posture_pivot_slope";
	StringName mixer_hold = "_mixer_hold";
	StringName clip_blend = "_clip_blend";
	StringName motion_paused = "motion_paused";
	StringName single_step = "single_step";
	StringName coarse_motion = "coarse_motion";
	StringName rest_frozen = "_rest_frozen";
	StringName eye_motion = "eye_motion";
	StringName impostor_shown = "_impostor_shown";
	StringName impostor = "impostor";
	StringName impostor_clock = "_impostor_clock";
	StringName impostor_pose = "_impostor_pose";
	StringName pose = "pose";
	StringName actual_speed = "actual_speed";
	StringName body_scale = "body_scale";
	StringName clip_native = "_clip_native";
	StringName clip_logic_native = "clip_logic_native";
	StringName clip_handoff_pending = "_clip_handoff_pending";
	StringName clip_logic = "_clip_logic";
	StringName script_clip_logic = "_script_clip_logic";
	StringName ground_settling = "_ground_settling";
	StringName check_terrain = "check_terrain";
	StringName update_rig_rates = "_update_rig_rates";
	StringName clip_step = "_clip_step";
	StringName script_clip_step = "_script_clip_step";
	StringName full_step = "_crowd_full_step";
	StringName hybrid_face = "_hybrid_face";
	StringName clock_after_step = "_clock_after_step";
	StringName batched = "_crowd_batched";
	StringName tried = "_crowd_tried";
	StringName tree_exiting = "tree_exiting";
	// pony_navigator.gd members.
	StringName pony = "pony";
	StringName beat_pony = "_beat_pony";
	StringName logic_beat = "_logic_beat";
	StringName clip_skipped = "_clip_skipped";
	StringName sim_core_navigator_step = "_simcore_navigator_step";
	// Strings the scripts compare against.
	String stand = "stand";
	String hold = "hold";
	String held_phase = "held";
};

const Names &names() {
	static const Names n;
	return n;
}

// The object a member holds, or nullptr for null or a freed object (GDScript `x != null` and
// is_instance_valid(x) agree for every object these reads meet: none is freed while referenced).
Object *object_of(const Variant &value) {
	if (value.get_type() != Variant::OBJECT) {
		return nullptr;
	}
	const ObjectID id = value;
	return id.is_valid() ? ObjectDB::get_instance(uint64_t(id)) : nullptr;
}

bool truth(const Variant &value) {
	return bool(value);
}

// pony_locomotion.gd _affection_started().
bool affection_started(Object *pony) {
	Node *affection = Object::cast_to<Node>(object_of(pony->get(names().affection)));
	return affection == nullptr || affection->is_physics_processing() || affection->is_processing();
}

// The posture facts the off-beat paths read (pony_posture.gd active(), settled(); resting_hold()).
struct PostureFacts {
	Object *object = nullptr;
	bool active = false;
	bool resting_hold = false; // also needs `not _held`, which every fast path has
	double sleep_blend = 0.0;
};

PostureFacts posture_facts(Object *pony, bool need_inactive_hold = false) {
	const Names &n = names();
	PostureFacts facts;
	Object *posture = object_of(pony->get(n.posture));
	if (posture == nullptr) {
		return facts;
	}
	facts.object = posture;
	const double progress = double(posture->get(n.progress));
	const String requested = posture->get(n.requested);
	facts.active = progress > 0.0 || requested != n.stand;
	if (!facts.active && !need_inactive_hold) {
		return facts;
	}
	const String phase = posture->get(n.phase);
	if (phase == n.hold) {
		const String kind = posture->get(n.kind);
		facts.resting_hold = (progress == 1.0 && requested == kind) || (progress == 0.0 && requested == n.stand);
	}
	if (facts.active && facts.resting_hold) {
		facts.sleep_blend = double(posture->get(n.sleep_blend));
	}
	return facts;
}

// pony_locomotion.gd _clip_posture_step(): only the branches with no pivot
// change and no mixer advance. The state machine always runs in script on its beat.
bool still_posture(const PonyFields &f, const PostureFacts &posture) {
	if (f.core == nullptr || !posture.resting_hold || (posture.sleep_blend > 0.0 && posture.sleep_blend < 1.0) ||
			!(f.core->clip_blend >= 1.0 && f.core->mixer_hold <= 0.0)) {
		return false;
	}
	if (f.core->rest_frozen) {
		return true; // returns after updating clip age and clearing the gait pivot flag
	}
	if (!f.core->posture_pivot_settled) {
		return false;
	}
	const Variant slope = posture.object->get(names().slope);
	const Variant settled = f.object->get(names().posture_pivot_slope);
	return slope.get_type() == Variant::BASIS && slope == settled;
}

void add_double(Object *object, const StringName &name, double delta) {
	object->set(name, double(object->get(name)) + delta);
}

} // namespace

void PonyCrowdBatchNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "constants"), &PonyCrowdBatchNative::configure);
	ClassDB::bind_method(D_METHOD("is_configured"), &PonyCrowdBatchNative::is_configured);
	ClassDB::bind_method(D_METHOD("add", "member"), &PonyCrowdBatchNative::add);
	ClassDB::bind_method(D_METHOD("remove", "member"), &PonyCrowdBatchNative::remove);
	ClassDB::bind_method(D_METHOD("has", "member"), &PonyCrowdBatchNative::has);
	ClassDB::bind_method(D_METHOD("size"), &PonyCrowdBatchNative::size);
	ClassDB::bind_method(D_METHOD("step", "delta"), &PonyCrowdBatchNative::step);
	ClassDB::bind_method(D_METHOD("get_role"), &PonyCrowdBatchNative::get_role);
	ClassDB::bind_method(D_METHOD("get_fast_steps"), &PonyCrowdBatchNative::get_fast_steps);
	ClassDB::bind_method(D_METHOD("get_script_steps"), &PonyCrowdBatchNative::get_script_steps);
	ClassDB::bind_method(D_METHOD("get_logic_steps"), &PonyCrowdBatchNative::get_logic_steps);
	ClassDB::bind_method(D_METHOD("get_logic_callbacks"), &PonyCrowdBatchNative::get_logic_callbacks);
	ClassDB::bind_method(D_METHOD("get_last_step_us"), &PonyCrowdBatchNative::get_last_step_us);
	ClassDB::bind_method(D_METHOD("get_total_us"), &PonyCrowdBatchNative::get_total_us);
	ClassDB::bind_method(D_METHOD("get_batches"), &PonyCrowdBatchNative::get_batches);
	ClassDB::bind_method(D_METHOD("set_navigator_cadence", "navigator", "phase", "divisor", "initial_elapsed"), &PonyCrowdBatchNative::set_navigator_cadence, DEFVAL(-1.0));
	ClassDB::bind_method(D_METHOD("reset_counters"), &PonyCrowdBatchNative::reset_counters);
	BIND_CONSTANT(ROLE_BODIES);
	BIND_CONSTANT(ROLE_NAVIGATORS);
}

void PonyCrowdBatchNative::configure(const Dictionary &c) {
	const int64_t new_role = int64_t(c.get("role", int64_t(ROLE_BODIES)));
	const bool new_sim_core = bool(c.get("sim_core", false));
	if (sim_core && (!new_sim_core || new_role != role)) {
		for (const ObjectID &id : members) {
			Node *member = Object::cast_to<Node>(ObjectDB::get_instance(uint64_t(id)));
			if (member != nullptr) {
				release_sim_core(member);
			}
		}
		navigator_cadence = NavCadenceRows();
	}
	role = new_role;
	sim_core = new_sim_core;
	tier_hero = int64_t(c.get("tier_hero", 0));
	tier_near = int64_t(c.get("tier_near", 1));
	tier_far = int64_t(c.get("tier_far", 2));
	logic_divisor_near = std::max<int64_t>(1, int64_t(c.get("logic_divisor", 3)));
	offbeat_half = bool(c.get("offbeat_half", true));
	tick_skip = bool(c.get("tick_skip", true));
	impostor_on_physics = bool(c.get("impostor_on_physics", true));
	clip_step_native = bool(c.get("clip_step_native", true));
	// pony_locomotion.gd NATIVE_CORE_FIELDS: read PonyLocomotionCore fields directly. A caller that
	// does not pass it (a pony script from before the port) keeps the by-name path.
	core_fields = bool(c.get("core_fields", false));
	configure_clip_logic();
	hidden_meta = StringName(c.get("hidden_meta", StringName("crowd_hidden")));
	// Navigators run before the follow driver (-5), as their own priority (-10) did; bodies run
	// before every priority-0 node, so each pony's children (rig modifiers, touch body) still follow
	// her own step in the same physics frame.
	set_physics_process_priority(role == ROLE_NAVIGATORS ? -10 : -1);
	configured = c.has("tier_far");
}

void PonyCrowdBatchNative::configure_clip_logic() {
	clip_tier.unref();
	water_script.unref();
	placement_script.unref();
	if (role != ROLE_BODIES || !sim_core || !core_fields || !clip_step_native) {
		return;
	}
	const PackedStringArray args = OS::get_singleton()->get_cmdline_user_args();
	for (int64_t i = 0; i < args.size(); ++i) {
		if (args[i].begins_with("--try=") && args[i].substr(6).split(",", false).has("no_crowd_logic")) {
			return;
		}
	}
	// crowd_batch_script already checks the entire movement chain. Its helpers
	// can be replaced separately. Reuse their preloads without creating any objects
	// or trusting the resource path alone when a mod owns one of those paths.
	ResourceLoader *loader = ResourceLoader::get_singleton();
	const Ref<Script> policy = loader->get_cached_ref("res://world/characters/crowd/sim_core_policy.gd");
	const Ref<Script> terrain = loader->get_cached_ref("res://world/characters/locomotion/pony_clip_tier.gd");
	const Ref<Script> water = loader->get_cached_ref("res://world/characters/locomotion/pony_water_escape.gd");
	const Ref<Script> placement = loader->get_cached_ref("res://world/characters/locomotion/placement_recovery.gd");
	if (policy.is_valid() && terrain.is_valid() && water.is_valid() && placement.is_valid() &&
			bool(policy->call("owns_script", terrain)) && bool(policy->call("owns_script", water)) &&
			bool(policy->call("owns_script", placement))) {
		clip_tier = terrain;
		water_script = water;
		placement_script = placement;
	}
}

void PonyCrowdBatchNative::_notification(int p_what) {
	if (p_what == NOTIFICATION_READY) {
		set_physics_process(true);
		for (const ObjectID &id : waiting) {
			Node *member = Object::cast_to<Node>(ObjectDB::get_instance(uint64_t(id)));
			if (member != nullptr && std::find(members.begin(), members.end(), id) != members.end()) {
				member->set_physics_process(false);
			}
		}
		waiting.clear();
		order_dirty = true;
	} else if (p_what == NOTIFICATION_EXIT_TREE) {
		// Leaving the tree (a quit, a scene change): every member gets her own step back.
		const std::vector<ObjectID> order = members;
		for (const ObjectID &id : order) {
			Node *member = Object::cast_to<Node>(ObjectDB::get_instance(uint64_t(id)));
			if (member != nullptr) {
				release(member, true);
			}
		}
		members.clear();
		waiting.clear();
		navigator_cadence = NavCadenceRows();
	} else if (p_what == NOTIFICATION_PHYSICS_PROCESS) {
		step(get_physics_process_delta_time());
	}
}

bool PonyCrowdBatchNative::has(Node *member) const {
	return member != nullptr && std::find(members.begin(), members.end(), ObjectID(member->get_instance_id())) != members.end();
}

bool PonyCrowdBatchNative::add(Node *member) {
	if (!configured || member == nullptr || has(member) || !member->is_inside_tree()) {
		return false;
	}
	const ObjectID id(member->get_instance_id());
	members.push_back(id);
	order_dirty = true;
	member->connect(names().tree_exiting, callable_mp(this, &PonyCrowdBatchNative::on_member_exiting).bind(uint64_t(id)));
	if (is_inside_tree() && is_node_ready()) {
		member->set_physics_process(false);
	} else {
		waiting.push_back(id);
	}
	return true;
}

// Takes the member out of the list; `restore` switches her own _physics_process back on and lets
// her script join again later (she left the tree; she will join on her first step back in it).
void PonyCrowdBatchNative::release(Node *member, bool restore) {
	const ObjectID id(member->get_instance_id());
	release_sim_core(member);
	members.erase(std::remove(members.begin(), members.end(), id), members.end());
	waiting.erase(std::remove(waiting.begin(), waiting.end(), id), waiting.end());
	const Callable exiting = callable_mp(this, &PonyCrowdBatchNative::on_member_exiting).bind(uint64_t(id));
	if (member->is_connected(names().tree_exiting, exiting)) {
		member->disconnect(names().tree_exiting, exiting);
	}
	member->set(names().batched, false);
	if (restore) {
		member->set(names().tried, false);
		member->set_physics_process(true);
	}
}

void PonyCrowdBatchNative::release_sim_core(Node *member) {
	const uint64_t id = member->get_instance_id();
	const double elapsed = navigator_cadence.erase(id);
	if (elapsed >= 0.0) {
		member->set(names().clip_skipped, elapsed);
	}
}

void PonyCrowdBatchNative::set_navigator_cadence(uint64_t navigator, int64_t phase, int64_t divisor, double initial_elapsed) {
	if (sim_core && role == ROLE_NAVIGATORS &&
			std::find(members.begin(), members.end(), ObjectID(navigator)) != members.end()) {
		navigator_cadence.set(navigator, phase, divisor, initial_elapsed);
	}
}

bool PonyCrowdBatchNative::remove(Node *member) {
	if (member == nullptr || !has(member)) {
		return false;
	}
	release(member, false);
	return true;
}

void PonyCrowdBatchNative::on_member_exiting(uint64_t id) {
	Node *member = Object::cast_to<Node>(ObjectDB::get_instance(id));
	if (member != nullptr) {
		release(member, true);
	}
}

void PonyCrowdBatchNative::sort_members() {
	order_dirty = false;
	std::vector<Node *> nodes;
	nodes.reserve(members.size());
	for (const ObjectID &id : members) {
		Node *member = Object::cast_to<Node>(ObjectDB::get_instance(uint64_t(id)));
		if (member != nullptr && member->is_inside_tree()) {
			nodes.push_back(member);
		}
	}
	// The engine steps nodes of one priority in tree order.
	std::stable_sort(nodes.begin(), nodes.end(), [](Node *a, Node *b) { return b->is_greater_than(a); });
	members.clear();
	for (Node *member : nodes) {
		members.push_back(ObjectID(member->get_instance_id()));
	}
}

void PonyCrowdBatchNative::reset_counters() {
	fast_steps = 0;
	script_steps = 0;
	logic_steps = 0;
	logic_callbacks = 0;
	last_step_us = 0;
	total_us = 0;
	batches = 0;
}

void PonyCrowdBatchNative::step(double delta) {
	// A zero time scale can still dispatch a physics notification. Keep
	// both the batched navigation and clip lanes at their last finite pose.
	if (!configured || members.empty() || !std::isfinite(delta) || delta <= 0.0) {
		last_step_us = 0;
		return;
	}
	const uint64_t started = Time::get_singleton()->get_ticks_usec();
	if (order_dirty) {
		sort_members();
	}
	const uint64_t frames = Engine::get_singleton()->get_physics_frames();
	// A script step may add or remove members: walk a copy.
	const std::vector<ObjectID> order = members;
	const Names &n = names();
	for (const ObjectID &id : order) {
		Node *member = Object::cast_to<Node>(ObjectDB::get_instance(uint64_t(id)));
		// The engine's own tests for a physics callback: in the tree, processable. A member whose
		// own _physics_process is on again is stepped by the engine; her script leaves the batch.
		if (member == nullptr || !member->is_inside_tree() || member->is_physics_processing() || !member->can_process()) {
			continue;
		}
		if (sim_core && role == ROLE_NAVIGATORS && navigator_cadence.contains(uint64_t(id))) {
			const double elapsed = navigator_cadence.advance(uint64_t(id), delta, frames);
			if (elapsed < 0.0) {
				fast_steps += 1;
			} else {
				script_steps += 1;
				member->call(n.sim_core_navigator_step, elapsed);
			}
			continue;
		}
		const bool fast = role == ROLE_NAVIGATORS ? fast_navigator(member, delta, frames) : fast_body(member, delta, frames);
		if (fast) {
			fast_steps += 1;
		} else {
			script_steps += 1;
			member->call(n.full_step, delta); // hybrid_mare.gd / pony_navigator.gd _crowd_full_step()
		}
	}
	batches += 1;
	last_step_us = int64_t(Time::get_singleton()->get_ticks_usec() - started);
	total_us += last_step_us;
}

// pony_navigator.gd _crowd_full_step() off her pony's logic beat (both its typed and its untyped
// test give this for a member pony): only `_clip_skipped += delta`.
bool PonyCrowdBatchNative::fast_navigator(Node *navigator, double delta, uint64_t frames) {
	const Names &n = names();
	Object *pony = object_of(navigator->get(n.pony));
	if (pony == nullptr || pony != object_of(navigator->get(n.beat_pony)) || !truth(navigator->get(n.logic_beat))) {
		return false; // not set up yet (her first step) or another pony: the script runs
	}
	const PonyFields f(pony, core_fields);
	const int64_t tier = int64_t(CORE_GET(f, sim_tier));
	if (tier == tier_hero) {
		return false;
	}
	const int64_t divisor = crowdbatch::logic_divisor(tier == tier_far, int64_t(CORE_GET(f, far_logic_divisor)), logic_divisor_near);
	if (crowdbatch::on_beat(int64_t(frames), int64_t(CORE_GET(f, sim_phase)), divisor)) {
		return false;
	}
	add_double(navigator, n.clip_skipped, delta);
	return true;
}

// pony_locomotion.gd _far_tick(), from _clip_logic through the rig-rate update.
// The script owns the one-shot mixer handoff. On settled travel the same native
// method as _clip_logic performs the probes, chooses a gait and updates the head.
void PonyCrowdBatchNative::clip_logic(const PonyFields &f, double dt) {
	const Names &n = names();
	Object *pony = f.object;
	PonyLocomotionCore *core = f.core;
	++logic_steps;
	// As in clip_step, hold the RefCounted receiver across animation callbacks.
	const Variant native_value = core->clip_native;
	PonyClipStepNative *native = Object::cast_to<PonyClipStepNative>(object_of(native_value));
	if (native == nullptr || truth(pony->get(n.clip_handoff_pending)) || !truth(pony->get(n.clip_logic_native))) {
		++logic_callbacks;
		pony->call(n.clip_logic, dt);
	} else if (!native->logic(pony, dt)) {
		++logic_callbacks;
		pony->call(n.script_clip_logic, dt);
	}
	// Keep the rule for new floor samples and refused steps in sync with _far_tick.
	if ((core->clip_probe_logic == 3 && core->clip_floor_keep == 0) || core->clip_blocked) {
		pony->set(n.ground_settling, false);
		clip_tier->call(n.check_terrain, pony);
	}
	if (core->sim_tier == tier_far) {
		pony->call(n.update_rig_rates);
	}
}

// A water rescue or a hoof-plant listener can change tier or wake the body.
// As in _hybrid_physics, the face always receives the original frame delta.
void PonyCrowdBatchNative::finish_body(const PonyFields &f, double frame_delta) {
	const Names &n = names();
	if (f.core->sim_tier != tier_far && !f.core->motion_paused && object_of(f.object->get(n.eye_motion)) != nullptr) {
		f.object->call(n.hybrid_face, frame_delta);
	}
	if (f.core->clock_gate && f.core->sim_tier == tier_far) {
		f.object->call(n.clock_after_step);
	}
}

// pony_locomotion.gd _clip_step(delta).
void PonyCrowdBatchNative::clip_step(const PonyFields &f, Object *pony, double delta, uint64_t /*frames*/) {
	const Names &n = names();
	if (clip_step_native) {
		const Variant native_value = CORE_GET(f, clip_native);
		PonyClipStepNative *native = Object::cast_to<PonyClipStepNative>(object_of(native_value));
		if (native != nullptr) {
			const bool stepped = native->step(pony, delta);
			if (!stepped) {
				pony->call(n.script_clip_step, delta);
			}
			return;
		}
	}
	pony->call(n.clip_step, delta); // makes her native step object on first use, or runs the script body
}

// hybrid_mare.gd _animate_impostor(delta).
void PonyCrowdBatchNative::animate_impostor(Object *pony, double delta) {
	const Names &n = names();
	const double speed = double(pony->get(n.actual_speed)) / std::max(double(pony->get(n.body_scale)), 0.01);
	double clock = double(pony->get(n.impostor_clock));
	const int64_t pose = crowdbatch::impostor_pose(speed, delta, clock);
	pony->set(n.impostor_clock, clock);
	if (pose != int64_t(pony->get(n.impostor_pose))) {
		pony->set(n.impostor_pose, pose);
		GeometryInstance3D *impostor = Object::cast_to<GeometryInstance3D>(object_of(pony->get(n.impostor)));
		if (impostor != nullptr) {
			impostor->set_instance_shader_parameter(n.pose, double(pose));
		}
	}
}

// pony_locomotion.gd _clock_after_step() with _clock_sleepable() and hybrid_mare.gd
// _clock_extra_sleepable(), after a gated off-beat step (_clock_gate true, FAR, not held; no
// pin, no water escape, throw, flight, Pinkie bounce, stance or carry reaction: fast_body's tests).
void PonyCrowdBatchNative::clock_after_step(const PonyFields &f, Object *pony, uint64_t frames) {
	const Names &n = names();
	if (CORE_GET(f, clock_woke) || !tick_skip) {
		return;
	}
	const PostureFacts posture = posture_facts(pony);
	const bool resting = posture.active;
	const bool paused = CORE_GET(f, motion_paused);
	if (!(paused || CORE_GET(f, coarse_motion) || resting || pony->has_meta(hidden_meta))) {
		return;
	}
	const int64_t far_tick = int64_t(CORE_GET(f, far_tick_divisor));
	if (int64_t(CORE_GET(f, sim_tier)) != tier_far || far_tick <= 1 || truth(pony->get(n.held))) {
		return;
	}
	if (resting && (!posture.resting_hold || double(CORE_GET(f, mixer_hold)) > 0.0 || double(CORE_GET(f, clip_blend)) < 1.0 ||
							(posture.sleep_blend > 0.0 && posture.sleep_blend < 1.0))) {
		return;
	}
	// water_escape.active, thrown.active(), flight.active(): false (fast_body's tests; the step
	// changes none of them).
	CORE_SET(f, clock_coarse, !paused && !resting);
	// hybrid_mare.gd _clock_extra_sleepable(): pinkie_bounce, stance, held and carry reaction are
	// excluded by fast_body; the picture test remains.
	if (impostor_on_physics && truth(pony->get(n.impostor_shown)) &&
			(int64_t(pony->get(n.impostor_pose)) != 0 || double(pony->get(n.impostor_clock)) != 0.0 ||
					double(pony->get(n.actual_speed)) / std::max(double(pony->get(n.body_scale)), 0.01) > 0.1)) {
		return;
	}
	const int64_t phase = int64_t(CORE_GET(f, sim_phase));
	const int64_t far_logic = int64_t(CORE_GET(f, far_logic_divisor));
	CORE_SET(f, clock_asleep, true);
	CORE_SET(f, clock_phase, phase);
	CORE_SET(f, clock_far_tick, far_tick);
	CORE_SET(f, clock_far_logic, far_logic);
	CORE_SET(f, clock_next, crowdbatch::clock_next(int64_t(frames), phase, far_tick, crowdbatch::logic_divisor(true, far_logic, logic_divisor_near)));
}

bool PonyCrowdBatchNative::fast_body(Node *node, double delta, uint64_t frames) {
	const Names &n = names();
	Object *pony = node;
	const PonyFields f(pony, core_fields);

	// hybrid_mare.gd: `if _clock_asleep and _clock_skip(delta): return`.
	const bool waking = CORE_GET(f, clock_asleep);
	if (waking && int64_t(frames) < int64_t(CORE_GET(f, clock_next))) {
		if (CORE_GET(f, rig_rest_affection) && affection_started(pony)) {
			return false;
		}
		CORE_ADD(f, far_tick_delta, delta);
		if (CORE_GET(f, clock_coarse)) {
			CORE_ADD(f, coarse_motion_delta, delta);
		}
		return true;
	}

	// --- Decide (reads only). ---
	const int64_t tier = int64_t(CORE_GET(f, sim_tier));
	if (tier == tier_hero) {
		return false;
	}
	const bool far = tier == tier_far;
	const int64_t phase = int64_t(CORE_GET(f, sim_phase));
	const int64_t far_logic = int64_t(CORE_GET(f, far_logic_divisor));
	const bool logic_tick = crowdbatch::on_beat(int64_t(frames), phase, crowdbatch::logic_divisor(far, far_logic, logic_divisor_near));
	if (logic_tick && (clip_tier.is_null() || f.core == nullptr || (!far && tier != tier_near) ||
			f.core->motion_paused || f.core->single_step || f.core->rest_frozen ||
			pony->has_meta(n.requested_rest) || pony->has_meta(n.bed_transfer) ||
			double(pony->get(n.sideways)) != 0.0 || truth(pony->get_meta(n.loft_route, false)))) {
		return false;
	}
	// _hybrid_physics(): no carry reaction, no Pinkie bounce, no expression stance to advance.
	if (truth(pony->get(n.held))) {
		return false;
	}
	Object *reaction = object_of(pony->get(n.carry_reaction));
	if (reaction == nullptr || truth(reaction->get(n.active))) {
		return false;
	}
	Object *struggle = object_of(reaction->get(n.struggle));
	if (struggle == nullptr) {
		return false;
	}
	const String struggle_phase = struggle->get(n.phase);
	if (!struggle_phase.is_empty() && struggle_phase != n.held_phase) {
		return false; // carry_struggle.gd busy()
	}
	if (object_of(pony->get(n.pinkie_bounce)) != nullptr) {
		return false;
	}
	Object *stance = object_of(pony->get(n.expression_stance));
	if (stance == nullptr || double(stance->get(n.amount)) > 0.0) {
		return false;
	}
	// body_pinned() and needs_full_rate() false: no activity mouth pose, water escape, moving
	// support, throw, flight, hoof hold, interaction or carry; the head is not speaking.
	if (object_of(pony->get(n.activity_mouth_pose)) != nullptr) {
		return false;
	}
	Object *water = object_of(pony->get(n.water_escape));
	if (water == nullptr || truth(water->get(n.active))) {
		return false;
	}
	if (object_of(pony->get(n.moving_support)) != nullptr) {
		return false;
	}
	Object *hoof = object_of(pony->get(n.hoof_hold));
	if (hoof == nullptr || int64_t(hoof->get(n.leg_index)) >= 0) {
		return false;
	}
	if (!String(CORE_GET(f, interaction)).is_empty()) {
		return false;
	}
	Object *carry = object_of(pony->get(n.carry));
	if (carry == nullptr || double(carry->get(n.blend)) > 0.0) {
		return false;
	}
	Object *thrown = object_of(pony->get(n.thrown));
	if (thrown != nullptr && truth(thrown->call(n.active))) {
		return false;
	}
	Object *flight = object_of(pony->get(n.flight));
	if (flight != nullptr && truth(flight->call(n.active))) {
		return false;
	}
	// A FAR rig resting past her idle AffectionPose whose PonyAffection started: the script wakes the rig.
	if (CORE_GET(f, rig_rest_affection) && affection_started(pony)) {
		return false;
	}
	const int64_t far_tick = int64_t(CORE_GET(f, far_tick_divisor));
	const int64_t hero_div = int64_t(CORE_GET(f, hero_divisor));
	const int64_t detail_div = int64_t(CORE_GET(f, detail_divisor));
	// hybrid_mare.gd needs_full_rate() adds a speaking head; asked only where the script asks it.
	if ((far && far_tick > 1) || hero_div > 1 || detail_div > 1) {
		Object *head = object_of(pony->get(n.head));
		if (head != nullptr && truth(head->call(n.is_speaking))) {
			return false;
		}
	}
	const PostureFacts posture = posture_facts(pony, hero_div > 2);
	const bool posture_animating = far && posture.active &&
			(!posture.resting_hold || double(CORE_GET(f, mixer_hold)) > 0.0 || double(CORE_GET(f, clip_blend)) < 1.0 ||
					(posture.sleep_blend > 0.0 && posture.sleep_blend < 1.0));
	const bool gate = far_tick > 1 && far && !posture_animating;
	const bool impostor = impostor_on_physics && truth(pony->get(n.impostor_shown));
	if (impostor && object_of(pony->get(n.impostor)) == nullptr) {
		return false;
	}
	// A logic beat consumes the FAR gate's elapsed time even if the work beat
	// falls between logic beats. Neither clock waits for their common multiple.
	const bool work_beat = gate && (logic_tick || crowdbatch::on_beat(int64_t(frames), phase, far_tick));
	if (waking && !work_beat) {
		return false; // a schedule change: keep the script's wake path
	}
	if ((work_beat || logic_tick) && (CORE_GET(f, motion_paused) || CORE_GET(f, single_step) ||
			f.core == nullptr || !pony->has_method(n.hybrid_face))) {
		return false;
	}
	Object *placement = nullptr;
	if (logic_tick) {
		// A placement or sunk-body rescue can change support, start a throw or
		// hand control to flight halfway through _physics_process. Give those
		// steps to the original owner before touching either elapsed clock.
		placement = object_of(pony->get(n.placement_recovery));
		const double elapsed = f.core->watch_delta + (gate ? f.core->far_tick_delta + delta : delta);
		if (posture.active || placement == nullptr ||
				placement->get_script().get_validated_object() != placement_script.ptr() ||
				water->get_script().get_validated_object() != water_script.ptr() ||
				truth(placement->get(n.pending)) || double(placement->get(n.watch_timer)) <= elapsed ||
				double(placement->get(n.sunk_timer)) <= elapsed) {
			return false;
		}
	}
	if (work_beat || !gate) {
		// A frozen rig leaving rest needs _set_rest_frozen(false). A hold can stay
		// native only if its posture step has no pose, blend or slope work.
		const bool paused_return = CORE_GET(f, motion_paused) && !CORE_GET(f, single_step);
		if (!paused_return && (posture.active ? !still_posture(f, posture) : CORE_GET(f, rest_frozen))) {
			return false;
		}
	}

	// --- Act (the script's writes, in its order). ---
	if (waking) {
		CORE_SET(f, clock_asleep, false);
	}
	if (impostor) {
		animate_impostor(pony, delta);
	}
	CORE_SET(f, clock_woke, false);
	CORE_SET(f, clock_gate, gate);
	if (gate) {
		CORE_ADD(f, far_tick_delta, delta);
	}
	if (gate && !work_beat) {
		// pony_locomotion.gd: the FAR work-beat gate, off both beats.
		if (!CORE_GET(f, motion_paused) && !posture.active) {
			if (CORE_GET(f, coarse_motion) || pony->has_meta(hidden_meta)) {
				CORE_ADD(f, coarse_motion_delta, delta);
			} else if (offbeat_half && ((int64_t(frames) + phase) & 1) == 1) {
				CORE_ADD(f, offbeat_hold, delta);
				// No clip or callback. Shown, moving at full cadence, unpaused and
				// without a posture, she fails _clock_sleepable() without a second scan.
				return true;
			} else {
				const double hold = double(CORE_GET(f, offbeat_hold));
				clip_step(f, pony, delta + hold, frames);
				CORE_SET(f, offbeat_hold, 0.0);
			}
		}
		// hybrid_mare.gd: FAR has no face step; then _clock_after_step().
		clock_after_step(f, pony, frames);
		return true;
	}
	// A FAR work beat consumes all time since the last beat for the body, hoof and
	// watchers. Motion only catches up the deltas that have not already moved her.
	// Keep the script's addition order, including the grouping of the two holds.
	const double frame_delta = delta;
	if (work_beat) {
		delta = double(CORE_GET(f, far_tick_delta));
	}
	CORE_SET(f, far_tick_delta, 0.0);
	double motion_delta = frame_delta;
	if (work_beat) {
		motion_delta += double(CORE_GET(f, coarse_motion_delta)) + double(CORE_GET(f, offbeat_hold));
		CORE_SET(f, coarse_motion_delta, 0.0);
	} else {
		motion_delta += double(CORE_GET(f, offbeat_hold));
	}
	CORE_SET(f, offbeat_hold, 0.0);
	CORE_ADD(f, watch_delta, delta);
	if (logic_tick) {
		const double elapsed = f.core->watch_delta;
		f.core->watch_delta = 0.0;
		if (truth(water->call(n.update, pony, elapsed))) {
			finish_body(f, frame_delta);
			return true;
		}
		placement->call(n.update, pony, elapsed);
	}
	if ((hero_div > 1 || detail_div > 1) && hero_div > 2 && !posture.resting_hold) {
		CORE_SET(f, hero_divisor, int64_t(2));
	}
	if (CORE_GET(f, motion_paused) && !CORE_GET(f, single_step)) {
		return true; // paused: the hybrid face step also returns on motion_paused
	}
	CORE_SET(f, single_step, false);
	// hoof_hold.prepare(delta) with no hoof held.
	hoof->set(n.hoof_delta, std::min(delta, 0.05));
	// _clip_posture_tick(delta) and _far_tick(delta, motion_delta) share these
	// counters. Only the gait path clears _posture_delta.
	if (!posture.active) {
		CORE_SET(f, posture_delta, 0.0);
	}
	CORE_SET(f, tick, int64_t(CORE_GET(f, tick)) + 1);
	CORE_ADD(f, logic_delta, delta);
	if (logic_tick) {
		const double dt = f.core->logic_delta;
		f.core->logic_delta = 0.0;
		f.core->logic_steps = 0;
		clip_logic(f, dt);
		clip_step(f, pony, motion_delta >= 0.0 ? motion_delta : delta, frames);
		finish_body(f, frame_delta);
		return true;
	}
	if (posture.active) {
		posture.object->set(n.clip_output, true);
	}
	CORE_SET(f, logic_steps, int64_t(CORE_GET(f, logic_steps)) + 1);
	if (posture.active) {
		// No callbacks here. Preserve the full elapsed body time, including FAR
		// work beats. A frozen sleeper's mixer clock stops, her clip age does not.
		f.core->clip_age += delta;
		f.core->clip_pivot_settled = false;
		if (!f.core->rest_frozen) {
			f.core->mixer_hold -= delta;
		}
		if (work_beat) {
			clock_after_step(f, pony, frames);
			return true;
		}
	} else {
		clip_step(f, pony, motion_delta >= 0.0 ? motion_delta : delta, frames);
	}
	if (work_beat) {
		finish_body(f, frame_delta);
		return true;
	}
	// hybrid_mare.gd face step off the logic beat: only the time.
	if (object_of(pony->get(n.eye_motion)) != nullptr && !CORE_GET(f, motion_paused) && int64_t(CORE_GET(f, sim_tier)) != tier_far) {
		add_double(pony, n.face_delta, delta);
	}
	return true;
}

} // namespace godot
