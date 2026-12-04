// Schedule arithmetic of the crowd batch (pony_crowd_batch_native.h), without Godot, so the
// standalone tests (tests/crowd_batch_tests.cpp) check it against the script rules directly.
// Every function repeats one GDScript expression of pony_locomotion.gd / hybrid_mare.gd with the
// same integer and float types (GDScript int is int64_t, float is double).
#pragma once

#include <cstdint>

namespace crowdbatch {

// pony_locomotion.gd logic_divisor(): far_logic_divisor (at least 1) on FAR, LOGIC_DIVISOR otherwise.
inline int64_t logic_divisor(bool far, int64_t far_logic_divisor, int64_t near_divisor) {
	return far ? (far_logic_divisor > 1 ? far_logic_divisor : 1) : near_divisor;
}

// ((Engine.get_physics_frames() + sim_phase) % divisor) == 0. Frames and phase are never negative.
inline bool on_beat(int64_t frames, int64_t phase, int64_t divisor) {
	return ((frames + phase) % divisor) == 0;
}

// pony_locomotion.gd _clock_after_step(): the first frame after `frames` that is a work beat
// (far_tick) or a logic beat (logic) of her phase group. far_tick > 1 and logic >= 1.
inline int64_t clock_next(int64_t frames, int64_t phase, int64_t far_tick, int64_t logic) {
	int64_t frame = frames + 1;
	while (((frame + phase) % far_tick) != 0 && ((frame + phase) % logic) != 0) {
		frame += 1;
	}
	return frame;
}

// hybrid_mare.gd _animate_impostor(): the flip-book picture after this step, and her clock.
// speed = actual_speed / maxf(body_scale, 0.01). Returns the pose (0 or 1); `clock` is updated.
inline int64_t impostor_pose(double speed, double delta, double &clock) {
	if (speed > 0.1) {
		clock += delta;
		double interval = 0.1 / speed;
		interval = interval < 0.08 ? 0.08 : (interval > 0.3 ? 0.3 : interval);
		return int64_t(clock / interval) % 2;
	}
	clock = 0.0;
	return 0;
}

} // namespace crowdbatch
