#pragma once

#include "draw_arrays.h"
#include "committed_arrays.h"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>

namespace godot {

class TownDrawSourceNative : public RefCounted {
	GDCLASS(TownDrawSourceNative, RefCounted)

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("decode", "surface"), &TownDrawSourceNative::decode);
		ClassDB::bind_method(D_METHOD("committed", "arrays"), &TownDrawSourceNative::committed);
	}

public:
	Array committed(const Array &input) const { return pony_draw::committed(input); }
	Array decode(const Dictionary &surface) const {
		return pony_draw::read_surface_arrays(surface);
	}
};

} // namespace godot
