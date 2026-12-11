#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

// The crowd node owns these rows and advances them in scene order on the main thread.
class NavCadenceRows {
	std::unordered_map<uint64_t, std::size_t> slots;
	std::vector<uint64_t> navigators;
	std::vector<int64_t> phases;
	std::vector<int64_t> divisors;
	std::vector<double> elapsed;

public:
	bool contains(uint64_t navigator) const {
		return slots.find(navigator) != slots.end();
	}

	void set(uint64_t navigator, int64_t phase, int64_t divisor, double initial_elapsed = -1.0) {
		const auto [found, inserted] = slots.try_emplace(navigator, navigators.size());
		const std::size_t slot = found->second;
		if (inserted) {
			navigators.push_back(navigator);
			phases.push_back(phase);
			divisors.push_back(std::max<int64_t>(1, divisor));
			elapsed.push_back(std::max(0.0, initial_elapsed));
			return;
		}
		phases[slot] = phase;
		divisors[slot] = std::max<int64_t>(1, divisor);
		if (initial_elapsed >= 0.0) {
			elapsed[slot] = initial_elapsed;
		}
	}

	double erase(uint64_t navigator) {
		const auto found = slots.find(navigator);
		if (found == slots.end()) {
			return -1.0;
		}
		const std::size_t slot = found->second;
		const double skipped = elapsed[slot];
		if (slot + 1 != navigators.size()) {
			navigators[slot] = navigators.back();
			phases[slot] = phases.back();
			divisors[slot] = divisors.back();
			elapsed[slot] = elapsed.back();
			slots.at(navigators[slot]) = slot;
		}
		navigators.pop_back();
		phases.pop_back();
		divisors.pop_back();
		elapsed.pop_back();
		slots.erase(found);
		return skipped;
	}

	// Returns the logic delta on a beat, or -1 while accruing time between beats.
	double advance(uint64_t navigator, double delta, uint64_t frame) {
		const std::size_t slot = slots.at(navigator);
		if ((int64_t(frame) + phases[slot]) % divisors[slot] != 0) {
			elapsed[slot] += delta;
			return -1.0;
		}
		const double step = delta + elapsed[slot];
		elapsed[slot] = 0.0;
		return step;
	}
};

} // namespace godot
