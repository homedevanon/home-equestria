#include "terrain_overlay.h"

#include <godot_cpp/classes/worker_thread_pool.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <array>
#include <cstring>
#include <thread>
#include <unordered_map>
#include <vector>

using namespace godot;

namespace {
constexpr int MAX_BLOCKS = 16;

struct Block {
	std::thread::id thread;
	bool valid = true;
};

struct Tile {
	const uint8_t *source;
	const uint8_t *mask;
	uint8_t *output;
	uint8_t *painted;
	Rect2i bounds;
	int width;
	int blocks;
	std::array<Block, MAX_BLOCKS> results;
};

// The caller owns the packed buffers until the join. Each job has exclusive
// output rows. No job reads an Image, a resource, a node or a rendering RID.
void copy_rows(Tile &tile, int index) {
	Block &block = tile.results[index];
	block.thread = std::this_thread::get_id();
	const Rect2i &rect = tile.bounds;
	const int first = rect.position.y + rect.size.y * index / tile.blocks;
	const int end = rect.position.y + rect.size.y * (index + 1) / tile.blocks;
	for (int y = first; y < end; ++y) {
		const int64_t start = int64_t(y) * tile.width + rect.position.x;
		for (int64_t i = start; i < start + rect.size.x; ++i) {
			if (tile.mask[i] == 0) {
				continue;
			}
			uint32_t bits;
			std::memcpy(&bits, tile.source + 4 * i, sizeof(bits));
			if (tile.painted) {
				if ((bits & 0x7f800000u) == 0x7f800000u) {
					block.valid = false;
					return;
				}
				tile.painted[i] = 255;
			}
			// Terrain controls use RF as a raw 32-bit bitfield.
			std::memcpy(tile.output + 4 * i, &bits, sizeof(bits));
		}
	}
}

void pool_rows(void *data, uint32_t index) {
	copy_rows(*static_cast<Tile *>(data), index + 1);
}
} // namespace

int PonyTerrainOverlay::apply(const Ref<Image> &map, const PackedByteArray &source, const Ref<Image> &mask,
		const Rect2i &bounds, const Ref<Image> &painted) {
	if (map.is_null() || mask.is_null() || map->get_format() != Image::FORMAT_RF ||
			mask->get_format() != Image::FORMAT_L8 || mask->get_size() != map->get_size()) {
		return 0;
	}
	const Vector2i size = map->get_size();
	if (source.size() != int64_t(size.x) * size.y * 4 || bounds.position.x < 0 || bounds.position.y < 0 ||
			bounds.size.x < 0 || bounds.size.y < 0 || bounds.position.x > size.x - bounds.size.x ||
			bounds.position.y > size.y - bounds.size.y) {
		return 0;
	}
	if (painted.is_valid() && (painted->get_format() != Image::FORMAT_L8 || painted->get_size() != size)) {
		return 0;
	}
	if (!bounds.has_area()) {
		return 1;
	}
	PackedByteArray output = map->get_data();
	const PackedByteArray coverage = mask->get_data();
	PackedByteArray merged = painted.is_valid() ? painted->get_data() : PackedByteArray();
	WorkerThreadPool *pool = WorkerThreadPool::get_singleton();
	// Amortize pool wakeups over at least 32K samples per block.
	const int blocks = pool ? std::clamp(bounds.get_area() / 32768, 1, std::min(MAX_BLOCKS, bounds.size.y)) : 1;
	Tile tile{ source.ptr(), coverage.ptr(), output.ptrw(), painted.is_valid() ? merged.ptrw() : nullptr,
		bounds, size.x, blocks, {} };
	if (blocks > 1) {
		const auto group = pool->add_native_group_task(&pool_rows, &tile, blocks - 1, -1, true, "Terrain overlay");
		copy_rows(tile, 0);
		pool->wait_for_group_task_completion(group);
	} else {
		copy_rows(tile, 0);
	}
	int threads = 0;
	for (int i = 0; i < blocks; ++i) {
		if (!tile.results[i].valid) {
			return 0;
		}
		const auto same_thread = [&](const Block &b) { return b.thread == tile.results[i].thread; };
		threads += std::none_of(tile.results.begin(), tile.results.begin() + i, same_thread);
	}
	map->set_data(size.x, size.y, map->has_mipmaps(), map->get_format(), output);
	if (painted.is_valid()) {
		painted->set_data(size.x, size.y, painted->has_mipmaps(), painted->get_format(), merged);
	}
	return threads;
}


// Full-region RF bytes can be identical for distant unpainted cells. Never
// alias the Image objects: distinct images, paths, signals and edit flags
// matter to the terrain plugin. Image::set_data shares Vector<uint8_t> by
// reference; writing a pixel through Image detaches its vector automatically.
// Caller supplies resident CPU images on the main thread after installation.
PackedInt64Array PonyTerrainOverlay::share_image_bytes(const Array &images, bool commit) {
	struct Plane {
		PackedByteArray bytes;
		int width, height;
		Image::Format format;
		bool mips;
	};
	std::vector<Plane> pinned;
	pinned.reserve(images.size());
	std::unordered_map<const uint8_t *, size_t> seen;
	std::unordered_map<uint64_t, std::vector<size_t>> candidates;
	int64_t total = 0, original = 0, repeated = 0, shared = 0, verified = 0;
	int64_t collisions = 0, failed = 0;
	for (int i = 0; i < images.size(); ++i) {
		const Ref<Image> image = images[i];
		if (image.is_null() || image->is_empty()) continue;
		const PackedByteArray bytes = image->get_data();
		const int64_t length = bytes.size();
		if (length < 4096) continue;
		total += length;
		const uint8_t *p = bytes.ptr();
		auto previous = seen.find(p);
		if (previous != seen.end()) {
			// A second distinct Image may already share a noncanonical
			// allocation. Point that alias at the same canonical bytes too.
			const PackedByteArray &winner = pinned[previous->second].bytes;
			if (commit && p != winner.ptr() && length == winner.size()) {
				image->set_data(image->get_width(), image->get_height(), image->has_mipmaps(), image->get_format(), winner);
				if (image->get_data().ptr() != winner.ptr()) ++failed;
			}
			continue;
		}
		original += length;
		const int w = image->get_width(), h = image->get_height();
		const Image::Format fmt = image->get_format();
		const bool mips = image->has_mipmaps();
		// A short sample rejects most unique images cheaply. It cannot
		// authorize sharing. Always check ALL bytes, including NaN payloads.
		uint64_t key = uint64_t(length);
		for (int q = 0; q <= 32; ++q) {
			uint32_t word;
			const int64_t off = (length / 4 - 1) * q / 32 * 4;
			std::memcpy(&word, p + off, sizeof(word));
			key = (key * 1000003ULL) ^ word;
		}
		auto &matches = candidates[key];
		size_t canonical = pinned.size();
		for (size_t j : matches) {
			const Plane &candidate = pinned[j];
			if (candidate.width != w || candidate.height != h || candidate.format != fmt ||
					candidate.mips != mips || candidate.bytes.size() != length) continue;
			if (std::memcmp(p, candidate.bytes.ptr(), size_t(length)) != 0) {
				++collisions;
				continue;
			}
			canonical = j;
			++repeated;
			verified += length;
			if (commit) {
				image->set_data(w, h, mips, fmt, candidate.bytes);
				const PackedByteArray after = image->get_data();
				if (after.ptr() == candidate.bytes.ptr()) shared += length;
				else ++failed;
			}
			break;
		}
		// Limit work on adversarial sparse maps with many sample collisions.
		if (canonical == pinned.size() && matches.size() < 4) matches.push_back(canonical);
		seen.emplace(p, canonical);
		pinned.push_back({bytes, w, h, fmt, mips});
	}
	PackedInt64Array info;
	for (int64_t value : { total, original, int64_t(pinned.size()), repeated, verified, shared, collisions, failed }) {
		info.push_back(value);
	}
	return info;
}

void PonyTerrainOverlay::_bind_methods() {
	ClassDB::bind_static_method("PonyTerrainOverlay", D_METHOD("share_image_bytes", "images", "commit"), &PonyTerrainOverlay::share_image_bytes);
	ClassDB::bind_static_method("PonyTerrainOverlay", D_METHOD("apply", "map", "source", "mask", "bounds", "painted"), &PonyTerrainOverlay::apply);
}
