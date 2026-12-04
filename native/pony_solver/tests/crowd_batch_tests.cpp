// Standalone tests of the crowd batch's schedule arithmetic (src/crowd_batch_math.h, no Godot):
// each function against a plain restatement of the GDScript rule it repeats. Build and run with
// build_crowd_batch_tests.sh next to this file.
#include "crowd_batch_math.h"

#include <cstdio>

namespace {

int failures = 0;
int checks = 0;

#define CHECK(condition, label)                                                    \
	do {                                                                           \
		++checks;                                                                  \
		if (!(condition)) {                                                        \
			++failures;                                                            \
			std::printf("  FAIL %s (%s:%d)\n", label, __FILE__, __LINE__);        \
		}                                                                          \
	} while (0)

// pony_locomotion.gd _clock_after_step(), as the script writes it.
long long script_clock_next(long long frames, long long phase, long long far_tick, long long logic) {
	long long frame = frames + 1;
	for (;;) {
		const bool work = (frame + phase) % far_tick == 0;
		const bool beat = (frame + phase) % logic == 0;
		if (work || beat) return frame;
		frame += 1;
	}
}

void test_logic_divisor() {
	std::printf("logic_divisor\n");
	CHECK(crowdbatch::logic_divisor(false, 9, 3) == 3, "NEAR uses LOGIC_DIVISOR");
	CHECK(crowdbatch::logic_divisor(true, 6, 3) == 6, "FAR uses far_logic_divisor");
	CHECK(crowdbatch::logic_divisor(true, 0, 3) == 1, "FAR divisor is at least 1");
	CHECK(crowdbatch::logic_divisor(true, -4, 3) == 1, "FAR divisor is at least 1 (negative)");
}

void test_clock_next() {
	std::printf("clock_next\n");
	bool all = true;
	for (long long far_tick = 2; far_tick <= 6; ++far_tick) {
		for (long long logic = 1; logic <= 12; ++logic) {
			for (long long phase = 0; phase < 12; ++phase) {
				for (long long frames = 0; frames < 200; ++frames) {
					const long long got = crowdbatch::clock_next(frames, phase, far_tick, logic);
					if (got != script_clock_next(frames, phase, far_tick, logic) || got <= frames) all = false;
					// No beat is skipped: every frame strictly between is off both beats.
					for (long long f = frames + 1; f < got; ++f) {
						if (crowdbatch::on_beat(f, phase, far_tick) || crowdbatch::on_beat(f, phase, logic)) all = false;
					}
				}
			}
		}
	}
	CHECK(all, "first work or logic beat after the step, none skipped");
	CHECK(crowdbatch::clock_next(10, 0, 3, 6) == 12, "frame 12 is a work beat");
	CHECK(crowdbatch::clock_next(11, 1, 4, 100) == 15, "phase shifts the beat");
}

void test_impostor_pose() {
	std::printf("impostor_pose\n");
	double clock = 0.25;
	CHECK(crowdbatch::impostor_pose(0.05, 1.0 / 60.0, clock) == 0 && clock == 0.0, "standing: pose 0, clock reset");
	clock = 0.0;
	// speed 1: interval clampf(0.1, 0.08, 0.3) = 0.1; after 7 steps of 1/60 the clock is past 0.1.
	long long pose = 0;
	for (int i = 0; i < 7; ++i) pose = crowdbatch::impostor_pose(1.0, 1.0 / 60.0, clock);
	CHECK(pose == 1, "walking flips after one interval");
	clock = 0.0;
	pose = crowdbatch::impostor_pose(0.2, 0.31, clock); // interval clamped to 0.3: int(0.31 / 0.3) % 2 = 1
	CHECK(pose == 1, "slow walker: interval clamped to 0.3");
	clock = 0.0;
	pose = crowdbatch::impostor_pose(50.0, 0.079, clock); // interval clamped to 0.08: int(0.079 / 0.08) = 0
	CHECK(pose == 0, "fast walker: interval clamped to 0.08");
}

} // namespace

int main() {
	test_logic_divisor();
	test_clock_next();
	test_impostor_pose();
	std::printf("crowd_batch_tests: %d checks, %d failures\n", checks, failures);
	return failures == 0 ? 0 : 1;
}
