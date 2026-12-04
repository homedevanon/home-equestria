// The crowd batch: one native call per physics step for the off-beat steps of clip-tier pony bodies
// and navigators. See pony_crowd_batch_native.h.
//
// fast_body() is hybrid_mare.gd _crowd_full_step() / _hybrid_physics() around
// pony_locomotion.gd _physics_process() and _far_tick(), for the steps that need no script: it first
// reads everything that decides the path (and changes nothing), then either returns false (the
// script runs the whole step) or makes the script's writes in the script's order. Float types follow
// GDScript: script `float` members are doubles. Keep it in step with those scripts: a change to the
// off-beat path there must be made here too (docs/codebase/hazards.md "crowd batch").
#include "pony_crowd_batch_native.h"

#include "crowd_batch_math.h"
#include "pony_clip_step_native.h"

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/geometry_instance3d.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/callable_method_pointer.hpp>
#include <godot_cpp/variant/string.hpp>

#include <algorithm>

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
	StringName clip_step = "_clip_step";
	StringName script_clip_step = "_script_clip_step";
	StringName full_step = "_crowd_full_step";
	StringName batched = "_crowd_batched";
	StringName tried = "_crowd_tried";
	StringName tree_exiting = "tree_exiting";
	// pony_navigator.gd members.
	StringName pony = "pony";
	StringName beat_pony = "_beat_pony";
	StringName logic_beat = "_logic_beat";
	StringName clip_skipped = "_clip_skipped";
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
	bool present = false;
	bool active = false;
	bool resting_hold = false; // also needs `not _held`, which every fast path has
	double sleep_blend = 0.0;
};

PostureFacts posture_facts(Object *pony) {
	const Names &n = names();
	PostureFacts facts;
	Object *posture = object_of(pony->get(n.posture));
	if (posture == nullptr) {
		return facts;
	}
	facts.present = true;
	const double progress = double(posture->get(n.progress));
	const String requested = posture->get(n.requested);
	facts.active = progress > 0.0 || requested != n.stand;
	const String phase = posture->get(n.phase);
	if (phase == n.hold) {
		const String kind = posture->get(n.kind);
		facts.resting_hold = (progress == 1.0 && requested == kind) || (progress == 0.0 && requested == n.stand);
	}
	facts.sleep_blend = double(posture->get(n.sleep_blend));
	return facts;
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
	ClassDB::bind_method(D_METHOD("get_last_step_us"), &PonyCrowdBatchNative::get_last_step_us);
	ClassDB::bind_method(D_METHOD("get_total_us"), &PonyCrowdBatchNative::get_total_us);
	ClassDB::bind_method(D_METHOD("get_batches"), &PonyCrowdBatchNative::get_batches);
	ClassDB::bind_method(D_METHOD("reset_counters"), &PonyCrowdBatchNative::reset_counters);
	BIND_CONSTANT(ROLE_BODIES);
	BIND_CONSTANT(ROLE_NAVIGATORS);
}

void PonyCrowdBatchNative::configure(const Dictionary &c) {
	role = int64_t(c.get("role", int64_t(ROLE_BODIES)));
	tier_hero = int64_t(c.get("tier_hero", 0));
	tier_near = int64_t(c.get("tier_near", 1));
	tier_far = int64_t(c.get("tier_far", 2));
	logic_divisor_near = std::max<int64_t>(1, int64_t(c.get("logic_divisor", 3)));
	offbeat_half = bool(c.get("offbeat_half", true));
	tick_skip = bool(c.get("tick_skip", true));
	impostor_on_physics = bool(c.get("impostor_on_physics", true));
	clip_step_native = bool(c.get("clip_step_native", true));
	hidden_meta = StringName(c.get("hidden_meta", StringName("crowd_hidden")));
	// Navigators run before the follow driver (-5), as their own priority (-10) did; bodies run
	// before every priority-0 node, so each pony's children (rig modifiers, touch body) still follow
	// her own step in the same physics frame.
	set_physics_process_priority(role == ROLE_NAVIGATORS ? -10 : -1);
	configured = c.has("tier_far");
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
	last_step_us = 0;
	total_us = 0;
	batches = 0;
}

void PonyCrowdBatchNative::step(double delta) {
	if (!configured || members.empty()) {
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
	const int64_t tier = int64_t(pony->get(n.sim_tier));
	if (tier == tier_hero) {
		return false;
	}
	const int64_t divisor = crowdbatch::logic_divisor(tier == tier_far, int64_t(pony->get(n.far_logic_divisor)), logic_divisor_near);
	if (crowdbatch::on_beat(int64_t(frames), int64_t(pony->get(n.sim_phase)), divisor)) {
		return false;
	}
	add_double(navigator, n.clip_skipped, delta);
	return true;
}

// pony_locomotion.gd _clip_step(delta).
void PonyCrowdBatchNative::clip_step(Object *pony, double delta) {
	const Names &n = names();
	if (clip_step_native) {
		PonyClipStepNative *native = Object::cast_to<PonyClipStepNative>(object_of(pony->get(n.clip_native)));
		if (native != nullptr) {
			if (!native->step(pony, delta)) {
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
void PonyCrowdBatchNative::clock_after_step(Object *pony, uint64_t frames) {
	const Names &n = names();
	if (truth(pony->get(n.clock_woke)) || !tick_skip) {
		return;
	}
	const PostureFacts posture = posture_facts(pony);
	const bool resting = posture.present && posture.active;
	const bool paused = truth(pony->get(n.motion_paused));
	if (!(paused || truth(pony->get(n.coarse_motion)) || resting || pony->has_meta(hidden_meta))) {
		return;
	}
	const int64_t far_tick = int64_t(pony->get(n.far_tick_divisor));
	if (int64_t(pony->get(n.sim_tier)) != tier_far || far_tick <= 1 || truth(pony->get(n.held))) {
		return;
	}
	if (resting && (!posture.resting_hold || double(pony->get(n.mixer_hold)) > 0.0 || double(pony->get(n.clip_blend)) < 1.0 ||
							(posture.sleep_blend > 0.0 && posture.sleep_blend < 1.0))) {
		return;
	}
	// water_escape.active, thrown.active(), flight.active(): false (fast_body's tests; the step
	// changes none of them).
	pony->set(n.clock_coarse, !paused && !resting);
	// hybrid_mare.gd _clock_extra_sleepable(): pinkie_bounce, stance, held and carry reaction are
	// excluded by fast_body; the picture test remains.
	if (impostor_on_physics && truth(pony->get(n.impostor_shown)) &&
			(int64_t(pony->get(n.impostor_pose)) != 0 || double(pony->get(n.impostor_clock)) != 0.0 ||
					double(pony->get(n.actual_speed)) / std::max(double(pony->get(n.body_scale)), 0.01) > 0.1)) {
		return;
	}
	const int64_t phase = int64_t(pony->get(n.sim_phase));
	const int64_t far_logic = int64_t(pony->get(n.far_logic_divisor));
	pony->set(n.clock_asleep, true);
	pony->set(n.clock_phase, phase);
	pony->set(n.clock_far_tick, far_tick);
	pony->set(n.clock_far_logic, far_logic);
	pony->set(n.clock_next, crowdbatch::clock_next(int64_t(frames), phase, far_tick, crowdbatch::logic_divisor(true, far_logic, logic_divisor_near)));
}

bool PonyCrowdBatchNative::fast_body(Node *node, double delta, uint64_t frames) {
	const Names &n = names();
	Object *pony = node;

	// hybrid_mare.gd: `if _clock_asleep and _clock_skip(delta): return`.
	if (truth(pony->get(n.clock_asleep))) {
		if (int64_t(frames) < int64_t(pony->get(n.clock_next)) && !(truth(pony->get(n.rig_rest_affection)) && affection_started(pony))) {
			add_double(pony, n.far_tick_delta, delta);
			if (truth(pony->get(n.clock_coarse))) {
				add_double(pony, n.coarse_motion_delta, delta);
			}
			return true;
		}
		return false; // her beat: the script wakes her and runs the step
	}

	// --- Decide (reads only). ---
	const int64_t tier = int64_t(pony->get(n.sim_tier));
	if (tier == tier_hero) {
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
	if (!String(pony->get(n.interaction)).is_empty()) {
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
	if (truth(pony->get(n.rig_rest_affection)) && affection_started(pony)) {
		return false;
	}
	const bool far = tier == tier_far;
	const int64_t phase = int64_t(pony->get(n.sim_phase));
	const int64_t far_logic = int64_t(pony->get(n.far_logic_divisor));
	const bool logic_tick = crowdbatch::on_beat(int64_t(frames), phase, crowdbatch::logic_divisor(far, far_logic, logic_divisor_near));
	if (logic_tick) {
		return false; // her logic beat: the script runs it
	}
	const int64_t far_tick = int64_t(pony->get(n.far_tick_divisor));
	const int64_t hero_div = int64_t(pony->get(n.hero_divisor));
	const int64_t detail_div = int64_t(pony->get(n.detail_divisor));
	// hybrid_mare.gd needs_full_rate() adds a speaking head; asked only where the script asks it.
	if ((far && far_tick > 1) || hero_div > 1 || detail_div > 1) {
		Object *head = object_of(pony->get(n.head));
		if (head != nullptr && truth(head->call(n.is_speaking))) {
			return false;
		}
	}
	const PostureFacts posture = posture_facts(pony);
	const bool posture_animating = far && posture.present && posture.active &&
			(!posture.resting_hold || double(pony->get(n.mixer_hold)) > 0.0 || double(pony->get(n.clip_blend)) < 1.0 ||
					(posture.sleep_blend > 0.0 && posture.sleep_blend < 1.0));
	const bool gate = far_tick > 1 && far && !posture_animating;
	const bool impostor = impostor_on_physics && truth(pony->get(n.impostor_shown));
	if (impostor && object_of(pony->get(n.impostor)) == nullptr) {
		return false;
	}
	if (gate) {
		if (crowdbatch::on_beat(int64_t(frames), phase, far_tick)) {
			return false; // her work beat
		}
	} else {
		// The ungated path past the beat tests: a posture tick or a frozen rest goes to the script.
		const bool paused_return = truth(pony->get(n.motion_paused)) && !truth(pony->get(n.single_step));
		if (!paused_return && (posture.active || truth(pony->get(n.rest_frozen)))) {
			return false;
		}
	}

	// --- Act (the script's writes, in its order). ---
	if (impostor) {
		animate_impostor(pony, delta);
	}
	pony->set(n.clock_woke, false);
	if (gate) {
		// pony_locomotion.gd: the FAR work-beat gate, off both beats.
		pony->set(n.clock_gate, true);
		add_double(pony, n.far_tick_delta, delta);
		if (!truth(pony->get(n.motion_paused)) && !posture.active) {
			if (truth(pony->get(n.coarse_motion)) || pony->has_meta(hidden_meta)) {
				add_double(pony, n.coarse_motion_delta, delta);
			} else if (offbeat_half && ((int64_t(frames) + phase) & 1) == 1) {
				add_double(pony, n.offbeat_hold, delta);
			} else {
				const double hold = double(pony->get(n.offbeat_hold));
				clip_step(pony, delta + hold);
				pony->set(n.offbeat_hold, 0.0);
			}
		}
		// hybrid_mare.gd: FAR has no face step; then _clock_after_step().
		clock_after_step(pony, frames);
		return true;
	}
	pony->set(n.clock_gate, false);
	pony->set(n.far_tick_delta, 0.0);
	const double motion_delta = delta + double(pony->get(n.offbeat_hold));
	pony->set(n.offbeat_hold, 0.0);
	add_double(pony, n.watch_delta, delta);
	if ((hero_div > 1 || detail_div > 1) && hero_div > 2 && !posture.resting_hold) {
		pony->set(n.hero_divisor, int64_t(2));
	}
	if (truth(pony->get(n.motion_paused)) && !truth(pony->get(n.single_step))) {
		return true; // paused: the hybrid face step also returns on motion_paused
	}
	pony->set(n.single_step, false);
	// hoof_hold.prepare(delta) with no hoof held.
	hoof->set(n.hoof_delta, std::min(delta, 0.05));
	pony->set(n.posture_delta, 0.0);
	// _far_tick(delta, motion_delta) off her logic beat.
	pony->set(n.tick, int64_t(pony->get(n.tick)) + 1);
	add_double(pony, n.logic_delta, delta);
	pony->set(n.logic_steps, int64_t(pony->get(n.logic_steps)) + 1);
	clip_step(pony, motion_delta);
	// hybrid_mare.gd face step off the logic beat: only the time.
	if (object_of(pony->get(n.eye_motion)) != nullptr && !truth(pony->get(n.motion_paused)) && int64_t(pony->get(n.sim_tier)) != tier_far) {
		add_double(pony, n.face_delta, delta);
	}
	return true;
}

} // namespace godot
